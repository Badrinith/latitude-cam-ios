import Foundation
import LatitudeKit
import Observation
import QuartzCore

@MainActor protocol FeelPlayer: AnyObject { func play(_ feel: ControlFeel) }

/// What one key shows: its name, the value the camera is using, and why it is not a set value if it is not.
struct KeyFace: Equatable { var name: String; var value: String; var mark: KeyMark; var isLit: Bool }

/// Joins the dial to the camera and to the hand: turns become camera commands, the camera's reports become the keys' faces,
/// and every feel the dial gives is played.
@MainActor @Observable final class ControlsModel {
    private(set) var dial: DialModel
    private(set) var isLocked = false
    /// The pill's second line for two seconds: a short word, at most 14 characters.
    private(set) var notice: String?
    /// The notice as a full sentence, for VoiceOver.
    private(set) var noticeSentence: String?
    /// Counts firings: the lens, the Camera Control button and VoiceOver all fire through `lensLifted`, and the flash follows this.
    private(set) var shots = 0
    /// Set while a still longer than a quarter second is being taken: the shutter the camera held at the fire, in seconds.
    private(set) var exposingSeconds: Double?
    /// The same shutter as the ladder names it ("1", "0.4", "1/3"), for the sentence.
    private(set) var exposingLabel: String?
    /// The manual controls are in use. Off, the camera is told automatic for everything; the dial keeps its stops for when Pro comes back.
    var isPro = Preferences.pro {
        didSet { guard isPro != oldValue else { return }; Preferences.pro = isPro; send() }
    }

    /// Exposure compensation in thirds of a stop, within ±3 EV. Kept whether or not Pro is on; only the reset clears it. Observed, so
    /// a design's wheel or edge print redraws when it moves.
    private var biasThirds = 0 { didSet { send() } }
    var bias: Double { Double(biasThirds) / 3 }
    /// "0 EV", "+⅓ EV", "−1⅔ EV", "+3 EV".
    var biasLabel: String { Self.biasNumber(biasThirds) + " EV" }
    /// "0", "+⅓", "−1⅔", "+3": a bias in thirds, without its unit.
    static func biasNumber(_ thirds: Int) -> String {
        let (whole, third) = (abs(thirds) / 3, abs(thirds) % 3)
        let number = (whole == 0 && third != 0 ? "" : String(whole)) + ["", "⅓", "⅔"][third]
        return thirds == 0 ? "0" : (thirds < 0 ? "−" : "+") + number
    }
    /// Moves the bias by `thirds` (negative for darker), a tick for each third it moves and a wall at ±3.
    func nudgeBias(_ thirds: Int) {
        let moved = min(max(biasThirds + thirds, -9), 9)
        for _ in 0..<abs(moved - biasThirds) { feel.play(.tick) }
        if moved != biasThirds + thirds { feel.play(.wall) }   // asked for more than is left
        biasThirds = moved
    }
    @ObservationIgnored private var sentBias = 0.0

