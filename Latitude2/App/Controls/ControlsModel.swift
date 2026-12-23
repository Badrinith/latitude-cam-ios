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
    private(set) var dial: DialModel {
        didSet {
            if lit != dial.lit { lit = dial.lit }
            if isCoasting != dial.isCoasting { isCoasting = dial.isCoasting }
        }
    }
    /// The dial's own, apart from it: what follows only these is not drawn again at every step of a turn.
    private(set) var lit = ControlKey.exposure
    private(set) var isCoasting = false
    private(set) var isLocked = false
    /// The pill's second line for two seconds: a few words.
    private(set) var notice: String?
    /// The notice as a full sentence, for VoiceOver.
    private(set) var noticeSentence: String?
    /// Counts firings: the lens, the Camera Control button and VoiceOver all fire through `lensLifted`, and the flash follows this.
    private(set) var shots = 0
    /// Set while a still longer than a quarter second is being taken: the shutter the camera held at the fire, in seconds.
    private(set) var exposingSeconds: Double?
    /// The same shutter as the ladder names it ("1", "0.4", "1/3"), for the sentence.
    private(set) var exposingLabel: String?
    /// The manual controls are in use. Off, every one is automatic and exposure 0; what was set by hand comes back when they are on again.
    var isPro = Preferences.pro {
        didSet {
            guard isPro != oldValue else { return }
            Preferences.pro = isPro
            if isPro { restore(); relight(.shutter) } else {
                kept = ControlKey.allCases.compactMap { key in dial.stop(for: key).value.map { (key, $0) } }
                keptCard = greyCard ? whiteTint : nil
                rings = .main; returnToAutomatic(); relight(.exposure)
            }
        }
    }
    @ObservationIgnored private var kept: [(ControlKey, Double)] = []
    @ObservationIgnored private var keptCard: Double?         // a grey card's exact tint, which lies between two stops
    private func restore() {
        for (key, value) in kept where dial.ladders[key]?.isFixed == false && (key != .exposure || bias == 0) {
            dial.place(key, at: dial.ladders[key]!.index(nearest: value))
        }
        if let tint = keptCard { whiteTint = tint; greyCard = true; cardStops = whiteStops }
        kept = []; keptCard = nil
        send()
    }
    /// Its scale is put away: a finger on the picture and the button mean what they always do.
    func finish() {
        if rings != .main { rings = .main }
        if asksWhite { asksWhite = false }
    }

    /// Which rings the barrel shows: exposure (or, in Pro, aperture, shutter and ISO), focus, or white balance.
    enum Rings { case main, focus, white }
    private(set) var rings = Rings.main
    /// The button reads a grey card instead of taking a photograph: asked for at the Tint ring's end, over once a white ring is turned.
    var asksWhite = false

    /// A value in Pro's row, or the focus asked for from anywhere: its ring comes up, in Pro, which it turns on.
    func show(_ key: ControlKey) {
        let next: Rings = key == .focus ? .focus : key == .whiteBalance || key == .tint ? .white : .main
        isPro = true
        if rings != next { rings = next; asksWhite = false }
        relight(key)
    }

    /// A tap on the picture focuses there, so a focus set by hand goes back to the camera first.
    func focusesByTap() {
        guard !isAutomatic(.focus), !isLocked else { return }
        dial.home(.focus)
        send()
    }

    /// Exposure compensation in stops, in thirds within ±3.
    var bias: Double { dial.stop(for: .exposure).value ?? 0 }
    @ObservationIgnored private var sentBias = 0.0

    private var limits: CameraLimits
    /// The exact tint a grey-card reading found; the ring stands on the nearest stop. It belongs to the card: a turn or A drops it.
    @ObservationIgnored private var whiteTint = 0.0
    private var readback: CameraReadback?      // nil until the camera first reports
    @ObservationIgnored private let camera: CameraControl
    @ObservationIgnored private let feel: FeelPlayer
    @ObservationIgnored private let reduceMotion: @MainActor () -> Bool
    @ObservationIgnored private var sent: Orders?      // nil until the first send
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    /// The white balance was set from a grey card and has not been turned since; the WB key's mark reads CARD.
    private(set) var greyCard = false
    /// The kelvin and tint the card reading put the rings on: any others clear the mark.
    @ObservationIgnored private var cardStops: [Double?] = []
    /// The picture's centre, linear RGB, set by the screen.
    /// With when its frame was committed (CACurrentMediaTime), so a reading from before the rest can be told from one after it.
    @ObservationIgnored var greyCardSample: (() -> (centre: SIMD3<Double>, at: Double)?)?
    /// Says a sentence aloud to VoiceOver; set by the screen.
    @ObservationIgnored var announce: (String) -> Void = { _ in }
    @ObservationIgnored var clock: () -> Double = { CACurrentMediaTime() }
    static let noGreyCard = "No grey card in the centre: fill it with something neutral, not too dark or bright."
    @ObservationIgnored private var cardTask: Task<Void, Never>?
    @ObservationIgnored private var cardGeneration = 0    // each press takes the next; only the latest may apply a reading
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

    static func name(_ key: ControlKey) -> String {
        switch key {
        case .shutter: "Shutter"; case .iso: "ISO"; case .aperture: "Aperture"; case .focus: "Focus"
        case .whiteBalance: "White balance"; case .exposure: "Exposure"; case .tint: "Tint"
        }
    }

    init(camera: CameraControl, feel: FeelPlayer, reduceMotion: @escaping @MainActor () -> Bool) {
        self.camera = camera
        self.feel = feel
        self.reduceMotion = reduceMotion
        limits = camera.limits
        dial = DialModel(ladders: Dictionary(uniqueKeysWithValues: Self.ladders(for: camera.limits).map { ($0.key, $0) }), lit: Preferences.pro ? .shutter : .exposure)
        lit = dial.lit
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

    /// One for every key, in ControlKey order.
    var keys: [KeyFace] { ControlKey.allCases.map(face) }

    func face(_ key: ControlKey) -> KeyFace {
        let stop = dial.stop(for: key)
        var mark = plan.marks[key] ?? (stop.value == nil ? .auto : .none)
        // The lens rest holds an automatic exposure or focus where it is, once the camera says it does. A set value is held already.
        if isLocked, readback?.isLocked == true, key != .whiteBalance, mark == .auto { mark = .held }
        if key == .whiteBalance, greyCard { mark = .card }
        let value = (mark == .none || mark == .card) && stop.value != nil ? stop.label : live(key)
        return KeyFace(name: Self.name(key), value: value, mark: mark, isLit: key == dial.lit)
    }

    /// Where a key's ring stands, in stops: its own stop, or on automatic the camera's live value, so the ring follows the camera.
    func position(_ key: ControlKey) -> Double {
        guard dial.stop(for: key).value == nil, let ladder = dial.ladders[key] else { return dial.position(of: key) }
        return ladder.position(of: liveValue(key) ?? .nan)
    }

    /// The camera chooses this key's value: its A is lit.
    func isAutomatic(_ key: ControlKey) -> Bool { dial.stop(for: key).value == nil }


    /// Both the shutter and ISO are set by hand (or the camera is holding them): only then does the meter's offset say anything.
    var showsMeter: Bool { isPro && !isAutomatic(.shutter) && plan.marks[.iso] != .auto || isPro && !isAutomatic(.iso) }

    /// The meter's offset in thirds of a stop, as the readout shows it: "EV 0", "EV −⅓", "EV +1⅔"; "EV —" until the camera reports.
    var ev: String {
        guard let m = readback?.meterOffset, m.isFinite else { return "EV —" }
        return "EV " + Ladder.thirds(Self.whole(m * 3))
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
    var lensIsRefusing: String? { readback == nil ? "The camera is not ready." : shootingRefusal() }

    /// The white balance a shot is taken with: nil when automatic.
    var capturedWhite: CapturedWhite? {
        guard isPro, dial.stop(for: .whiteBalance).value != nil, let r = readback, r.kelvin.isFinite, r.tint.isFinite else { return nil }
        return CapturedWhite(kelvin: r.kelvin, tint: r.tint, greyCard: greyCard)
    }

    private func liveValue(_ key: ControlKey) -> Double? {
        guard let r = readback else { return nil }
        let v: Double = switch key {
        case .shutter: r.shutter
        case .iso: r.iso
        case .aperture: r.aperture
        case .focus: r.lensPosition
        case .whiteBalance: r.kelvin
        case .tint: r.tint
        case .exposure: bias
        }
        let signed = key == .focus || key == .tint || key == .exposure
        return v.isFinite && (signed || v > 0) ? v : nil
    }

    /// The camera's live value for a key, written like a stop of its ladder.
    private func live(_ key: ControlKey) -> String {
        if key == .focus, !isLocked, isAutomatic(.focus) { return "AF" }
        guard let v = liveValue(key) else { return "—" }
        switch key {
        case .shutter:
            let denominator = Self.whole(1 / v)
            return denominator > 1 ? "1/\(denominator)" : "\(max(Self.whole(v), 1))s"
        case .iso: return "\(Self.whole(v))"
        case .aperture:
            let one = String(format: "%.1f", v)
            return "ƒ" + (one.hasSuffix(".0") ? String(one.dropLast(2)) : one)
        case .whiteBalance: return "\(Self.whole(v / 100) * 100)K"
        case .focus, .tint, .exposure:
            guard let ladder = dial.ladders[key] else { return "—" }
            return ladder.stops[ladder.index(nearest: v)].label
        }
    }

    /// Rounded and held within a million, so an absurd report cannot trap the conversion.
    private static func whole(_ x: Double) -> Int { Int(min(max(x, -1e6), 1e6).rounded()) }

    // MARK: - Hand

    func light(_ key: ControlKey) { if key != dial.lit { play(relight(key)) } }

    /// Moves to another key. The finger or coast on the old one no longer turns anything. Its click is the caller's to play: a key
    /// that calls this has clicked under the finger already.
    @discardableResult private func relight(_ key: ControlKey) -> [ControlFeel] {
        let feels = dial.light(key)
        if !feels.isEmpty { fingerOnDial = false; settled() }
        return feels
    }

    /// The first movement of a ring the camera was setting: it starts from the value in use now, never from the end of the scale.
    /// Kelvin and tint are one white, so they are taken over together.
    private func takeOver() {
        let white = dial.lit == .whiteBalance || dial.lit == .tint
        if white { asksWhite = false }
        guard isAutomatic(white ? .whiteBalance : dial.lit) else { return }
        for key in white ? [.whiteBalance, .tint] : [dial.lit] {
            if let v = liveValue(key), let ladder = dial.ladders[key] { dial.place(key, at: ladder.index(nearest: v)) }
        }
    }

    /// A ring's A: back to the camera's choice, or, automatic already, hold the value in use now.
    func toggleAutomatic(_ key: ControlKey) {
        relight(key)
        guard turns(newGesture: true) else { return }
        if isAutomatic(key) {
            takeOver()
            feel.play(isAutomatic(key) ? .refused : .fullStop)
            if isAutomatic(key) { sayWhyFixed(key) }
        } else {
            dial.home(key)
            if key == .whiteBalance { dial.home(.tint) }
            feel.play(.autoStop)
            settled()
        }
        send()
    }

    private func sayWhyFixed(_ key: ControlKey) {
        switch key {
        case .aperture: refuse("This lens's aperture is fixed at \(face(key).value).")
        case .focus: refuse("This lens's focus is fixed.")
        case .shutter, .iso: refuse("This camera sets its \(key == .iso ? "ISO" : "shutter") itself.")
        default: break
        }
    }

    /// Every ring automatic, exposure 0, the lens rest's hold released.
    private func returnToAutomatic() {
        for key in ControlKey.allCases { dial.home(key) }
        settled()
        cardTask?.cancel()
        if isLocked { isLocked = false; unlockIfIdle() }
        send()
    }
    func dragBegan() { guard turns(newGesture: true) else { return }; fingerOnDial = true; play(dial.beginDrag()); turned() }
    func dragged(byDegrees degrees: Double) { guard turns() else { return }; if degrees != 0 { takeOver() }; play(dial.drag(byDegrees: degrees)); turned() }
    func dragEnded(velocity: Double) { fingerOnDial = false; play(dial.endDrag(velocity: velocity, reduceMotion: reduceMotion())); turned() }
    func dragCancelled() { fingerOnDial = false; play(dial.cancel()); turned() }
    func tick(seconds: Double) { guard turns() else { return }; play(dial.coast(seconds: seconds)); turned() }
    func step(_ by: Int) { guard turns(newGesture: true) else { return }; takeOver(); play(dial.step(by)); turned() }

    /// A coast stopped by something other than the ring: the value shown over the picture is let go as after any turn.
    private func settled() { if isTurning { turned() } }

    /// Keeps `isTurning` up while a finger is on the dial or it coasts, and lets it fall 0.8 s after the last movement.
    private func turned() {
        if !isTurning { isTurning = true }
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
        guard isLocked || bracketing, bracketing || (dial.lit != .whiteBalance && dial.lit != .tint) else { return true }
        if !refusalFelt { refusalFelt = true; feel.play(.refused) }
        return false
    }

    /// Exposure's compensation is there in Auto too, so it is only lit; any other control is manual.
    func select(_ key: ControlKey, index: Int) {
        if key != .exposure { show(key) } else { relight(key) }
        select(index: index)
    }

    /// Puts the lit key on stop `index`, from the Camera Control button's list; the automatic stop hands it back to the camera.
    func select(index: Int) {
        guard turns(newGesture: true), index != dial.index[dial.lit], let ladder = dial.ladders[dial.lit], ladder.stops.indices.contains(index) else { return }
        if ladder.stops[index].value == nil { return toggleAutomatic(dial.lit) }
        takeOver()
        dial.place(dial.lit, at: index)
        play([dial.index[dial.lit] == index ? .tick : .wall])
        turned()
    }

    /// Puts the white balance on a grey-card reading: the rings go to the nearest stops and the camera gets the reading's own tint, in one send.
    func applyMeasured(kelvin: Double, tint: Double) {
        guard let kelvins = dial.ladders[.whiteBalance], !kelvins.stops.isEmpty, let tints = dial.ladders[.tint] else { return }
        whiteTint = tint.isFinite ? tint : 0
        dial.place(.whiteBalance, at: kelvins.index(nearest: kelvin))
        dial.place(.tint, at: tints.index(nearest: whiteTint))
        greyCard = true
        cardStops = whiteStops
        send()
    }
    private var whiteStops: [Double?] { [dial.stop(for: .whiteBalance).value, dial.stop(for: .tint).value] }

    /// A button going down under the finger: the click is felt on the way down.
    func press() { feel.play(.keyClick) }

    /// Video mode, once the camera has one: the button then starts and stops a clip.
    var clips: ClipModel?
    @ObservationIgnored var filmGrain: () -> Double = { 0 }
    @ObservationIgnored private var stopping = false      // the button is down to end the clip

    func lensRested() {
        guard !isLocked else { return }
        if countdown != nil { return cancelTimer() }          // a second press calls the self-timer off
        if clips?.isRolling == true { stopping = true; return }       // always: a full phone must not keep a clip from ending
        guard lensIsRefusing == nil, !bracketing else { return feel.play(.refused) }
        if measuresWhite { return measureWhite() }
        play(dial.cancel())                       // a drag or coast in progress stops where it is, before the hold
        settled()
        camera.setLocked(true)
        isLocked = true
        feel.play(.lockBump)
    }

    /// The white-balance rings are up and the card was asked for: the button reads the grey card in the picture's centre instead of taking a photograph.
    var measuresWhite: Bool { isPro && rings == .white && asksWhite && greyCardSample != nil }

    /// Reads the card on the next metered frame; the main rings come back once white is set, so the next press takes the photograph.
    func measureWhite() {
        guard measuresWhite else { return }
        feel.play(.keyClick)
        cardGeneration += 1
        cardTask?.cancel()
        let generation = cardGeneration, from = clock()
        cardTask = Task { [weak self] in await self?.readGreyCard(generation, since: from) }
    }

    private func readingIsCurrent(_ generation: Int) -> Bool { generation == cardGeneration && measuresWhite && !Task.isCancelled }

    /// The newest centre from a frame committed at or after `since`, waiting one frame interval and a margin for it (a slow shutter draws
    /// once a shutter long); nil if none comes or a later press has taken over.
    private func freshCentre(since: Double, _ generation: Int) async -> SIMD3<Double>? {
        let deadline = clock() + max(shutterSeconds, 1.0 / 30) + 0.3
        while generation == cardGeneration, !Task.isCancelled {   // a cancelled sleep returns at once: don't spin on the main actor
            if let sample = greyCardSample?(), sample.at >= since { return sample.centre }
            guard clock() < deadline else { return nil }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return nil
    }

    private func refuseCard(_ generation: Int) {
        guard readingIsCurrent(generation) else { return }
        feel.play(.refused)
        refuse(Self.noGreyCard)
    }

    /// Sets white from the picture's centre as it is after `since`. Every await is followed by a check that this is still the latest press.
    private func readGreyCard(_ generation: Int, since: Double) async {
        guard let centre = await freshCentre(since: since, generation) else { return refuseCard(generation) }
        guard readingIsCurrent(generation) else { return }
        let white = await camera.measureWhite(centre: centre)
        guard readingIsCurrent(generation) else { return }
        // A reading well off the ring's ends is not a neutral white the ring can hold: refuse it rather than mark a wrong white.
        let kelvins = dial.ladders[.whiteBalance]?.stops.compactMap(\.value) ?? []
        guard let white, white.kelvin.isFinite, let low = kelvins.min(), let high = kelvins.max(),
              white.kelvin >= low - 100, white.kelvin <= high + 100 else {
            sent?.kelvin = .nan; send()                 // the camera may have taken the reading: put its white back
            return refuseCard(generation)
        }
        applyMeasured(kelvin: white.kelvin, tint: white.tint)
        feel.play(.lockBump)
        finish()
        relight(.shutter)
        let tint = Int(white.tint.rounded()), set = dial.stop(for: .whiteBalance).value ?? white.kelvin
        show("White set, \(Self.whole(set)) K", saying: "White set from the grey card: \(Self.whole(set)) K, tint \(tint < 0 ? "\u{2212}" : "+")\(abs(tint)).")
    }

    /// Seconds left on the self-timer; nil when it is not running.
    private(set) var countdown: Int?
    @ObservationIgnored private var timerTask: Task<Void, Never>?
    @ObservationIgnored var second: Duration = .seconds(1)

    func cancelTimer() {
        guard countdown != nil else { return }
        timerTask?.cancel()
        countdown = nil
        feel.play(.refused)
        announce("Self-timer off")
    }

    func lensLifted(fired: Bool) {
        if stopping {
            stopping = false
            if fired { clips?.stop(); feel.play(.fullStop) }
            return
        }
        guard isLocked else { return }
        isLocked = false
        guard fired else { return unlockIfIdle() }
        let wait = Preferences.timer
        guard wait > 0 else { return take() }
        unlockIfIdle()                              // the picture will change before the timer ends: meter it then
        countdown = wait
        timerTask = Task { [weak self] in
            for left in stride(from: wait, to: 0, by: -1) {
                self?.countdown = left
                self?.feel.play(.tick)
                self?.announce("\(left)")
                guard let second = self?.second else { return }
                try? await Task.sleep(for: second)
                guard !Task.isCancelled else { return }
            }
            guard let self else { return }
            countdown = nil
            if lensIsRefusing == nil { take() } else { feel.play(.refused) }
        }
    }

    @ObservationIgnored private var bracketing = false     // the exposure is the bracket's until its last frame

    /// Takes the photograph, or the bracket's three.
    private func take() {
        if let clips, clips.isOn {
            feel.play(.shutterSnap)
            clips.start(grain: filmGrain())      // holds the camera as the rest did, before it is let go
            return unlockIfIdle()
        }
        shots += 1
        feel.play(.shutterSnap)
        guard let onFire else { return unlockIfIdle() }
        // The camera stays held until the photograph is taken, so it is taken at the exposure the rest held.
        capturing += 1
        if let held = readback?.shutter, held > 0.25 { exposingSeconds = held; exposingLabel = Self.shutterLabel(held, dial.ladders[.shutter]) }
        let bracket = Preferences.bracket
        bracketing = bracket > 0
        Task { [weak self] in
            var result = await onFire()
            if bracket > 0, let self {
                let base = readback
                for stops in [-Double(bracket), Double(bracket)] {
                    if case .notSaved = result { break }        // the first failure ends the bracket, and is what is said
                    await offset(from: base, by: stops)
                    feel.play(.tick)
                    result = await onFire()
                }
                bracketing = false
                sent = nil                                  // everything again: the exposure as it was before the bracket
            }
            guard let self else { return }
            capturing -= 1
            exposingSeconds = nil; exposingLabel = nil
            unlockIfIdle()
            if sent == nil { send() }
            show(result)
        }
    }

    /// One exposure of a bracket: `stops` from `base`, by the shutter, then ISO where the shutter runs out. A camera that takes no set
    /// exposure is moved by its compensation instead. Returns once the camera reports it, or after a second.
    private func offset(from base: CameraReadback?, by stops: Double) async {
        guard let base, base.shutter > 0, base.iso > 0 else { return }
        camera.setLocked(false)
        let shutter = min(max(base.shutter * exp2(stops), limits.shutterFastest), max(limits.shutterSlowest, base.shutter))
        let iso = min(max(base.iso * base.shutter * exp2(stops) / shutter, limits.isoLowest), limits.isoHighest)
        if limits.abilities.canLockISO {
            let aperture: ExposureSetting = dial.stop(for: .aperture).value.map { .value($0) } ?? .held
            camera.setExposure(.manual(shutter: .value(shutter), iso: .value(iso), aperture: aperture))
        } else {
            camera.setBias(bias + stops)
            sentBias = bias + stops
        }
        let wanted = shutter * iso, end = clock() + 1
        while clock() < end {
            try? await Task.sleep(for: .milliseconds(30))
            if let now = readback, abs(log2(now.shutter * now.iso / wanted)) < 0.1 { return }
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
        // A wall on a value the camera keeps to itself: say why, over the picture.
        if feels.contains(.wall), isAutomatic(dial.lit) || dial.ladders[dial.lit]?.isFixed == true { sayWhyFixed(dial.lit) }
        send()
    }

    /// Says why something cannot be done, over the picture for two seconds, and aloud.
    func refuse(_ why: String) {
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
        if greyCard && whiteStops != cardStops { greyCard = false; whiteTint = 0 }
        let kelvin = dial.stop(for: .whiteBalance).value
        let tint = kelvin == nil ? 0 : greyCard ? whiteTint : dial.stop(for: .tint).value ?? 0
        let orders = isPro ? Orders(exposure: plan.command, focus: dial.stop(for: .focus).value, kelvin: kelvin, tint: tint)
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
         .aperture(stops: l.apertureStops), .focus, .exposure, .tint, .whiteBalance(coolest: l.kelvinCoolest, warmest: l.kelvinWarmest)]
    }

    /// The pill's word for a result and the sentence VoiceOver says. The result's own sentences are kept whole in the latter.
    nonisolated static func notice(for result: CaptureResult, frameLabel: (Int) -> String) -> (word: String, sentence: String) {
        switch result {
        case .saved(let frame):
            return ("Saved " + frameLabel(frame), "Saved, frame \(frameLabel(frame)).")
        case .savedNotInPhotos(_, let why):
            let word = switch why { case CaptureModel.photosOff: "Photos access is off"; case CaptureModel.notDeveloped: "Not developed"; default: "Not in Photos" }
            return (word, "Saved, not in Photos. " + why)
        case .notSaved(let why):
            let word = switch why {
            case CaptureModel.storageFull: "Storage is full"
            case CaptureModel.notKept: "Not kept"
            case _ where CaptureModel.cameraFailures.contains(why): "The camera failed"
            default: "The camera is busy"
            }
            return (word, "Not saved. " + why)
        }
    }

    func show(_ result: CaptureResult) {
        let (word, sentence) = Self.notice(for: result, frameLabel: frameLabel)
        if case .notSaved = result { feel.play(.refused) }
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
