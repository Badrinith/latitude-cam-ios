//
//  WaistLevelModel.swift
//  LatitudeCam
//
//  The mechanism behind the Waist Level controls: roll, shutter and aperture
//  wheels, focus knob, wind crank, rewind knob, release and loupe. Views send
//  it gestures; it answers with MechanismEvents (only when a value actually
//  changes) and builds the RenderSettings the camera gets.
//

import Combine
import CoreMedia
import Foundation

enum MechanismEvent: CaseIterable {
    case ratchet, crankStop, focusTexture, focusEndStop, afDetent, wheelDetent, wheelAutoDetent,
         halfPress, shutterFire, shutterLocked, loupeOn, loupeOff, rewindDrag, rewindDone,
         endStop, windAbandoned
}

enum FocusSetting: Equatable {
    case auto
    case manual(Double)   // 0 near limit … 1 ∞
}

/// A detent on the focus scale; the styles with discrete focus controls set these.
enum FocusStop: CaseIterable, Equatable {
    case m0_9, m1, m1_5, m2, m3, m5, m10, infinity, auto

    var label: String {
        switch self {
        case .m0_9: "0.9"
        case .m1: "1"
        case .m1_5: "1.5"
        case .m2: "2"
        case .m3: "3"
        case .m5: "5"
        case .m10: "10"
        case .infinity: "∞"
        case .auto: "AF"
        }
    }

    // shortcut: guessed table, until lens calibration exists
    var lensPosition: Double? {
        switch self {
        case .m0_9: 0.0
        case .m1: 0.08
        case .m1_5: 0.3
        case .m2: 0.45
        case .m3: 0.6
        case .m5: 0.75
        case .m10: 0.88
        case .infinity: 1.0
        case .auto: nil
        }
    }
}

/// Stands in until the camera reports its format: no stops, so the SIM wheel.
/// Anything without an iris is allowed here because CameraManager re-validates
/// every request against the real format before it touches the device.
private struct UnreportedCapability: ApertureCapability {
    var isVariable: Bool { false }
    var recommendedStops: [Float] { [] }
    func supports(aperture: Float?, duration: CMTime?, iso: Float) -> Bool { aperture == nil }
}

@MainActor
final class WaistLevelModel: ObservableObject {
    static let focusTravel: Double = 300       // degrees, near → ∞
    static let afDetentDegrees: Double = 20    // past ∞ into AF
    static let focusTextureDegrees: Double = 6
    static let ratchetDegrees: Double = 30
    static let crankTurn: Double = 360
    static let rewindDragDegrees: Double = 45
    static let rewindTurns: Double = 720

    let rolls: RollStore
    let events = PassthroughSubject<MechanismEvent, Never>()

    @Published private(set) var shutterIndex = 0   // into ShutterStop.ladder; 0 = A
    @Published private(set) var apertureIndex: Int
    @Published private(set) var focus: FocusSetting = .auto
    @Published private(set) var crankAngle: Double = 0
    @Published private(set) var rewindAngle: Double = 0
    @Published private(set) var halfPressed = false
    @Published private(set) var loupe = false
    /// The last request the resolver accepted; kept when a new one is refused.
    private(set) var request: ExposureRequest?

    var capability: ApertureCapability = UnreportedCapability() {
        didSet {
            if ExposureResolver.wheel(for: capability) != ExposureResolver.wheel(for: oldValue) {
                apertureIndex = Self.defaultApertureIndex(for: capability)
            }
            // The placeholder took any speed; snap to the nearest one the real format lands.
            let landable = landableShutterIndices
            if !landable.contains(shutterIndex) {
                shutterIndex = landable.filter { $0 > 0 }
                    .min { abs($0 - shutterIndex) < abs($1 - shutterIndex) } ?? 0
            }
            resolve()
        }
    }

    private weak var readout: ExposureReadout?
    private var afOvershoot: Double = 0
    private var afLock: Float?             // lens position held by a half-press on AF
    private var aeLock: ExposureRequest?   // A made explicit by a half-press
    private var bag: Set<AnyCancellable> = []

