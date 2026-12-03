import Foundation
import LatitudeKit
import Observation

@MainActor protocol FeelPlayer: AnyObject { func play(_ feel: ControlFeel) }

/// What one key shows: its name, the value the camera is using, and why it is not a set value if it is not.
struct KeyFace: Equatable { var name: String; var value: String; var mark: KeyMark; var isLit: Bool }

/// Joins the dial to the camera and to the hand: turns become camera commands, the camera's reports become the keys' faces,
/// and every feel the dial gives is played.
@MainActor @Observable final class ControlsModel {
    private(set) var dial: DialModel
    private(set) var isLocked = false
    private(set) var notice: String?
    /// Counts firings: the lens, the Camera Control button and VoiceOver all fire through `lensLifted`, and the flash follows this.
    private(set) var shots = 0

    private var limits: CameraLimits
    private var readback: CameraReadback?      // nil until the camera first reports
    @ObservationIgnored private let camera: CameraControl
    @ObservationIgnored private let feel: FeelPlayer
    @ObservationIgnored private let reduceMotion: @MainActor () -> Bool
    @ObservationIgnored private var sent: Orders?      // nil until the first send
    @ObservationIgnored private var noticeTask: Task<Void, Never>?

    /// What the camera was last told. Each part is sent again only when it changes: the camera resolves `.held` against its live value
    /// when told, so re-sending an unchanged exposure would freeze a held value somewhere new.
    private struct Orders: Equatable { var exposure: ExposureCommand; var focus: Double?; var kelvin: Double? }

    private static func name(_ key: ControlKey) -> String {
        switch key { case .shutter: "SHUTTER"; case .iso: "ISO"; case .aperture: "APERTURE"; case .focus: "FOCUS"; case .whiteBalance: "WB" }
    }

    init(camera: CameraControl, feel: FeelPlayer, reduceMotion: @escaping @MainActor () -> Bool) {
        self.camera = camera
        self.feel = feel
        self.reduceMotion = reduceMotion
        limits = camera.limits
        dial = DialModel(ladders: Dictionary(uniqueKeysWithValues: Self.ladders(for: camera.limits).map { ($0.key, $0) }))
        restrict()
        camera.onLimits = { [weak self] in self?.limitsChanged($0) }
        camera.onReadback = { [weak self] in self?.readback = $0 }
        send()
    }

    // MARK: - Faces

    private var plan: ExposurePlan {
        ExposurePlan.resolve(shutter: dial.stop(for: .shutter).value, iso: dial.stop(for: .iso).value,
                             aperture: dial.stop(for: .aperture).value, abilities: limits.abilities)
    }

    /// Five, in ControlKey order.
    var keys: [KeyFace] {
        let marks = plan.marks
        return ControlKey.allCases.map { key in
            let stop = dial.stop(for: key)
            var mark = marks[key] ?? (stop.value == nil ? .auto : .none)
            // The lens rest holds an automatic exposure or focus where it is. A set value is held already, so it says nothing more.
            if isLocked, key != .whiteBalance, mark == .auto { mark = .held }
            // Until the camera first reports, a set value is asked for but not yet known to be in use.
            let unconfirmed = readback == nil && mark == .none
            if unconfirmed { mark = .held }
            let value: String
            if mark == .none || unconfirmed, let v = stop.value { value = key == .focus ? Self.focus(v) : stop.label }
            else { value = live(key) }
            return KeyFace(name: Self.name(key), value: value, mark: mark, isLit: key == dial.lit)
        }
    }

    /// "0.0", "+1.3", "−0.7": the meter's offset to one decimal; "—" until the camera reports.
    var exposureFigure: String {
        guard let r = rounded else { return "—" }
        return r == 0 ? "0.0" : (r > 0 ? "+" : "\u{2212}") + String(format: "%.1f", abs(r))
    }

    var exposureWords: String {
        guard let r = rounded else { return "" }
        return r == 0 ? "on the meter" : (r > 0 ? "stops over" : "stops under")
    }

    /// The lens cannot fire before the camera has reported.
    var lensIsRefusing: String? { readback == nil ? "The camera is not ready." : nil }

    private var rounded: Double? {
        guard let m = readback?.meterOffset, m.isFinite else { return nil }
        let r = (m * 10).rounded() / 10
        return r == 0 ? 0 : r          // no −0.0
    }