    private var limits: CameraLimits
    /// The tint a grey-card reading found. It belongs to the card: kept while the dial stays on the card's kelvin (and through Pro off
    /// and on), cleared by a turn or AUTO, so no tint is ever in use without the CARD mark.
    @ObservationIgnored var whiteTint = 0.0
    private var readback: CameraReadback?      // nil until the camera first reports
    @ObservationIgnored private let camera: CameraControl
    @ObservationIgnored private let feel: FeelPlayer
    @ObservationIgnored private let reduceMotion: @MainActor () -> Bool
    @ObservationIgnored private var sent: Orders?      // nil until the first send
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    /// The white balance was set from a grey card and has not been turned since; the WB key's mark reads CARD.
    private(set) var greyCard = false
    /// The kelvin the card reading put the dial on: any other kelvin, or AUTO, clears the mark and its tint.
    @ObservationIgnored private var cardKelvin: Double?
    /// The red refusal after a hold that found no grey card; cleared when the finger lifts.
    private var cardRefusal: String?
    /// How long a rest with white balance lit must stay before it reads the card.
    @ObservationIgnored var holdDelay: Duration = .milliseconds(800)
    /// The picture's centre, linear RGB, set by the screen.
    /// With when its frame was committed (CACurrentMediaTime), so a reading from before the rest can be told from one after it.
    @ObservationIgnored var greyCardSample: (() -> (centre: SIMD3<Double>, at: Double)?)?
    /// Says a sentence aloud to VoiceOver; set by the screen.
    @ObservationIgnored var announce: (String) -> Void = { _ in }
    @ObservationIgnored var clock: () -> Double = { CACurrentMediaTime() }
    static let noGreyCard = "No grey card in the centre: fill it with something neutral, not too dark or bright."
    @ObservationIgnored private var holdTask: Task<Void, Never>?
    @ObservationIgnored private var holdGeneration = 0    // each rest takes the next; only the latest hold may apply a reading
    @ObservationIgnored private var holdFired = false     // the card hold has begun: this touch will not fire
    @ObservationIgnored private var refusalFelt = false   // the lens rest's refusal is felt once per gesture

    @ObservationIgnored private var capturing = 0         // captures asked for and not yet returned
    /// A photograph is still being taken: the session must not stop yet.
    var isCapturing: Bool { capturing > 0 }
    /// Takes the photograph when the lens fires; nil until capture is wired.
    @ObservationIgnored var onFire: (@MainActor () async -> CaptureResult)?
    /// The roll's label for a frame number ("07", or "07/36" on a roll with a length).
    @ObservationIgnored var frameLabel: @MainActor (Int) -> String = { String(format: "%02d", $0) }
    /// Why the camera cannot shoot now (storage is full), or nil; the lens refuses with it.
    /// Observed, so the lens redraws when it is replaced (as when capture becomes ready).
    var shootingRefusal: @MainActor () -> String? = { nil }