    init(rolls: RollStore = RollStore(), readout: ExposureReadout? = nil) {
        self.rolls = rolls
        self.readout = readout
        self.apertureIndex = Self.defaultApertureIndex(for: UnreportedCapability())
        loadNeutralIfEmpty()
        rolls.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &bag)
        readout?.$capability.compactMap { $0 }
            .sink { [weak self] in self?.capability = $0 }
            .store(in: &bag)
        resolve()
    }

    // MARK: Roll

    var roll: Roll { rolls.current! }   // never nil: loadNeutralIfEmpty after every rewind

    private func loadNeutralIfEmpty() {
        // shortcut: auto-loads Neutral×12 until the Shelf exists (roadmap phase 2)
        if rolls.current == nil { rolls.load(Roll(stock: FilmPreset.all[0])!) }
    }

    /// The next or previous stock on the shelf, only while the roll is blank:
    /// the stock can't change mid-roll (waist-level spec §6.1).
    @discardableResult
    func changeStock(by step: Int) -> Bool {
        let all = FilmPreset.all
        guard roll.shot == 0, let i = all.firstIndex(where: { $0.id == roll.stockID }),
              let fresh = Roll(stock: all[(i + step % all.count + all.count) % all.count],
                               length: roll.length, push: roll.push) else {
            emit(.endStop)
            return false
        }
        rolls.rewind()   // a blank roll is dropped, not kept in history
        rolls.load(fresh)
        // A new box speed can change which speeds land.
        if !landableShutterIndices.contains(shutterIndex) {
            shutterIndex = landableShutterIndices.min { abs($0 - shutterIndex) < abs($1 - shutterIndex) } ?? 0
        }
        emit(.wheelDetent)
        resolve()
        return true
    }

    // MARK: Wheels

    var shutter: ShutterStop { ShutterStop.ladder[shutterIndex] }
    var wheel: ApertureWheel { ExposureResolver.wheel(for: capability) }

    /// One detent per call, onto the next stop the camera accepts.
    func turnShutter(by step: Int) {
        let landable = landableShutterIndices
        guard let next = step > 0 ? landable.first(where: { $0 > shutterIndex })
                                  : landable.last(where: { $0 < shutterIndex }) else { return emit(.endStop) }
        land(shutter: next)
    }

    /// Straight to the nearest landable speed. A is a mode, so only index 0 itself lands on it.
    func setShutter(index: Int) {
        let pool = index == 0 ? landableShutterIndices : landableShutterIndices.filter { $0 > 0 }
        guard let next = pool.min(by: { abs($0 - index) < abs($1 - index) }), next != shutterIndex else { return }
        land(shutter: next)
    }

    private func land(shutter next: Int) {
        shutterIndex = next
        emit(next == 0 ? .wheelAutoDetent : .wheelDetent)
        resolve()
    }

    var landableShutterIndices: [Int] {
        let ok = ExposureResolver.landableShutterStops(apertureIndex: apertureIndex, iso: roll.iso,
                                                       capability: capability)
        return ShutterStop.ladder.indices.filter { ok.contains(ShutterStop.ladder[$0]) }
    }

    /// What a frame is filed under: the wheel's speed, or on A what the meter chose.
    var shutterDenominator: Int {
        if case .speed(let d) = shutter { return d }
        let s = aeLock?.duration?.seconds ?? readout?.exposureDuration ?? 0
        return s > 0 ? max(1, Int((1 / s).rounded())) : 60   // 60: nothing reported yet
    }

    func turnAperture(by step: Int) {
        let landable = landableApertureIndices
        guard let next = step > 0 ? landable.first(where: { $0 > apertureIndex })
                                  : landable.last(where: { $0 < apertureIndex }) else { return emit(.endStop) }
        land(aperture: next)
    }

    func setAperture(index: Int) {
        guard let next = landableApertureIndices.min(by: { abs($0 - index) < abs($1 - index) }),
              next != apertureIndex else { return }
        land(aperture: next)
    }

    private func land(aperture next: Int) {
        apertureIndex = next
        emit(.wheelDetent)
        resolve()
    }

    var landableApertureIndices: [Int] {
        ExposureResolver.landableApertureIndices(shutter: shutter, iso: roll.iso, capability: capability)
    }

    private static func defaultApertureIndex(for capability: ApertureCapability) -> Int {
        switch ExposureResolver.wheel(for: capability) {
        case .real: return 0
        case .simulated(let stops): return stops.firstIndex(of: 16) ?? stops.count - 1
        }
    }

    private func resolve() {
        if let r = ExposureResolver.request(shutter: shutter, apertureIndex: apertureIndex,
                                            iso: roll.iso, capability: capability) {
            request = r
        }
    }

    // MARK: Focus

    func turnFocus(byDegrees d: Double) {
        switch focus {
        case .auto:
            guard d < 0 else { return }
            focus = .manual(1)
            afOvershoot = 0
            emit(.afDetent)
        case .manual(let v):
            let raw = v + d / Self.focusTravel
            if raw > 1 {
                afOvershoot += d - (1 - v) * Self.focusTravel   // in degrees, so 20° is exactly 20
                if afOvershoot >= Self.afDetentDegrees {
                    focus = .auto
                    afOvershoot = 0
                    emit(.afDetent)
                    return
                }
            } else {
                afOvershoot = 0
            }
            let next = min(max(raw, 0), 1)
            guard next != v else { return }
            focus = .manual(next)
            let bucket = { (x: Double) in Int(x * Self.focusTravel / Self.focusTextureDegrees) }
            if next == 0 { emit(.focusEndStop) }
            else if bucket(next) != bucket(v) { emit(.focusTexture) }
        }
    }

    var focusStop: FocusStop {
        guard case .manual(let v) = focus else { return .auto }
        return FocusStop.allCases.filter { $0 != .auto }
            .min { abs($0.lensPosition! - v) < abs($1.lensPosition! - v) }!
    }

    func setFocus(_ stop: FocusStop) {
        let next: FocusSetting = stop.lensPosition.map { .manual($0) } ?? .auto
        guard next != focus else { return }
        let touchesAF = focus == .auto || next == .auto
        focus = next
        afOvershoot = 0
        emit(touchesAF ? .afDetent : stop == .m0_9 ? .focusEndStop : .focusTexture)
    }

    // MARK: Crank and rewind

    /// Clockwise only, one full turn to wind. Inert while cocked or finished.
    func turnCrank(byDegrees d: Double) {
        guard d > 0, !roll.cocked, !roll.isFinished else { return }
        let old = crankAngle
        crankAngle += d
        let clicks = Int(min(crankAngle, Self.crankTurn - 0.001) / Self.ratchetDegrees)
            - Int(old / Self.ratchetDegrees)
        for _ in 0..<max(0, clicks) { emit(.ratchet) }
        guard crankAngle >= Self.crankTurn else { return }
        crankAngle = 0
        var wound = false
        rolls.update { wound = $0.wind() }
        guard wound else { return }
        unlock()   // the last frame's AE/AF lock lasts until the next frame is wound on
        emit(.crankStop)
    }

    /// Let go of a partial wind: the turn is thrown away.
    func abandonWind() {
        guard !roll.cocked, !roll.isFinished, crankAngle > 0 else { return }
        crankAngle = 0
        emit(.windAbandoned)
    }

    /// Two full clockwise turns in one gesture take the roll out; turning back
    /// takes off what was turned, so jitter never adds up.
    func turnRewind(byDegrees d: Double) {
        let old = rewindAngle
        rewindAngle = max(0, rewindAngle + d)
        let drags = Int(min(rewindAngle, Self.rewindTurns - 0.001) / Self.rewindDragDegrees)
            - Int(old / Self.rewindDragDegrees)
        for _ in 0..<max(0, drags) { emit(.rewindDrag) }
        guard rewindAngle >= Self.rewindTurns else { return }
        rewindAngle = 0
        crankAngle = 0
        rolls.rewind()
        unlock()
        emit(.rewindDone)
        loadNeutralIfEmpty()   // same shortcut as above, until the Shelf (roadmap phase 2)
        resolve()
    }

    /// End of a rewind gesture: the next one starts from nothing.
    func endRewind() { rewindAngle = 0 }

    // MARK: Release and loupe

    /// Touch-down: the half-press. Locks AF on the AF position and AE on A.
    func pressDown() {
        guard !halfPressed else { return }
        halfPressed = true
        emit(.halfPress)
        if focus == .auto, let readout { afLock = readout.lensPosition }
        if shutter == .auto, let readout, readout.exposureDuration > 0 {
            let lock = ExposureRequest(lensAperture: request?.lensAperture,
                                       duration: CMTime(seconds: readout.exposureDuration,
                                                        preferredTimescale: 1_000_000),
                                       iso: Float(roll.iso))
            if capability.supports(aperture: lock.lensAperture, duration: lock.duration, iso: lock.iso) {
                aeLock = lock
            }
        }
    }

    /// Lift inside the button: the full press. The frame counts only when
    /// `capture` says the camera took it; otherwise the release is locked and
    /// the roll is untouched. A fired frame keeps its AE/AF lock until the wind.
    func release(capture: () -> Bool) {
        halfPressed = false
        guard roll.cocked, !roll.isFinished, capture() else {
            unlock()
            emit(.shutterLocked)
            return
        }
        emit(.shutterFire)
        rolls.update { $0.fire() }
        if roll.isFinished { unlock() }   // no wind follows the last frame
    }

    /// Lift outside, or the touch was taken away: no frame, no lock.
    func cancelRelease() {
        guard halfPressed else { return }
        halfPressed = false
        unlock()
    }

    private func unlock() { afLock = nil; aeLock = nil }

    /// The touch went away without an end (scene change, style switch): drop every gesture in flight.
    func interruptGestures() {
        cancelRelease()
        abandonWind()
        endRewind()
        setLoupe(false)
    }

    func setLoupe(_ on: Bool) {
        guard on != loupe else { return }
        loupe = on
        emit(on ? .loupeOn : .loupeOff)
    }

    // MARK: Render

    /// `wideZoom` is the camera's reported factor for its wide lens. On a virtual
    /// device 1.0 is the ultra-wide, so the literal is only right before the
    /// camera has published its lenses.
    func renderSettings(base: RenderSettings, wideZoom: Double = 1) -> RenderSettings {
        var s = base
        s.filmID = roll.stockID
        s.iso = roll.iso
        s.exposureRequest = aeLock ?? request ?? base.exposureRequest
        // Spec §6.2/6.3/6.9: no compensation, no peaking on the glass, no tap
        // metering, the main camera at 1×. None of Top Plate's settings carry over.
        // shortcut: the lens and front camera are still Top Plate's (capture() refuses
        // RAW on the front camera, which locks the release); force the back main lens on
        // appear when Waist Level becomes the default deck.
        s.ev = 0
        s.focusPeaking = false
        s.metering = "MATRIX"
        s.pointOfInterest = CGPoint(x: 0.5, y: 0.5)
        s.zoomFactor = wideZoom
        s.lockDaylightWhiteBalance = true
        s.cropHeightOverWidth = 1   // spec §6.2: the saved JPEG is square
        s.kelvin = Double(roll.stock.balance.renderKelvin)
        switch focus {
        case .auto:
            s.autoFocus = afLock == nil
            if let afLock { s.lensPosition = Double(afLock) }
        case .manual(let v):
            s.autoFocus = false
            s.lensPosition = v
        }
        if case .simulated(let stops) = wheel {
            s.aperture = stops[apertureIndex]
            s.portrait = stops[apertureIndex] < 16
        }
        return s
    }

    private func emit(_ e: MechanismEvent) { events.send(e) }
}