    /// The camera's live value for a key, written like a stop of its ladder.
    private func live(_ key: ControlKey) -> String {
        if key == .focus, !isLocked, dial.stop(for: .focus).value == nil { return "AF" }
        guard let r = readback else { return "—" }
        let v: Double = switch key {
        case .shutter: r.shutter
        case .iso: r.iso
        case .aperture: r.aperture
        case .focus: r.lensPosition
        case .whiteBalance: r.kelvin
        }
        guard v.isFinite, v > 0 || key == .focus else { return "—" }
        switch key {
        case .shutter:
            let denominator = Self.whole(1 / v)
            return denominator > 1 ? "1/\(denominator)" : "\(max(Self.whole(v), 1))s"
        case .iso: return "\(Self.whole(v))"
        case .aperture:
            let one = String(format: "%.1f", v)
            return "ƒ" + (one.hasSuffix(".0") ? String(one.dropLast(2)) : one)
        case .focus: return Self.focus(v)
        case .whiteBalance: return "\(Self.whole(v / 100) * 100)K"
        }
    }

    /// Rounded and held within a million, so an absurd report cannot trap the conversion.
    private static func whole(_ x: Double) -> Int { Int(min(max(x, -1e6), 1e6).rounded()) }

    /// NEAR or FAR at the ends; between them, with no distance known, which third the lens is in: "·NEAR", "·MID", "·FAR".
    static func focus(_ position: Double) -> String {
        let twentieths = Int((min(max(position.isFinite ? position : 0, 0), 1) * 20).rounded())
        switch twentieths {
        case 0: return "NEAR"
        case 20: return "FAR"
        case ..<7: return "·NEAR"
        case ..<14: return "·MID"
        default: return "·FAR"
        }
    }

    // MARK: - Hand

    func light(_ key: ControlKey) { play(dial.light(key)) }
    func dragBegan() { play(dial.beginDrag()) }
    func dragged(byDegrees degrees: Double) { play(dial.drag(byDegrees: degrees)) }
    func dragEnded(velocity: Double) { play(dial.endDrag(velocity: velocity, reduceMotion: reduceMotion())) }
    func dragCancelled() { play(dial.cancel()) }
    func tick(seconds: Double) { play(dial.coast(seconds: seconds)) }
    func step(_ by: Int) { play(dial.step(by)) }

    /// Turns the lit key to `index` a stop at a time, as the dial would: a refused stop is passed over and an end is a wall.
    func select(index target: Int) {
        var feels: [ControlFeel] = []
        while let here = dial.index[dial.lit], here != target {
            let direction = target > here ? 1 : -1
            feels += dial.step(direction)
            guard let now = dial.index[dial.lit], now != here, (target - now) * direction > 0 else { break }
        }
        play(feels)
    }

    func lensRested() {
        guard !isLocked else { return }
        guard lensIsRefusing == nil else { return feel.play(.refused) }
        camera.setLocked(true)
        isLocked = true
        feel.play(.lockBump)
    }

    func lensLifted(fired: Bool) {
        guard isLocked else { return }
        if fired {
            shots += 1
            feel.play(.shutterSnap)
            show("NOT SAVED · CAPTURE COMES NEXT")
        }
        camera.setLocked(false)
        isLocked = false
    }

    // MARK: - Camera

    /// Plays what the dial gave, in order, then tells the camera if a value changed.
    private func play(_ feels: [ControlFeel]) {
        for f in feels { feel.play(f) }
        send()
    }

    private func send() {
        let orders = Orders(exposure: plan.command, focus: dial.stop(for: .focus).value, kelvin: dial.stop(for: .whiteBalance).value)
        let last = sent
        sent = orders
        if last?.exposure != orders.exposure { camera.setExposure(orders.exposure) }
        if last == nil || last?.focus != orders.focus { camera.setFocus(lensPosition: orders.focus) }
        if last == nil || last?.kelvin != orders.kelvin { camera.setWhiteBalance(kelvin: orders.kelvin) }
    }

    private func limitsChanged(_ new: CameraLimits) {
        limits = new
        var feels: [ControlFeel] = []
        for ladder in Self.ladders(for: new) where dial.ladders[ladder.key] != ladder { feels += dial.setLadder(ladder) }
        feels += restrict()
        play(feels)
    }

    /// The stops the camera accepts. Re-sent after every ladder change, since `setLadder` clears them.
    @discardableResult private func restrict() -> [ControlFeel] {
        let iso = dial.ladders[.iso]?.autoIndex
        let focus = dial.ladders[.focus]?.autoIndex
        return dial.setAllowed(limits.abilities.canLockISO ? nil : Set([iso].compactMap { $0 }), for: .iso)
            + dial.setAllowed(limits.canSetFocus ? nil : Set([focus].compactMap { $0 }), for: .focus)
    }

    private static func ladders(for l: CameraLimits) -> [Ladder] {
        [.shutter(fastest: l.shutterFastest, slowest: l.shutterSlowest), .iso(lowest: l.isoLowest, highest: l.isoHighest),
         .aperture(stops: l.apertureStops), .focus, .whiteBalance(coolest: l.kelvinCoolest, warmest: l.kelvinWarmest)]
    }

    private func show(_ text: String) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }
}