    /// What the camera was last told. Each part is sent again only when it changes: the camera resolves `.held` against its live value
    /// when told, so re-sending an unchanged exposure would freeze a held value somewhere new.
    private struct Orders: Equatable { var exposure: ExposureCommand; var focus: Double?; var kelvin: Double?; var tint: Double }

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
        camera.onRefused = { [weak self] in self?.refused($0) }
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
            // The lens rest holds an automatic exposure or focus where it is, once the camera says it does. A set value is held already.
            if isLocked, readback?.isLocked == true, key != .whiteBalance, mark == .auto { mark = .held }
            // Until the camera first reports, a set value is asked for but not yet known to be in use.
            let unconfirmed = readback == nil && mark == .none
            if unconfirmed { mark = .held }
            if key == .whiteBalance, greyCard, mark == .none { mark = .card }
            let value: String
            if mark == .none || mark == .card || unconfirmed, let v = stop.value { value = key == .focus ? Self.focus(v) : stop.label }
            else { value = live(key) }
            return KeyFace(name: Self.name(key), value: value, mark: mark, isLit: key == dial.lit)
        }
    }

    /// The lens has more than one aperture to choose (the iPhone 18 Pro's variable aperture): its ladder has an automatic stop.
    var apertureVaries: Bool { dial.ladders[.aperture]?.autoIndex != nil }

    /// A design's Pro keys, in its own order, with aperture only where the lens's aperture varies: a fixed one is no key to turn.
    nonisolated static func proKeys(_ keys: [ControlKey], apertureVaries: Bool) -> [ControlKey] { apertureVaries ? keys : keys.filter { $0 != .aperture } }
    func proKeys(_ keys: [ControlKey]) -> [ControlKey] { Self.proKeys(keys, apertureVaries: apertureVaries) }

    /// The meter's offset in stops (positive is over); nil until the camera reports.
    var meterStops: Double? { readback?.meterOffset.isFinite == true ? readback?.meterOffset : nil }

    /// The meter's offset in thirds of a stop, as the readout shows it: "EV 0", "EV −⅓", "EV +1⅔"; "EV —" until the camera reports.
    var ev: String {
        guard let m = readback?.meterOffset, m.isFinite else { return "EV —" }
        let thirds = Self.whole(m * 3), whole = abs(thirds) / 3, part = ["", "⅓", "⅔"][abs(thirds) % 3]
        guard thirds != 0 else { return "EV 0" }
        return "EV " + (thirds > 0 ? "+" : "\u{2212}") + (whole > 0 ? "\(whole)" : "") + part
    }

    /// The dial is being turned (a finger on it, a coast, a step), and for 0.8 s after: the value rides above the dial.
    private(set) var isTurning = false
    @ObservationIgnored private var turningTask: Task<Void, Never>?
    @ObservationIgnored private var fingerOnDial = false
    /// Why the dial would not turn, for two seconds after a wall it cannot pass (a fixed aperture); nil otherwise.
    private(set) var refusal: String?
    @ObservationIgnored private var refusalTask: Task<Void, Never>?

    /// The shutter the camera is using, in seconds; 0 before it reports.
    var shutterSeconds: Double { readback?.shutter ?? 0 }

    /// The lens cannot fire before the camera has reported.
    var lensIsRefusing: String? { readback == nil ? "The camera is not ready." : shootingRefusal() ?? cardRefusal }

    /// The white balance a shot is taken with: nil when automatic.
    var capturedWhite: CapturedWhite? {
        guard isPro, dial.stop(for: .whiteBalance).value != nil, let r = readback, r.kelvin.isFinite, r.tint.isFinite else { return nil }
        return CapturedWhite(kelvin: r.kelvin, tint: r.tint, greyCard: greyCard)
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

    /// NEAR or FAR at the ends; between them, with no distance known, the lens's position on a 1–19 scale ("10" is the middle).
    static func focus(_ position: Double) -> String {
        let twentieths = Int((min(max(position.isFinite ? position : 0, 0), 1) * 20).rounded())
        return twentieths == 0 ? "NEAR" : twentieths == 20 ? "FAR" : "\(twentieths)"
    }

    // MARK: - Hand

    func light(_ key: ControlKey) { play(dial.light(key)) }
    func dragBegan() { guard turns(newGesture: true) else { return }; fingerOnDial = true; play(dial.beginDrag()); turned() }
    func dragged(byDegrees degrees: Double) { guard turns() else { return }; play(dial.drag(byDegrees: degrees)); turned() }
    func dragEnded(velocity: Double) { fingerOnDial = false; play(dial.endDrag(velocity: velocity, reduceMotion: reduceMotion())); turned() }
    func dragCancelled() { fingerOnDial = false; play(dial.cancel()); turned() }
    func tick(seconds: Double) { guard turns() else { return }; play(dial.coast(seconds: seconds)); turned() }
    func step(_ by: Int) { guard turns(newGesture: true) else { return }; play(dial.step(by)); turned() }

    /// Keeps `isTurning` up while a finger is on the dial or it coasts, and lets it fall 0.8 s after the last movement.
    private func turned() {
        isTurning = true
        turningTask?.cancel()
        guard !fingerOnDial, !dial.isCoasting else { return }
        turningTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            self?.isTurning = false
        }
    }

    /// While the lens rest holds the camera, exposure and focus do not turn: the hand feels one refusal per gesture and nothing changes.
    /// White balance is not held, so it still turns.
    private func turns(newGesture: Bool = false) -> Bool {
        if newGesture { refusalFelt = false }
        guard isLocked, dial.lit != .whiteBalance else { return true }
        if !refusalFelt { refusalFelt = true; feel.play(.refused) }
        return false
    }

    /// Turns the lit key to `index` a stop at a time, as the dial would: a refused stop is passed over and an end is a wall.
    func select(index target: Int) {
        guard turns(newGesture: true) else { return }
        var feels: [ControlFeel] = []
        while let here = dial.index[dial.lit], here != target {
            let direction = target > here ? 1 : -1
            feels += dial.step(direction)
            guard let now = dial.index[dial.lit], now != here, (target - now) * direction > 0 else { break }
        }
        play(feels)
    }

    /// Puts the white balance on a grey-card reading: the dial moves to the nearest kelvin, and the camera is told that kelvin with the
    /// reading's tint in one send (lighting the key from AUTO would otherwise clear the tint).
    func applyMeasured(kelvin: Double, tint: Double, card: Bool = false) {
        guard let ladder = dial.ladders[.whiteBalance], !ladder.stops.isEmpty else { return }
        var feels = dial.light(.whiteBalance)
        let target = ladder.index(nearest: kelvin)
        while let here = dial.index[.whiteBalance], here != target {
            let direction = target > here ? 1 : -1
            feels += dial.step(direction)
            guard let now = dial.index[.whiteBalance], now != here, (target - now) * direction > 0 else { break }
        }
        whiteTint = tint.isFinite ? tint : 0
        for f in feels { feel.play(f) }
        if card { greyCard = true; cardKelvin = dial.stop(for: .whiteBalance).value }   // before the send, which clears a stale mark
        send()
    }

    /// A button going down under the finger: the click is felt on the way down.
    func press() { feel.play(.keyClick) }

    /// A brief toast over the controls ("Reset to automatic"); nil when none.
    private(set) var toast: String?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    static let resetSentence = "Reset to automatic"

    /// Pro's quick reset: every key back to automatic (shutter, ISO, focus AF, white balance auto, so EV 0), the grey card's tint
    /// dropped, the lens rest's hold released. The lit key stays lit; Pro stays on. A light click, a toast, and VoiceOver hears it.
    func resetToAutomatic() {
        dial = DialModel(ladders: dial.ladders, lit: dial.lit)
        biasThirds = 0
        restrict()
        greyCard = false; cardKelvin = nil; whiteTint = 0; cardRefusal = nil
        holdTask?.cancel(); holdFired = false
        if isLocked {
            isLocked = false
            unlockIfIdle()
        }
        feel.play(.keyClick)
        send()
        announce(Self.resetSentence)
        toast = Self.resetSentence
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    /// A swipe passing a detent, such as the next film on the cartridge.
    func detent() { feel.play(.tick) }
    /// A step asked past the end of a list, such as the last film: the end stop.
    func wall() { feel.play(.wall) }

    func lensRested() {
        guard !isLocked else { return }
        guard lensIsRefusing == nil else { return feel.play(.refused) }
        play(dial.cancel())                       // a drag or coast in progress stops where it is, before the hold
        camera.setLocked(true)
        isLocked = true
        feel.play(.lockBump)
        holdFired = false
        holdGeneration += 1
        holdTask?.cancel()
        guard canSetWhiteFromGreyCard else { return }
        let generation = holdGeneration, restedAt = clock()
        holdTask = Task { [weak self, delay = holdDelay] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.readGreyCard(generation, since: restedAt)
        }
    }

    /// White balance can be set from the picture's centre: Pro is on, WB is lit and the screen gave a sample.
    var canSetWhiteFromGreyCard: Bool { isPro && dial.lit == .whiteBalance && greyCardSample != nil }

    /// VoiceOver's way to the same reading as the hold, with no hold: the next metered frame's centre, with the same results.
    func setWhiteFromGreyCard() {
        guard canSetWhiteFromGreyCard else { return }
        holdGeneration += 1
        holdTask?.cancel()
        let generation = holdGeneration, from = clock()
        holdTask = Task { [weak self] in await self?.readGreyCard(generation, since: from) }
    }

    /// This hold is the latest, and white balance is still the lit key in Pro.
    private func holdIsCurrent(_ generation: Int) -> Bool { generation == holdGeneration && isPro && dial.lit == .whiteBalance }

    /// The newest centre from a frame committed at or after `since`, waiting one frame interval and a margin for it (a slow shutter draws
    /// once a shutter long); nil if none comes or a later touch has taken over.
    private func freshCentre(since: Double, _ generation: Int) async -> SIMD3<Double>? {
        let deadline = clock() + max(shutterSeconds, 1.0 / 30) + 0.3
        while generation == holdGeneration, !Task.isCancelled {   // a cancelled sleep returns at once: don't spin on the main actor
            if let sample = greyCardSample?(), sample.at >= since { return sample.centre }
            guard clock() < deadline else { return nil }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return nil
    }

    private func refuseCard(_ generation: Int) {
        guard generation == holdGeneration else { return }       // a later touch owns the lens now
        feel.play(.refused)
        if isLocked { cardRefusal = Self.noGreyCard }
        announce(Self.noGreyCard)
    }

    /// Sets white from the picture's centre as it is after `since`. A hold does not fire this touch; every await is followed by a check
    /// that this is still the latest hold.
    private func readGreyCard(_ generation: Int, since: Double) async {
        guard holdIsCurrent(generation) else { return }
        holdFired = true
        guard let centre = await freshCentre(since: since, generation) else { return refuseCard(generation) }
        guard holdIsCurrent(generation) else { return }
        let white = await camera.measureWhite(centre: centre)
        guard holdIsCurrent(generation) else { return }
        // A reading well off the dial's ends is not a neutral white the dial can hold: refuse it rather than mark a wrong white CARD.
        let kelvins = dial.ladders[.whiteBalance]?.stops.compactMap(\.value) ?? []
        guard let white, white.kelvin.isFinite, let low = kelvins.min(), let high = kelvins.max(),
              white.kelvin >= low - 100, white.kelvin <= high + 100 else { return refuseCard(generation) }
        applyMeasured(kelvin: white.kelvin, tint: white.tint, card: true)
        feel.play(.lockBump)
        let tint = Int(white.tint.rounded()), set = dial.stop(for: .whiteBalance).value ?? white.kelvin
        show("GREY CARD", saying: "White set from the grey card: \(Self.whole(set)) K, tint \(tint < 0 ? "\u{2212}" : "+")\(abs(tint)).")
    }

    func lensLifted(fired: Bool) {
        if !holdFired { holdTask?.cancel() }       // a reading under way finishes: its touch is spent
        cardRefusal = nil
        guard isLocked else { return }
        isLocked = false
        let held = holdFired
        holdFired = false
        guard fired, !held else { return unlockIfIdle() }
        shots += 1
        feel.play(.shutterSnap)
        guard let onFire else { return unlockIfIdle() }
        // The camera stays held until the photograph is taken, so it is taken at the exposure the rest held.
        capturing += 1
        if let held = readback?.shutter, held > 0.25 { exposingSeconds = held; exposingLabel = Self.shutterLabel(held, dial.ladders[.shutter]) }
        Task { [weak self] in
            let result = await onFire()
            guard let self else { return }
            capturing -= 1
            exposingSeconds = nil; exposingLabel = nil
            unlockIfIdle()
            show(result)
        }
    }

    /// The ladder's name for a shutter, without the quote mark the dial puts after whole seconds.
    private static func shutterLabel(_ seconds: Double, _ ladder: Ladder?) -> String {
        guard let ladder, !ladder.stops.isEmpty else { return String(format: "%g", seconds) }
        return ladder.stops[ladder.index(nearest: seconds)].label.replacingOccurrences(of: "\"", with: "")
    }

    /// Releases the camera unless a capture is still being taken or the lens is resting again.
    private func unlockIfIdle() {
        if capturing == 0 && !isLocked { camera.setLocked(false) }
    }

    // MARK: - Camera

    /// Plays what the dial gave, in order, then tells the camera if a value changed.
    private func play(_ feels: [ControlFeel]) {
        for f in feels { feel.play(f) }
        // A wall on a fixed value: say why, in a toast over the readout.
        if feels.contains(.wall), let face = keys.first(where: \.isLit), face.mark == .fixed {
            refuse(face.name == "APERTURE" ? "This lens's aperture is fixed at \(face.value)" : "\(ControlStyle.fullName(face.name)) is fixed at \(face.value)")
        }
        send()
    }

    private func refuse(_ why: String) {
        if refusal != why { announce(why) }
        refusal = why
        refusalTask?.cancel()
        refusalTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.refusal = nil
        }
    }

    private func send() {
        let dialled = dial.stop(for: .whiteBalance).value   // the dial keeps its stop while Pro is off, so the card survives Pro off and on
        if greyCard && dialled != cardKelvin { greyCard = false; cardKelvin = nil; whiteTint = 0 }
        if dialled == nil { whiteTint = 0 }             // automatic has no tint to keep
        let kelvin = isPro ? dialled : nil
        let orders = isPro ? Orders(exposure: plan.command, focus: dial.stop(for: .focus).value, kelvin: kelvin, tint: whiteTint)
                           : Orders(exposure: .automatic, focus: nil, kelvin: nil, tint: 0)
        if sentBias != bias { sentBias = bias; camera.setBias(bias) }
        let last = sent
        sent = orders
        if last?.exposure != orders.exposure { camera.setExposure(orders.exposure) }
        if last == nil || last?.focus != orders.focus { camera.setFocus(lensPosition: orders.focus) }
        if last == nil || last?.kelvin != orders.kelvin || last?.tint != orders.tint { camera.setWhiteBalance(kelvin: orders.kelvin, tint: orders.tint) }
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
        let a = limits.abilities
        // A camera that can neither lock ISO nor choose it beside a set shutter cannot take a set shutter either.
        return dial.setAllowed(a.canLockISO || a.canSetShutterWithAutoISO ? nil : automaticOnly(.shutter), for: .shutter)
            + dial.setAllowed(a.canLockISO ? nil : automaticOnly(.iso), for: .iso)
            + dial.setAllowed(limits.canSetFocus ? nil : automaticOnly(.focus), for: .focus)
    }

    private func automaticOnly(_ key: ControlKey) -> Set<Int> { Set([dial.ladders[key]?.autoIndex].compactMap { $0 }) }

    /// The camera would not take a value it was given for `key`: that key goes back to automatic, and the hand feels the refusal.
    private func refused(_ key: ControlKey) {
        play(dial.setAllowed(automaticOnly(key), for: key) + [.refused])
    }

    private static func ladders(for l: CameraLimits) -> [Ladder] {
        [.shutter(fastest: l.shutterFastest, slowest: l.shutterSlowest), .iso(lowest: l.isoLowest, highest: l.isoHighest),
         .aperture(stops: l.apertureStops), .focus, .whiteBalance(coolest: l.kelvinCoolest, warmest: l.kelvinWarmest)]
    }

    /// The pill's word for a result and the sentence VoiceOver says. The result's own sentences are kept whole in the latter.
    nonisolated static func notice(for result: CaptureResult, frameLabel: (Int) -> String) -> (word: String, sentence: String) {
        switch result {
        case .saved(let frame):
            return ("SAVED · " + frameLabel(frame), "Saved, frame \(frameLabel(frame)).")
        case .savedNotInPhotos(_, let why):
            let word = switch why { case CaptureModel.photosOff: "PHOTOS OFF"; case CaptureModel.notDeveloped: "NOT DEVELOPED"; default: "NOT IN PHOTOS" }
            return (word, "Saved, not in Photos. " + why)
        case .notSaved(let why):
            let word = switch why {
            case CaptureModel.storageFull: "STORAGE FULL"
            case CaptureModel.notKept: "NOT KEPT"
            case _ where CaptureModel.cameraFailures.contains(why): "CAMERA FAILED"
            default: "CAMERA BUSY"
            }
            return (word, "Not saved. " + why)
        }
    }

    func show(_ result: CaptureResult) {
        let (word, sentence) = Self.notice(for: result, frameLabel: frameLabel)
        show(word, saying: sentence)
    }

    /// Replaces the pill's second line for two seconds.
    func show(_ word: String, saying sentence: String) {
        notice = word
        noticeSentence = sentence
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.notice = nil
            self?.noticeSentence = nil
        }
    }
}
