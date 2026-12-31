import AVFoundation
import ImageIO
import LatitudeKit
import os
import Synchronization
import UIKit

/// One upright camera frame. The pixel buffer is kept alive by this value.
/// Frames come from the capture pool: keep them no longer than it takes to draw, or the camera drops frames.
struct CameraFrame: @unchecked Sendable {   // CVPixelBuffer is not Sendable; the buffer is never written after capture
    let buffer: CVPixelBuffer               // 32BGRA; in Log 10-bit Y′CbCr, 4:2:2 or 4:2:0
    let colour: FrameColour
    let size: CGSize
    var rotation: CGFloat? = nil            // the angle the camera turned it by, for the debug figures; nil for a synthetic frame
    var time = CMTime.invalid               // on the clock the sound keeps too
}

@MainActor protocol FrameSource: AnyObject {
    var status: FeedStatus { get }
    var onFrame: (@Sendable (CameraFrame) -> Void)? { get set }     // called off the main thread
    var onStatus: (@MainActor (FeedStatus) -> Void)? { get set }
    func start()
    func stop()
    func attach(previewLayer: CALayer)                              // the layer the frames are shown in
}

/// The chosen camera (the back wide until another is chosen), delivering upright BGRA frames.
@MainActor final class CameraFeed: FrameSource, LensCamera, FilmCamera {
    private(set) var status: FeedStatus = .starting {
        didSet { if status != oldValue { onStatus?(status) } }
    }
    var onStatus: (@MainActor (FeedStatus) -> Void)?
    var onFrame: (@Sendable (CameraFrame) -> Void)? {
        get { pipeline.sink.withLock { $0.onFrame } }
        set { pipeline.sink.withLock { $0.onFrame = newValue } }
    }

    private let pipeline = Capture()
    private var wanted = false
    private weak var previewLayer: CALayer?
    private var rotation: (coordinator: AVCaptureDevice.RotationCoordinator, watch: NSKeyValueObservation)?

    private(set) var limits = CameraLimits.none {
        didSet { if limits != oldValue { onLimits?(limits) } }
    }
    var onLimits: (@MainActor (CameraLimits) -> Void)?
    var onReadback: (@MainActor (CameraReadback) -> Void)?
    var onRefused: (@MainActor (ControlKey) -> Void)?
    /// The flash or the steady light was asked for, and the phone is too warm to give it.
    var onNoLight: (@MainActor () -> Void)?
    private(set) var readback: CameraReadback?    // nil until the camera has reported
    private let stills = OneAtATime()
    var stillAbilities: StillAbilities { pipeline.stillAbilities.withLock { $0 } }
    let lenses = CameraFeed.discoverLenses()
    private(set) var lens: Lens?
    let macro: Lens?
    private var running: String?                  // the camera the session runs, which a slide may keep past its own lens

    init() {
        macro = lenses.first { $0.zoom < 1 && !$0.front && AVCaptureDevice(uniqueID: $0.id)?.isFocusModeSupported(.continuousAutoFocus) == true }
            .map { Lens(id: $0.id + "@\(1 / $0.zoom)", zoom: 1) }
        lens = Lens.chosen(id: Preferences.lens, in: lenses)
        running = lens?.device
        if let lens { pipeline.use(lens.id) }
        // Before the first configure, so the session starts on the depth camera rather than swapping to it while it runs.
        pipeline.wantDepth(DepthCamera.wanted(format: Preferences.format, size: Preferences.size, keep: Preferences.keepDepth))
        let events = pipeline.events
        Task { [weak self] in
            for await event in events { self?.handle(event) }
        }
        let reports = pipeline.reports
        Task { [weak self] in
            for await report in reports {
                guard let self else { return }
                switch report {
                case let .limits(limits): self.limits = limits
                case let .readback(readback): self.readback = readback; onReadback?(readback)
                case let .refused(key): onRefused?(key)
                case .noLight: onNoLight?()
                }
            }
        }
    }

    func setExposure(_ command: ExposureCommand) { pipeline.order(.exposure) { $0.exposure = command } }
    func setBias(_ stops: Double) { pipeline.order(.bias) { $0.bias = stops } }
    func setFocus(lensPosition: Double?) { pipeline.order(.focus) { $0.focus = lensPosition } }
    func setWhiteBalance(kelvin: Double?, tint: Double) { pipeline.order(.whiteBalance) { $0.kelvin = kelvin; $0.tint = tint } }
    func measureWhite(centre: SIMD3<Double>) async -> (kelvin: Double, tint: Double)? { await pipeline.measureWhite(centre: centre) }
    func setLocked(_ locked: Bool) { pipeline.order(.lock) { $0.locked = locked } }
    func setFlash(_ flash: Flash) { pipeline.order(.light) { $0.flash = flash } }
    /// Where to focus and meter, in the upright picture (0...1, origin top-left); nil is the centre.
    /// A set focus or a set exposure is left alone: the point steers only what is automatic.
    func setPoint(_ point: CGPoint?) { pipeline.order(.point) { $0.point = point } }

    /// An upright-picture point as the camera's point of interest, which is in the sensor's own landscape frame. `angle` is
    /// the clockwise turn applied to the frames (the connection's videoRotationAngle).
    nonisolated static func devicePoint(_ p: CGPoint, angle: CGFloat) -> CGPoint {
        switch (Int(angle.rounded()) % 360 + 360) % 360 {
        case 90: CGPoint(x: p.y, y: 1 - p.x)
        case 180: CGPoint(x: 1 - p.x, y: 1 - p.y)
        case 270: CGPoint(x: 1 - p.y, y: p.x)
        default: p
        }
    }

    /// The rotation is the coordinator's horizon-level capture angle at the moment of the shot, not when it was asked for.
    func capture(_ size: StillSize, _ format: StillFormat) async throws -> CapturedStill {
        // The next shot waits for this one's light only, not for its processing.
        let still = try await stills.run { [self] in
            let (light, taken) = AsyncStream<Void>.makeStream(), angle = rotation?.coordinator.videoRotationAngleForHorizonLevelCapture
            let still = Task {
                defer { taken.finish() }        // a shot that failed took none
                return try await pipeline.still(size, format, angle: angle) { taken.finish() }
            }
            for await _ in light {}
            return still
        }
        return try await still.value
    }

    func wantDepth(_ on: Bool) { pipeline.wantDepth(on) }
    /// Returns once the last change of camera is made and the new one runs.
    func settled() async { await pipeline.settled() }

    // MARK: Filming

    private var isRolling = false
    var runs: String? { running }
    var onSound: (@Sendable (CMSampleBuffer, [Float]) -> Void)? {
        get { pipeline.sink.withLock { $0.onSound } }
        set { pipeline.sink.withLock { $0.onSound = newValue } }
    }
    func film(at rate: Int?, log: Bool) { pipeline.film(at: rate, inLog: log) }
    private var formats: (lens: String, all: [VideoFormat])?      // the running camera's, read once: a zoom asks at every step
    func kinds(at rate: Int) -> [ClipKind] {
        guard let id = running else { return [.hevc] }
        if formats?.lens != id { formats = (id, AVCaptureDevice(uniqueID: id)?.formats.map(VideoFormat.init) ?? []) }
        return VideoFormat.kinds(of: formats?.all ?? [], rate: rate)
    }
    func askForSound() async -> Bool { await AVCaptureDevice.requestAccess(for: .audio) }
    func hold(_ on: Bool) { pipeline.hold(on) }
    func roll(_ on: Bool) { isRolling = on; pipeline.roll(on) }
    var levelling: (turn: CGFloat, mirrored: Bool) {
        let c = rotation?.coordinator
        return (c.map { $0.videoRotationAngleForHorizonLevelCapture - $0.videoRotationAngleForHorizonLevelPreview } ?? 0, lens?.front == true)
    }

    /// Changes camera in the running session, on its queue; the manual orders are given again within the new camera's limits,
    /// which are reported, so the ladders follow them. The rotation is followed again for the new camera once it runs.
    func choose(_ lens: Lens) {
        guard lenses.contains(lens) || lens == macro, !isRolling || lens.device == running && lens != macro else { return }
        run(lens, as: lens, eased: !UIAccessibility.isReduceMotionEnabled)
        if lens != macro { Preferences.lens = lens.id }
    }

    func zoom(to zoom: Double, settled: Bool) {
        guard let at = Lens.at(zoom, in: lenses.filter { !$0.front }, running: running, settled: settled && !isRolling),
              !isRolling || at.run.device == running else { return }
        run(at.run, as: at.counts)
        if settled { Preferences.lens = at.counts.id }
    }

    private func run(_ camera: Lens, as lens: Lens, eased: Bool = false) {
        self.lens = lens
        guard camera.device != running else { return pipeline.use(camera.id, near: camera == macro, eased: eased) }
        running = camera.device
        rotation = nil
        // The new camera's own angle goes with the change: told afterwards, its first frames come turned wrong and the session is built twice.
        let coordinator = coordinator()
        pipeline.use(camera.id, near: camera == macro, angle: coordinator?.videoRotationAngleForHorizonLevelPreview)
        coordinator.map(follow)
    }

    /// The back cameras by their zoom relative to the wide, from the switch-over factors of the virtual camera that joins them
    /// (the triple camera's [2, 6] makes the ultra wide 0.5, the wide 1 and the telephoto 3), then the front camera.
    nonisolated static func discoverLenses() -> [Lens] {
        var lenses: [Lens] = []
        let joined = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera],
                                                      mediaType: .video, position: .back).devices.first
        if let joined {
            let parts = joined.constituentDevices.sorted { $0.activeFormat.videoFieldOfView > $1.activeFormat.videoFieldOfView }   // widest first
            let factors = [1.0] + joined.virtualDeviceSwitchOverVideoZoomFactors.map(\.doubleValue)
            if factors.count == parts.count, let wide = parts.firstIndex(where: { $0.deviceType == .builtInWideAngleCamera }) {
                lenses = zip(parts, factors).map { Lens(id: $0.uniqueID, zoom: ($1 / factors[wide] * 10).rounded() / 10) }
                // A 48 MP sensor also gives a 2× crop at full quality (the main's 2×, the telephoto's 8×), where no lens has that zoom already.
                for (part, lens) in zip(parts, lenses)
                where part.formats.contains(where: { $0.secondaryNativeResolutionZoomFactors.contains(2) }) && !lenses.contains(where: { $0.zoom == lens.zoom * 2 }) {
                    lenses.append(Lens(id: part.uniqueID + "@2", zoom: lens.zoom * 2))
                }
            }
        }
        if lenses.isEmpty, let wide = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) {
            lenses = [Lens(id: wide.uniqueID, zoom: 1)]
        }
        if let front = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) {
            lenses.append(Lens(id: front.uniqueID, zoom: 1, front: true))
        }
        return Lens.sorted(lenses)
    }

    /// Puts the ladders on the Camera Control button, if this phone has one; a slide on it reports the ladder and the stop it reached,
    /// on the main actor.
    func showOnButton(_ ladders: [ButtonLadder], onSelect: @escaping @MainActor @Sendable (Int, Int) -> Void) {
        pipeline.showOnButton(ladders, onSelect: onSelect)
    }

    func start() {
        wanted = true
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            handle(.authorised)
            pipeline.start()
        case .notDetermined:
            Task { [weak self] in
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                guard let self, self.wanted else { return }
                if granted {
                    self.handle(.authorised)
                    self.pipeline.start()
                } else {
                    self.handle(.refusedByUser)
                }
            }
        default:   // .denied or .restricted; the refused message may be wrong for a restricted device
            handle(.refusedByUser)
        }
    }

    func stop() {
        wanted = false
        pipeline.stop()
    }

    func attach(previewLayer: CALayer) {
        self.previewLayer = previewLayer
        rotation = nil
        Task { [weak self] in self?.coordinate() }   // next turn of the main actor, once the layer is in its window
    }

    private func handle(_ event: FeedEvent) {
        status = FeedState.next(status, event)
        if event == .started || event == .restarted { coordinate() }   // the session was (re)configured
    }

    /// Follows the system's horizon-level angle for the preview layer, from when both the camera and the layer exist;
    /// made again if the camera it watched has gone. The coordinator reports on the main queue; the angle is applied on the session queue.
    private func coordinate() {
        guard rotation?.coordinator.device == nil else { return }
        coordinator().map(follow)
    }

    private func coordinator() -> AVCaptureDevice.RotationCoordinator? {
        guard let previewLayer, let id = running, let device = AVCaptureDevice(uniqueID: id) else { return nil }
        return AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
    }

    private func follow(_ coordinator: AVCaptureDevice.RotationCoordinator) {
        let pipeline = pipeline
        let watch = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { coordinator, _ in
            pipeline.setRotation(coordinator.videoRotationAngleForHorizonLevelPreview)
        }
        rotation = (coordinator, watch)
    }
}

/// Opening the 1× lens on a depth camera (plan 7B, call 1): the decisions, apart from AVFoundation's glue so they can be tested.
enum DepthCamera {
    /// HEIF or JPEG at 12 MP with Settings → Depth on: Apple delivers no depth in a request holding a RAW, and depth is kept to 12 MP.
    static func wanted(format: StillFormat, size: StillSize, keep: Bool) -> Bool { keep && size == .twelve && (format == .heif || format == .jpeg) }
    /// What the camera reports while a depth camera opens the 1× lens: the wide lens's own RAW and size (`wide`), and the depth
    /// camera's depth. On the plain camera (`wide` nil) what it reports itself.
    static func reported(live: StillAbilities, wide: StillAbilities?) -> StillAbilities {
        guard var wide else { return live }
        wide.depth = live.depth
        wide.depthCamera = live.depthCamera
        wide.flash = live.flash; wide.torch = live.torch
        return wide
    }
    /// Only the back wide at its own field: not its 2× crop, not the front camera, not another lens.
    static func opens(type: AVCaptureDevice.DeviceType?, position: AVCaptureDevice.Position?, crop: Double) -> Bool {
        type == .builtInWideAngleCamera && position == .back && crop == 1
    }
    /// The lens a frame names: the wide constituent's ("Back Camera"), never the depth camera's own.
    static func lensName(_ own: String, constituents: [(AVCaptureDevice.DeviceType, String)]) -> String {
        constituents.first { $0.0 == .builtInWideAngleCamera }?.1 ?? own
    }
    /// The zoom on a depth camera that shows the wide's own field, from its constituents (widest first) and switch-over factors:
    /// the dual wide opens at its ultra wide, so the wide is at its first switch-over.
    static func wideZoom(_ constituents: [AVCaptureDevice.DeviceType], switchOvers: [Double]) -> Double {
        guard let i = constituents.firstIndex(of: .builtInWideAngleCamera), i > 0, i <= switchOvers.count else { return 1 }
        return switchOvers[i - 1]
    }
    /// The cameras tried, in call 1's order.
    static func candidates() -> [AVCaptureDevice] {
        [AVCaptureDevice.DeviceType.builtInLiDARDepthCamera, .builtInDualWideCamera, .builtInDualCamera]
            .compactMap { AVCaptureDevice.default($0, for: .video, position: .back) }
    }
}

/// The capture session and its sample-buffer delegate, kept off the main actor.
// @unchecked: session state is touched only on `sessionQueue`; what other threads touch is in the `sink`, `orders` and `pacing` Mutexes.
private final class Capture: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate, AVCaptureSessionControlsDelegate, @unchecked Sendable {
    struct Sink { var onFrame: (@Sendable (CameraFrame) -> Void)?; var onSound: (@Sendable (CMSampleBuffer, [Float]) -> Void)?; var colour = FrameColour.sRGB }
    enum Part: Hashable, CaseIterable { case exposure, bias, focus, whiteBalance, lock, point, hold, light }
    /// The last command of each kind, and the kinds given since they were last carried out.
    struct Orders: Sendable {
        var exposure = ExposureCommand.automatic, bias = 0.0, focus: Double?, kelvin: Double?, tint = 0.0, locked = false, held = false, point: CGPoint?, flash = Flash.off
        var waiting: Set<Part> = []
    }
    enum Report: Sendable { case limits(CameraLimits), readback(CameraReadback), refused(ControlKey), noLight }

    let sink = Mutex(Sink())
    let stillAbilities = Mutex(StillAbilities(sensorRAW: false, proRAW: false))
    let events: AsyncStream<FeedEvent>
    private let emit: AsyncStream<FeedEvent>.Continuation
    let reports: AsyncStream<Report>
    private let report: AsyncStream<Report>.Continuation
    private let orders = Mutex(Orders())
    private let pacing = Mutex((scheduled: false, last: DispatchTime(uptimeNanoseconds: 0)))   // readbacks at most ten a second

    private let sessionQueue = DispatchQueue(label: "Latitude2.camera.session", qos: .userInitiated)
    private let frameQueue = DispatchQueue(label: "Latitude2.camera.frames", qos: .userInitiated)
    private let soundQueue = DispatchQueue(label: "Latitude2.camera.sound")
    // sessionQueue only, from here down
    private var session: AVCaptureSession?
    private var device: AVCaptureDevice?
    private var output: AVCaptureVideoDataOutput?
    private var photo: AVCapturePhotoOutput?          // nil when the session would not take one
    private var stills: [Int64: StillDelegate] = [:]  // AVFoundation holds its delegate weakly: each is kept until its shot finishes
    private var observers: [NSObjectProtocol] = []
    private var interruption: String?     // the sentence for the interruption in force, if any
    private var wantsRunning = false
    private var restarting = false
    private var watches: [NSKeyValueObservation] = []
    private var subjectWatch: NSObjectProtocol?   // the current camera's scene-change notification
    private var wantedLens: String?               // the unique ID of the camera to run
    private var depthWanted = false               // the next shots want depth: HEIF or JPEG, with Settings → Depth on
    private var opened: (lens: String, depth: Bool, rate: Int?, inLog: Bool)?   // the camera that `device` opens, and what was wanted when it was opened
    private var rate: Int?                        // filming at this many frames a second; nil is photographs
    private var inLog = false                     // and in Apple Log, where the camera has it
    private var isRolling = false                 // a clip is being filmed: the frames are not turned
    private var litClip = false                   // Auto found it dark as the clip began, and lit it
    private var ears: (input: AVCaptureDeviceInput, output: AVCaptureAudioDataOutput)?   // the microphone, in the session only for video
    private var depthInUse = false                // `device` is a depth camera opening the 1× lens
    private var zoomBase: CGFloat = 1             // the zoom on `device` that shows its lens's own field
    private var wideAbilities: StillAbilities?    // the 1× lens's own RAW and size, from its last configure on the plain wide
    private let hasDepthCamera = !DepthCamera.candidates().isEmpty
    private var heldAtTap = false       // a tap focused once and holds there until the scene changes
    private var angle: CGFloat = 90     // the coordinator's angle once it reports; 90 is upright for a portrait phone
    private var button: (ladders: [ButtonLadder], onSelect: @MainActor @Sendable (Int, Int) -> Void)?   // what the Camera Control should offer
    /// A picker it offers now, for ladder `slot`.
    private struct Picker { let slot: Int, control: AVCaptureIndexPicker; var echo: ButtonEcho }
    private var pickers: [Picker] = []
    private var offered: [[String]] = []   // the names the pickers were made for, whether or not the session took them all
    private var isNear = false             // Macro: focus stays close
    private let log = Logger(subsystem: "com.latitude.cam.two", category: "camera")

    override init() {
        (events, emit) = AsyncStream.makeStream()
        (reports, report) = AsyncStream.makeStream()
        super.init()
        stillAbilities.withLock { $0.depthCamera = hasDepthCamera }
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
        if let subjectWatch { NotificationCenter.default.removeObserver(subjectWatch) }
        emit.finish()
        report.finish()
    }

    func start() {
        sessionQueue.async { [self] in
            wantsRunning = true
            guard let session = session ?? configure() else { return }
            if !session.isRunning { session.startRunning() }
            if session.isRunning {
                restarting = false   // running again: the next runtime error may restart it
                readColour()
                emit.yield(.started)
                resume()
            }
        }
    }

    /// Latest wins: a command replaces one of its kind that has not been carried out, and one pass carries out all that wait.
    func order(_ part: Part, _ change: (inout Orders) -> Void) {
        let first = orders.withLock { o in
            change(&o)
            defer { o.waiting.insert(part) }
            return o.waiting.isEmpty
        }
        if first { sessionQueue.async { [self] in carryOut() } }
    }

    func stop() {
        sessionQueue.async { [self] in
            wantsRunning = false
            restarting = false
            session?.stopRunning()
            emit.yield(.stopped)
        }
    }

    func showOnButton(_ ladders: [ButtonLadder], onSelect: @escaping @MainActor @Sendable (Int, Int) -> Void) {
        sessionQueue.async { [self] in
            button = (ladders, onSelect)
            showButton()
        }
    }

    /// The camera to run: taken at the next configure, or swapped into the session now if it exists.
    func use(_ id: String, near: Bool = false, angle: CGFloat? = nil, eased: Bool = false) {
        sessionQueue.async { [self] in
            isNear = near
            if let angle { self.angle = angle }
            wantedLens = id
            reopen(eased: eased)
        }
    }

    /// Depth wanted or not: the 1× lens opens again, on a depth camera or on its own, by the same path a lens change takes.
    func wantDepth(_ on: Bool) {
        sessionQueue.async { [self] in
            guard on != depthWanted else { return }
            depthWanted = on
            reopen()
        }
    }

    func settled() async { await withCheckedContinuation { done in sessionQueue.async { done.resume() } } }

    /// Frames for video, or for photographs again: the lens opens again in the other shape, by the path a lens change takes.
    func film(at rate: Int?, inLog: Bool) {
        sessionQueue.async { [self] in
            guard rate != self.rate || inLog != self.inLog else { return }
            self.rate = rate; self.inLog = inLog
            if let session { hear(in: session) }
            reopen()
        }
    }
    func roll(_ on: Bool) {
        sessionQueue.async { [self] in
            isRolling = on
            if !on { orient() }
            lightClip(on)
        }
    }
    /// What the camera sets by itself stays as it is from now; a clip just lit waits for the camera to settle on that light first.
    func hold(_ on: Bool) {
        sessionQueue.async { [self] in
            guard on, litClip else { return order(.hold) { $0.held = on } }
            sessionQueue.asyncAfter(deadline: .now() + 0.6) { [self] in if isRolling { order(.hold) { $0.held = true } } }
        }
    }
    /// iOS's own automatic light comes on only for its own movie file, which these clips are not: it says whether it is dark, and the light is turned on here.
    private func lightClip(_ on: Bool) {
        guard let device, on ? orders.withLock({ $0.flash }) == .auto && device.hasTorch : litClip else { return }
        let system = device.isTorchActive, offset = Double(device.exposureTargetOffset)
        litClip = on && (system || device.exposureMode == .continuousAutoExposure && offset < -1)      // or the camera's own exposure has run out; one set dark is meant dark
        log.notice("Auto light: \(self.litClip ? "on" : "off", privacy: .public), iOS says \(system, privacy: .public), metered \(offset, privacy: .public)")
        guard (try? device.lockForConfiguration()) != nil else { return log.error("The light could not be set") }
        setLight(orders.withLock { $0.flash }, on: device)
        device.unlockForConfiguration()
    }

    /// Session queue, inside the configuration lock. The steady light; a flash for photographs is asked for with the shot.
    private func setLight(_ flash: Flash, on device: AVCaptureDevice) {
        guard device.hasTorch else { return }
        if let level = flash.level ?? (litClip && flash == .auto ? 1 : nil) {
            guard device.isTorchAvailable else { report.yield(.noLight); return }
            // A warm phone may not give all of it: then what it has.
            do { try device.setTorchModeOn(level: level == 1 ? AVCaptureDevice.maxAvailableTorchLevel : level) }
            catch { do { try device.setTorchModeOn(level: AVCaptureDevice.maxAvailableTorchLevel) } catch { report.yield(.noLight) } }
        } else {
            let mode: AVCaptureDevice.TorchMode = flash == .auto && rate != nil && device.isTorchModeSupported(.auto) ? .auto : .off
            if device.torchMode != mode { device.torchMode = mode }
        }
    }

    /// Session queue. The microphone in the session while filming, where it is allowed, in stereo where the phone has it; out of it otherwise,
    /// so photographs never show the microphone in use and never stop music.
    private func hear(in session: AVCaptureSession) {
        let wants = rate != nil && AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        guard wants != (ears != nil) else { return }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if let old = ears { session.removeOutput(old.output); session.removeInput(old.input); ears = nil; return }
        guard let mic = AVCaptureDevice.default(for: .audio), let input = try? AVCaptureDeviceInput(device: mic), session.canAddInput(input) else {
            return log.error("The microphone could not be added to the session")
        }
        // The clicks stay for everything but the clip itself (ControlHaptics is quiet while one is filmed).
        try? AVAudioSession.sharedInstance().setAllowHapticsAndSystemSoundsDuringRecording(true)
        session.addInput(input)
        if input.isMultichannelAudioModeSupported(.stereo) { input.multichannelAudioMode = .stereo }
        let output = AVCaptureAudioDataOutput()
        guard session.canAddOutput(output) else { session.removeInput(input); return log.error("The sound could not be added to the session") }
        output.setSampleBufferDelegate(self, queue: soundQueue)
        session.addOutput(output)
        ears = (input, output)
    }

    /// The session's cameras, without the microphone.
    private func cameras(in session: AVCaptureSession) -> [AVCaptureInput] { session.inputs.filter { $0 !== ears?.input } }

    /// Session queue. The camera in the shape wanted: the photo preset, or for video its best 16:9 format, in wide colour, with automatic
    /// exposure held to a half-turn shutter (1/48 at 24) or faster. Then the frame rate.
    private func shape(_ camera: AVCaptureDevice, in session: AVCaptureSession) {
        defer { holdRate(camera) }
        guard let rate else { return deliver(nil, in: session) }
        let all = camera.formats.map(VideoFormat.init), log2 = inLog ? VideoFormat.best(of: all, rate: rate, log: true) : nil
        guard let i = log2 ?? VideoFormat.best(of: all, rate: rate), (try? camera.lockForConfiguration()) != nil else {
            return log.error("\(camera.localizedName, privacy: .public) has no video format for \(rate, privacy: .public) frames a second")
        }
        session.beginConfiguration()
        session.automaticallyConfiguresCaptureDeviceForWideColor = false
        session.sessionPreset = .inputPriority
        let format = camera.formats[i]
        camera.activeFormat = format
        if let space = (log2 == nil ? [.P3_D65] : [AVCaptureColorSpace.appleLog2, .appleLog]).first(where: format.supportedColorSpaces.contains) { camera.activeColorSpace = space }
        camera.activeMaxExposureDuration = CMTimeClampToRange(CMTime(value: 1, timescale: CMTimeScale(2 * rate)),
                                                              range: CMTimeRange(start: format.minExposureDuration, end: format.maxExposureDuration))
        session.commitConfiguration()
        camera.unlockForConfiguration()
        // After the commit: what the output can deliver follows the format in force.
        deliver(log2 == nil ? nil : CMFormatDescriptionGetMediaSubType(format.formatDescription), in: session)
        log.notice("Video\(log2 == nil ? "" : " in Log", privacy: .public): \(all[i].width, privacy: .public)×\(all[i].height, privacy: .public) at \(rate, privacy: .public) on \(camera.localizedName, privacy: .public)")
    }

    /// Session queue. The frames as the camera's own `native` pixels, which a Log clip keeps as they are; nil is BGRA, for everything else.
    private func deliver(_ native: OSType?, in session: AVCaptureSession) {
        guard let output = session.outputs.lazy.compactMap({ $0 as? AVCaptureVideoDataOutput }).first else { return }
        let kind = native.flatMap { output.availableVideoPixelFormatTypes.contains($0) ? $0 : nil } ?? kCVPixelFormatType_32BGRA
        if native != nil, kind != native { log.error("The camera's Log frames cannot be had as they are") }
        let key = kCVPixelBufferPixelFormatTypeKey as String
        if output.videoSettings[key] as? OSType != kind { output.videoSettings = [key: kind] }
    }

    /// Session queue. Swaps the camera for the wanted lens into the session; when the open camera already serves it, only the crop changes.
    /// The 1× lens opens on a depth camera when depth is wanted and one works; its lens id, zoom label and remembered choice stay the wide's.
    private func reopen(eased: Bool = false) {
        guard let id = wantedLens else { return }
        let lens = Lens(id: id, zoom: 1)
        let own = AVCaptureDevice(uniqueID: lens.device)
        let depth = rate == nil && depthWanted && DepthCamera.opens(type: own?.deviceType, position: own?.position, crop: lens.crop)
        if let device, let opened, opened == (lens.device, depth, rate, inLog) { return crop(lens.crop, on: device, eased: eased) }   // only its crop changes
        guard let session, let own else { return }   // no session yet: `configure` opens it
        // One change, taken up at once: each committed on its own stops the running picture again. Log's own pixels are known only after a commit.
        let atOnce = !inLog
        if atOnce { session.beginConfiguration() }
        if rate == nil, session.sessionPreset != .photo {
            session.beginConfiguration()
            session.automaticallyConfiguresCaptureDeviceForWideColor = true
            session.sessionPreset = .photo
            session.commitConfiguration()
        }
        guard let new = open(own, depth: depth, in: session) else {
            if atOnce { session.commitConfiguration() }
            return
        }
        opened = (lens.device, depth, rate, inLog)
        device = new
        heldAtTap = false
        shape(new, in: session)
        orient()
        configurePhoto()
        if atOnce {
            session.commitConfiguration()
            holdRate(new)                   // the format is in force only now, with its own rate and zoom
        }
        crop(lens.crop, on: new)
        watch(new)
        guard session.isRunning else { return configurePhoto() }   // `start` reads the limits and gives the orders again
        readColour()
        resume()
        emit.yield(.started)   // the main actor follows the new camera's rotation
    }

    /// Session queue. Puts the camera that opens the lens into the session and returns it: the first depth camera that passes call 1's
    /// checks where depth is wanted, otherwise the lens's own camera. Nil leaves the session's camera as it was.
    private func open(_ own: AVCaptureDevice, depth: Bool, in session: AVCaptureSession) -> AVCaptureDevice? {
        let before = cameras(in: session), was = (depthInUse, zoomBase)
        depthInUse = false
        zoomBase = 1
        if depth {
            for candidate in DepthCamera.candidates() {
                guard attach(candidate, to: session) else { continue }
                if let refusal = depthRefusal(candidate) {
                    log.notice("Depth camera \(candidate.localizedName, privacy: .public) not taken: \(refusal, privacy: .public)")
                    continue
                }
                holdOnWide(candidate)
                depthInUse = true
                let primary = candidate.activePrimaryConstituent?.localizedName ?? "own camera", zoom = Double(zoomBase)
                let map = candidate.activeDepthDataFormat.map { CMVideoFormatDescriptionGetDimensions($0.formatDescription) }
                let size = map.map { "\($0.width)×\($0.height)" } ?? "none"
                log.notice("The 1× lens opens on \(candidate.localizedName, privacy: .public), on its \(primary, privacy: .public) at zoom \(zoom, privacy: .public), with depth \(size, privacy: .public)")
                return candidate
            }
            log.notice("No depth camera opens the 1× lens: the wide camera is used, without depth")
        }
        if attach(own, to: session) { return own }
        if cameras(in: session) != before {   // a depth camera tried last is still in: the camera that was running stays
            session.beginConfiguration()
            cameras(in: session).forEach(session.removeInput)
            before.filter(session.canAddInput).forEach(session.addInput)
            session.commitConfiguration()
        }
        (depthInUse, zoomBase) = was
        return nil
    }

    /// Session queue. The camera as the session's one input, in its own configuration; false leaves the inputs as they were.
    private func attach(_ camera: AVCaptureDevice, to session: AVCaptureSession) -> Bool {
        if session.inputs.contains(where: { ($0 as? AVCaptureDeviceInput)?.device == camera }) { return true }
        let input: AVCaptureDeviceInput
        do { input = try AVCaptureDeviceInput(device: camera) } catch {
            log.error("Camera input could not be created: \(error.localizedDescription, privacy: .public)")
            return false
        }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        let old = cameras(in: session)
        old.forEach(session.removeInput)
        guard session.canAddInput(input) else {
            old.filter(session.canAddInput).forEach(session.addInput)   // the camera that was running stays
            log.error("The session would not take \(camera.localizedName, privacy: .public)")
            return false
        }
        session.addInput(input)
        return true
    }

    /// Why a depth camera in the session cannot open the 1× lens (call 1); nil when it can. Manual exposure and focus must keep working.
    private func depthRefusal(_ camera: AVCaptureDevice) -> String? {
        if camera.activeFormat.supportedDepthDataFormats.isEmpty { return "its format has no depth" }
        if !camera.isExposureModeSupported(.custom) { return "it takes no set exposure" }
        if !camera.isLockingFocusWithCustomLensPositionSupported { return "it takes no set focus" }
        if photo?.isDepthDataDeliverySupported != true { return "the photo output delivers no depth with it" }
        return nil
    }

    /// The depth camera held on its wide at the wide's own field, with the largest float depth its format offers.
    private func holdOnWide(_ camera: AVCaptureDevice) {
        let parts = camera.constituentDevices.sorted { $0.activeFormat.videoFieldOfView > $1.activeFormat.videoFieldOfView }   // widest first
        zoomBase = CGFloat(DepthCamera.wideZoom(parts.map(\.deviceType), switchOvers: camera.virtualDeviceSwitchOverVideoZoomFactors.map(\.doubleValue)))
        guard (try? camera.lockForConfiguration()) != nil else { return log.error("The depth camera could not be set up") }
        defer { camera.unlockForConfiguration() }
        camera.videoZoomFactor = min(max(zoomBase, 1), camera.activeFormat.videoMaxZoomFactor)
        if camera.deviceType == .builtInDualWideCamera || camera.deviceType == .builtInDualCamera {
            camera.setPrimaryConstituentDeviceSwitchingBehavior(.locked, restrictedSwitchingBehaviorConditions: [])
        }
        let floats: Set<FourCharCode> = [kCVPixelFormatType_DisparityFloat32, kCVPixelFormatType_DepthFloat32,
                                         kCVPixelFormatType_DisparityFloat16, kCVPixelFormatType_DepthFloat16]
        func size(_ f: AVCaptureDevice.Format) -> (Int32, Int32) {
            let d = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            let bits: Int32 = [kCVPixelFormatType_DisparityFloat32, kCVPixelFormatType_DepthFloat32].contains(CMFormatDescriptionGetMediaSubType(f.formatDescription)) ? 32 : 16
            return (d.width * d.height, bits)
        }
        if let largest = camera.activeFormat.supportedDepthDataFormats
            .filter({ floats.contains(CMFormatDescriptionGetMediaSubType($0.formatDescription)) }).max(by: { size($0) < size($1) }) {
            camera.activeDepthDataFormat = largest
        }
    }

    func setRotation(_ degrees: CGFloat) {
        sessionQueue.async { [self] in
            angle = degrees
            orient()
        }
    }

    // MARK: sessionQueue

    /// The outputs go in first, so `open` can ask the photo output whether a depth camera delivers depth: the camera is attached once,
    /// on the depth camera where one is wanted and works, before the session ever runs.
    private func configure() -> AVCaptureSession? {
        let lens = wantedLens.map { Lens(id: $0, zoom: 1) }
        guard let camera = lens.flatMap({ AVCaptureDevice(uniqueID: $0.device) })
                ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            emit.yield(.noDevice)
            return nil
        }
        let session = AVCaptureSession()
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.setSampleBufferDelegate(self, queue: frameQueue)

        let photo = AVCapturePhotoOutput()

        session.beginConfiguration()
        session.sessionPreset = .photo
        guard session.canAddOutput(output) else {
            session.commitConfiguration()
            log.error("The camera's output could not be added to the session")
            emit.yield(.setupFailed)
            return nil
        }
        session.addOutput(output)
        if session.canAddOutput(photo) { session.addOutput(photo) }
        let takesPhotos = session.outputs.contains(photo)
        session.commitConfiguration()
        if !takesPhotos { log.error("The photo output could not be added: the camera will not take photographs") }
        self.photo = takesPhotos ? photo : nil   // `open` asks it about depth
        let depth = rate == nil && depthWanted && DepthCamera.opens(type: camera.deviceType, position: camera.position, crop: lens?.crop ?? 1)
        guard let opened = open(camera, depth: depth, in: session) else {
            self.photo = nil
            log.error("The camera could not be added to the session")
            emit.yield(.setupFailed)
            return nil
        }
        self.opened = (lens?.device ?? camera.uniqueID, depth, rate, inLog)
        hear(in: session)
        shape(opened, in: session)
        crop(lens?.crop ?? 1, on: opened)

        self.session = session
        self.device = opened
        self.output = output
        configurePhoto()
        orient()
        // The controls delegate is set once, before any control is offered.
        if session.supportsControls { session.setControlsDelegate(self, queue: sessionQueue) }
        showButton()
        observe(session)
        watch(opened)
        return session
    }

    /// The pickers on the Camera Control, made again only when a name or its stops change; otherwise only their stops move.
    /// The action queue is set before the stop: a picker asserts against its queue, and the other order crashes.
    private func showButton() {
        guard let session, session.supportsControls, let (all, onSelect) = button else { return }
        let wanted = all.enumerated().filter { $0.element.labels.count > 1 }.prefix(max(0, session.maxControlsCount))   // one stop is nothing to choose
        let names = wanted.map { [String($0.offset), $0.element.title] + $0.element.labels }   // the place too: a slide is told by it
        func stop(_ l: ButtonLadder) -> Int { min(max(l.selected, 0), l.labels.count - 1) }
        guard names != offered else {
            // Only a value the slide did not reach (a wall, a refused stop) or one set elsewhere is pushed back; never the slide's own echo.
            // Once the model has moved away from what a picker said, that echo is spent: a return to it must be pushed.
            for i in pickers.indices {
                let index = stop(all[pickers[i].slot])
                if pickers[i].echo.pushes(index) { pickers[i].control.selectedIndex = index }
            }
            return
        }
        offered = names
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        pickers.forEach { session.removeControl($0.control) }
        pickers = []
        for (slot, ladder) in wanted {
            let control = AVCaptureIndexPicker(ladder.title, symbolName: ladder.symbol, numberOfIndexes: ladder.labels.count,
                                               localizedTitleTransform: { ladder.pickerTitle($0) })
            control.setActionQueue(sessionQueue) { [weak self] index in
                if let self, let i = pickers.firstIndex(where: { $0.slot == slot }) { pickers[i].echo.heard(index) }   // on the session queue
                Task { @MainActor in onSelect(slot, index) }
            }
            control.selectedIndex = stop(ladder)
            guard session.canAddControl(control) else { log.notice("The Camera Control refused \(ladder.title, privacy: .public)"); continue }
            session.addControl(control)
            pickers.append(Picker(slot: slot, control: control, echo: ButtonEcho(shows: stop(ladder))))
        }
    }

    // The system's own overlay needs nothing from the screen.
    func sessionControlsDidBecomeActive(_ session: AVCaptureSession) {}
    func sessionControlsWillEnterFullscreenAppearance(_ session: AVCaptureSession) {}
    func sessionControlsWillExitFullscreenAppearance(_ session: AVCaptureSession) {}
    func sessionControlsDidBecomeInactive(_ session: AVCaptureSession) {}

    /// Horizon-level for the preview layer, at the rotation coordinator's angle.
    /// A refused angle falls back to 90, 270, then 0, so the frame is never left unrotated without a try.
    /// The front camera's frames are mirrored, as the system camera's preview is; its stills are not, as the system camera keeps them
    /// by default.
    private func orient() {
        guard !isRolling else { return }   // a clip has one shape: the angle that came is taken when it ends
        if let connection = output?.connection(with: .video) {
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                if connection.isVideoMirrored != (device?.position == .front) { connection.isVideoMirrored.toggle() }
            }
            turn(connection, to: angle)
            let steadies: AVCaptureVideoStabilizationMode = rate == nil ? .off : .standard
            if connection.isVideoStabilizationSupported, connection.preferredVideoStabilizationMode != steadies { connection.preferredVideoStabilizationMode = steadies }
        }
        if let connection = photo?.connection(with: .video) { turn(connection, to: angle) }
    }

    private func turn(_ connection: AVCaptureConnection, to wanted: CGFloat) {
        if let angle = [wanted, 90, 270, 0].first(where: { connection.isVideoRotationAngleSupported($0) }), connection.videoRotationAngle != angle {
            connection.videoRotationAngle = angle
        }
    }

    /// The quality ceiling is raised first: a shot that asks above it raises an exception Swift cannot catch.
    /// Zero shutter lag and responsive capture are on where the camera has them: the light is the press's own and the viewfinder runs on.
    /// Fast capture prioritization stays off, as it lowers the quality of quick shots. Only what differs is set, since each
    /// setting can stop the running picture: this runs inside a camera change and again once it is live. Depth is delivered only on a depth camera, and is
    /// enabled here, after the output is added and before the session runs; ProRAW is off with it, since Apple gives no depth with a RAW.
    private func configurePhoto() {
        guard let photo, let device else { return stillAbilities.withLock { $0 = StillAbilities(sensorRAW: false, proRAW: false, depthCamera: hasDepthCamera) } }
        guard rate == nil else {      // no photographs while filming: nothing slow or large is kept ready, and what photographs can be stays as it was
            photo.isDepthDataDeliveryEnabled = false; photo.isAppleProRAWEnabled = false; photo.maxPhotoQualityPrioritization = .speed
            return stillAbilities.withLock { $0.torch = device.hasTorch }
        }
        // A RAW or depth the previous camera had may be gone: off first, so the output never holds a setting this camera cannot take.
        let depth = depthInUse && photo.isDepthDataDeliverySupported, proRAW = photo.isAppleProRAWSupported && !depthInUse
        if !depth, photo.isDepthDataDeliveryEnabled { photo.isDepthDataDeliveryEnabled = false }
        if photo.maxPhotoQualityPrioritization != .balanced { photo.maxPhotoQualityPrioritization = .balanced }
        if photo.isAppleProRAWEnabled != proRAW { photo.isAppleProRAWEnabled = proRAW }
        if depth, !photo.isDepthDataDeliveryEnabled { photo.isDepthDataDeliveryEnabled = true }
        if photo.isZeroShutterLagEnabled != photo.isZeroShutterLagSupported { photo.isZeroShutterLagEnabled = photo.isZeroShutterLagSupported }
        if photo.isResponsiveCaptureEnabled != photo.isResponsiveCaptureSupported { photo.isResponsiveCaptureEnabled = photo.isResponsiveCaptureSupported }
        if photo.isFastCapturePrioritizationEnabled { photo.isFastCapturePrioritizationEnabled = false }
        if let largest = device.activeFormat.supportedMaxPhotoDimensions.max(by: { Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height) }),
           largest.width != photo.maxPhotoDimensions.width || largest.height != photo.maxPhotoDimensions.height {
            photo.maxPhotoDimensions = largest
        }
        let live = StillAbilities(sensorRAW: photo.availableRawPhotoPixelFormatTypes.contains { !AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) },
                                  proRAW: photo.isAppleProRAWSupported,
                                  fullMegapixels: Int((Double(photo.maxPhotoDimensions.width) * Double(photo.maxPhotoDimensions.height) / 1e6).rounded()),
                                  depth: photo.isDepthDataDeliveryEnabled, depthCamera: hasDepthCamera,
                                  flash: photo.supportedFlashModes.contains(.on), torch: device.hasTorch)
        if !depthInUse, device.deviceType == .builtInWideAngleCamera, device.position == .back { wideAbilities = live }
        // The depth camera is a virtual camera with no Bayer RAW of its own: the 1× lens's RAW and size are the wide's.
        stillAbilities.withLock { $0 = DepthCamera.reported(live: live, wide: depthInUse ? wideAbilities ?? wideEstimate(device, live: live) : nil) }
    }

    /// The wide's abilities before it has been configured on its own (a launch straight onto the depth camera).
    /// shortcut: Bayer RAW is assumed, as every iOS 26 iPhone's back wide takes it, and ProRAW is the depth camera's output's word;
    /// replaced by the wide's own report at its first plain configure (a RAW format, a 2× crop or full size).
    private func wideEstimate(_ camera: AVCaptureDevice, live: StillAbilities) -> StillAbilities {
        let wide = camera.constituentDevices.first { $0.deviceType == .builtInWideAngleCamera }
        let largest = (wide?.activeFormat.supportedMaxPhotoDimensions ?? []).map { Double($0.width) * Double($0.height) }.max()
        return StillAbilities(sensorRAW: true, proRAW: live.proRAW, fullMegapixels: largest.map { Int(($0 / 1e6).rounded()) } ?? live.fullMegapixels)
    }

    /// Frames a second while the shutter allows it.
    private var steady: Int { rate ?? 30 }
    /// The frame duration for a shutter: 1/30, or the shutter itself when longer, so the viewfinder shows the long exposure; nil is automatic.
    /// For video always the rate chosen.
    private func frameDuration(for shutter: Double?) -> CMTime {
        guard rate == nil, let shutter, shutter > 1.0 / 30 else { return CMTime(value: 1, timescale: CMTimeScale(steady)) }
        return CMTime(seconds: shutter, preferredTimescale: 1_000_000)
    }

    /// The longest frame the format can run, in seconds: no shutter can be longer than a frame.
    private func longestFrame(of format: AVCaptureDevice.Format) -> Double {
        rate.map { 1 / Double($0) } ?? format.videoSupportedFrameRateRanges.map { 1 / $0.minFrameRate }.max() ?? 1.0 / 30
    }

    /// A dim room must not halve the frame rate: hold 30 frames a second when the format allows it.
    /// A lens that is a crop of its camera (the main's 2×, the telephoto's 8×) zooms the camera; any other sets it back to 1.
    /// `eased`, it zooms there in 0.4 s; a finger that slides meanwhile takes over.
    private func crop(_ factor: Double, on camera: AVCaptureDevice, eased: Bool = false) {
        guard (try? camera.lockForConfiguration()) != nil else { return log.error("The camera's zoom could not be set") }
        let zoom = min(max(CGFloat(factor) * zoomBase, 1), camera.activeFormat.videoMaxZoomFactor)   // zoomBase: the depth camera's wide
        if eased, zoom != camera.videoZoomFactor { camera.ramp(toVideoZoomFactor: zoom, withRate: Float(2.5 * abs(log2(zoom / camera.videoZoomFactor)))) }
        else { camera.videoZoomFactor = zoom }
        if camera.isAutoFocusRangeRestrictionSupported { camera.autoFocusRangeRestriction = isNear ? .near : .none }
        camera.unlockForConfiguration()
    }

    private func holdRate(_ camera: AVCaptureDevice) {
        guard camera.activeFormat.videoSupportedFrameRateRanges.contains(where: { $0.minFrameRate <= Double(steady) && Double(steady) <= $0.maxFrameRate }) else {
            log.notice("The camera's format does not support \(self.steady, privacy: .public) frames a second; its own rate is kept")
            return
        }
        do {
            try camera.lockForConfiguration()
            camera.activeVideoMinFrameDuration = frameDuration(for: nil)
            camera.activeVideoMaxFrameDuration = frameDuration(for: nil)
            camera.unlockForConfiguration()
        } catch {
            log.error("The camera could not be held at \(self.steady, privacy: .public) frames a second: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func readColour() {
        // Frames brought to BGRA are not Log's own any more.
        let native = output?.videoSettings[kCVPixelBufferPixelFormatTypeKey as String] as? OSType != kCVPixelFormatType_32BGRA
        let colour: FrameColour = switch device?.activeColorSpace { case .P3_D65: .displayP3; case .appleLog where native: .appleLog; case .appleLog2 where native: .appleLog2; default: .sRGB }
        sink.withLock { $0.colour = colour }
    }

    private func observe(_ session: AVCaptureSession) {
        let centre = NotificationCenter.default
        observers = [
            centre.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: nil) { [weak self] note in
                guard let self else { return }
                let reason = Self.sentence(for: note)
                sessionQueue.async {
                    self.interruption = reason
                    self.emit.yield(.interrupted(reason))
                }
            },
            centre.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: nil) { [weak self] _ in
                guard let self else { return }
                sessionQueue.async {
                    self.interruption = nil
                    self.emit.yield(.interruptionEnded)
                    self.resume()
                }
            },
            centre.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil) { [weak self] note in
                guard let self else { return }
                let message = (note.userInfo?[AVCaptureSessionErrorKey] as? Error)?.localizedDescription ?? "Unknown error"
                sessionQueue.async { self.recover(from: message) }
            },
        ]
    }

    /// Restarts once. A second error before the restart takes is reported, and FeedState turns it into failed.
    private func recover(from message: String) {
        guard wantsRunning else { return }   // stopped: nothing to restart, and no "Restarting." to show
        emit.yield(.runtimeError(message))
        guard !restarting, let session else { return }
        restarting = true   // one restart per error; staying true after a failed restart is what prevents a loop
        session.startRunning()
        if session.isRunning {
            restarting = false
            readColour()
            emit.yield(.restarted)
            resume()
        } else {
            emit.yield(.runtimeError("The session did not start again"))
        }
    }

    /// Running again: read what the camera can do and give it the last four commands again.
    /// The photo output is set up again too: ProRAW is offered only once the session's connection is live.
    private func resume() {
        configurePhoto()
        readLimits()
        carryOut(also: Set(Part.allCases))
    }

    private func carryOut(also: Set<Part> = []) {
        let (o, waiting) = orders.withLock { o in
            defer { o.waiting = [] }
            return (o, o.waiting)
        }
        let parts = waiting.union(also)
        guard let device, !parts.isEmpty else { return }   // no camera yet: `resume` carries them out once there is one
        do {
            try device.lockForConfiguration()
        } catch {
            log.error("The camera refused a command: \(error.localizedDescription, privacy: .public)")
            return publish()   // the readback shows what it is still doing
        }
        if parts.contains(.light) { setLight(o.flash, on: device) }
        if !parts.isDisjoint(with: [.whiteBalance, .hold]) {
            if o.held, o.kelvin == nil { if device.isWhiteBalanceModeSupported(.locked) { device.whiteBalanceMode = .locked } }
            else { setWhiteBalance(o.kelvin, tint: o.tint, on: device) }
        }
        // Before the modes: a new point of interest takes effect when a focus or exposure mode is next set.
        if parts.contains(.point) { setPoint(o.point, on: device) }
        if device.isSubjectAreaChangeMonitoringEnabled == false { device.isSubjectAreaChangeMonitoringEnabled = true }   // ends a tap's hold
        // Outside the lens rest's branch: a bias ordered while held is consumed here, and the target bias is harmless on a locked exposure.
        if parts.contains(.bias) { device.setExposureTargetBias(min(max(Float(o.bias), device.minExposureTargetBias), device.maxExposureTargetBias)) }
        if o.locked {
            if parts.contains(.lock) {   // the lens rest: hold exposure and focus where they are
                if device.isExposureModeSupported(.locked) { device.exposureMode = .locked }
                if device.isFocusModeSupported(.locked) { device.focusMode = .locked }
            }
        } else {
            let tapped = parts.contains(.point) && o.point != nil, starts = parts.contains(.hold)
            if !parts.isDisjoint(with: [.exposure, .lock, .point, .hold]) || o.held && !parts.isDisjoint(with: [.bias, .light]) {
                if !o.held { setExposure(o.exposure, on: device) }
                else if let kept = o.exposure.held { setExposure(kept, on: device) }
                // Held, a tap, a slide for the light or a change of the lamp meters once more, and stays there.
                else if !starts, tapped || !parts.isDisjoint(with: [.bias, .light]) { if device.isExposureModeSupported(.autoExpose) { device.exposureMode = .autoExpose } }
                else if device.isExposureModeSupported(.locked) { device.exposureMode = .locked }
            }
            if !parts.isDisjoint(with: [.focus, .lock, .point, .hold]) {
                if o.held, o.focus == nil, starts || !tapped { if device.isFocusModeSupported(.locked) { device.focusMode = .locked } }
                else { setFocus(o.focus, on: device, newPoint: parts.contains(.point), tapped: tapped) }
            }
        }
        device.unlockForConfiguration()
        publish()
    }

    /// Inside the configuration lock. `.held` reads the live value now; values are clamped to the active format,
    /// and a set shutter longer than 1/30 slows the frame rate to match (1/30 or faster, or automatic, restores 30 frames a second).
    /// A value that is not finite and above zero drops the command: min and max would pass a NaN through to the camera.
    private func setExposure(_ command: ExposureCommand, on device: AVCaptureDevice) {
        guard case let .manual(shutter, iso, aperture) = command else {
            setFrameDuration(for: nil, on: device)
            if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
            return
        }
        func usable(_ setting: ExposureSetting) -> Bool { if case let .value(v) = setting { v.isFinite && v > 0 } else { true } }
        guard usable(shutter), usable(iso), usable(aperture) else { return log.notice("An exposure value that is not a number was dropped") }
        guard device.isExposureModeSupported(.custom) else { return log.notice("The camera takes no custom exposure") }
        let format = device.activeFormat
        // No longer than the format's longest frame; an automatic shutter stays within the 1/30 frame (a live value may be left over from a long shot).
        let longest = CMTimeMinimum(CMTimeMinimum(format.maxExposureDuration, CMTime(seconds: longestFrame(of: format), preferredTimescale: 1_000_000)),
                                    shutter == .automatic ? CMTime(value: 1, timescale: CMTimeScale(rate.map { 2 * $0 } ?? 30)) : .positiveInfinity)
        let seconds: Double = if case let .value(s) = shutter { s } else { CMTimeGetSeconds(device.exposureDuration) }   // below iOS 27, automatic falls back to the live value
        let set = CMTimeClampToRange(CMTime(seconds: seconds, preferredTimescale: 1_000_000),
                                          range: CMTimeRange(start: format.minExposureDuration, end: longest))
        setFrameDuration(for: shutter == .automatic ? nil : CMTimeGetSeconds(set), on: device)
        let fixed: Float = switch iso {
        case let .value(i): min(max(Float(i), format.minISO), format.maxISO)
        case .held, .automatic: min(max(device.iso, format.minISO), format.maxISO)
        }
        if #available(iOS 27.0, *) {
            let lens: Float = switch aperture {
            case .automatic: AVCaptureDevice.autoLensAperture
            case .held: AVCaptureDevice.currentLensAperture
            case let .value(a): min(max(Float(a), format.minLensAperture), format.maxLensAperture)
            }
            // An automatic shutter stays automatic: the system keeps it, and keeps it within the 1/30 frame.
            let duration = shutter == .automatic ? AVCaptureDevice.autoExposureDuration : set
            let capability = DeviceApertureCapability(format: format)
            let asked: Float? = if case .automatic = iso {
                capability.sensorISO(aperture: lens, duration: duration, iso: AVCaptureDevice.autoISO) ?? capability.sensorISO(aperture: lens, duration: duration, iso: fixed)
            } else {
                capability.sensorISO(aperture: lens, duration: duration, iso: fixed)
            }
            guard let sensorISO = asked else {
                // The part the camera could not take: a set ISO, else a set shutter, else a set aperture.
                let part: ControlKey? = if case .value = iso { .iso } else if case .value = shutter { .shutter } else if case .value = aperture { .aperture } else { nil }
                if let part { report.yield(.refused(part)) }
                return log.notice("The camera refused that exposure")
            }
            device.setExposureModeCustom(lensAperture: lens, duration: duration, iso: sensorISO) { [self] _ in landed() }
        } else {
            device.setExposureModeCustom(duration: set, iso: fixed) { [self] _ in landed() }
        }
    }

    /// Inside the configuration lock. Only where the format can run at that frame rate; otherwise the rate is left as it is.
    private func setFrameDuration(for shutter: Double?, on device: AVCaptureDevice) {
        let duration = frameDuration(for: shutter)
        let rate = 1 / CMTimeGetSeconds(duration)
        guard device.activeFormat.videoSupportedFrameRateRanges.contains(where: { $0.minFrameRate <= rate + 1e-6 && rate <= $0.maxFrameRate + 1e-6 }) else { return }
        device.activeVideoMinFrameDuration = duration
        device.activeVideoMaxFrameDuration = duration
    }

    private func setPoint(_ point: CGPoint?, on device: AVCaptureDevice) {
        var upright = point ?? CGPoint(x: 0.5, y: 0.5)
        if device.position == .front { upright.x = 1 - upright.x }   // the picture shown is mirrored; the sensor is not
        let p = CameraFeed.devicePoint(upright, angle: angle)
        guard p.x.isFinite, p.y.isFinite else { return log.notice("A point that is not a number was dropped") }
        let clamped = CGPoint(x: min(max(p.x, 0), 1), y: min(max(p.y, 0), 1))
        if device.isFocusPointOfInterestSupported { device.focusPointOfInterest = clamped }
        if device.isExposurePointOfInterestSupported { device.exposurePointOfInterest = clamped }
    }

    /// A tap focuses once at its point and holds there, through shots, until the scene changes, as Apple's Camera does:
    /// continuous focus kept searching around the point. Continuous focus is set again only when it is off or for a new point,
    /// since setting it restarts a search.
    private func setFocus(_ lensPosition: Double?, on device: AVCaptureDevice, newPoint: Bool = false, tapped: Bool = false) {
        if lensPosition != nil || !tapped && newPoint { heldAtTap = false }
        if tapped, lensPosition == nil, device.isFocusModeSupported(.autoFocus) {
            heldAtTap = true
            device.focusMode = .autoFocus
        } else if heldAtTap, lensPosition == nil, device.isFocusModeSupported(.locked) {
            device.focusMode = .locked
        } else if let lensPosition {
            guard lensPosition.isFinite else { return log.notice("A lens position that is not a number was dropped") }
            guard device.isLockingFocusWithCustomLensPositionSupported else { return }
            device.setFocusModeLocked(lensPosition: Float(min(max(lensPosition, 0), 1))) { [self] _ in landed() }
        } else if device.isFocusModeSupported(.continuousAutoFocus), newPoint || device.focusMode != .continuousAutoFocus {
            device.focusMode = .continuousAutoFocus
        }
    }

    /// The scene moved away from a tapped focus: back to following it continuously, at the same point. Not while the lens rests.
    private func sceneChanged() {
        guard heldAtTap, let device, !orders.withLock({ $0.locked || $0.held }), (try? device.lockForConfiguration()) != nil else { return }
        heldAtTap = false
        if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
        device.unlockForConfiguration()
    }

    /// Runs on the session queue; the caller awaits, so the main actor is never blocked behind a slow start or recovery.
    func measureWhite(centre: SIMD3<Double>) async -> (kelvin: Double, tint: Double)? {
        await withCheckedContinuation { (k: CheckedContinuation<(kelvin: Double, tint: Double)?, Never>) in
            sessionQueue.async { [self] in
                guard let device, device.isWhiteBalanceModeSupported(.locked), (try? device.lockForConfiguration()) != nil else { return k.resume(returning: nil) }
                defer { device.unlockForConfiguration() }
                let g = device.deviceWhiteBalanceGains
                guard let new = GreyCard.gains(current: SIMD3(Double(g.redGain), Double(g.greenGain), Double(g.blueGain)), centre: centre,
                                               maxGain: Double(device.maxWhiteBalanceGain)) else { return k.resume(returning: nil) }
                let gains = AVCaptureDevice.WhiteBalanceGains(redGain: Float(new.x), greenGain: Float(new.y), blueGain: Float(new.z))
                device.setWhiteBalanceModeLocked(with: gains) { [self] _ in landed() }
                let v = device.temperatureAndTintValues(for: gains.clamped(max: device.maxWhiteBalanceGain))
                k.resume(returning: (Double(v.temperature), Double(v.tint)))
            }
        }
    }

    /// Gains outside 1...maxWhiteBalanceGain throw, and the temperature conversion can return them.
    private func setWhiteBalance(_ kelvin: Double?, tint: Double, on device: AVCaptureDevice) {
        if let kelvin {
            guard kelvin.isFinite, kelvin > 0 else { return log.notice("A white balance that is not a number was dropped") }
            guard device.isWhiteBalanceModeSupported(.locked) else { return }
            let gains = device.deviceWhiteBalanceGains(for: .init(temperature: Float(kelvin), tint: tint.isFinite ? Float(tint) : 0)).clamped(max: device.maxWhiteBalanceGain)
            device.setWhiteBalanceModeLocked(with: gains) { [self] _ in landed() }
        } else if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
            device.whiteBalanceMode = .continuousAutoWhiteBalance
        }
    }


    private func readLimits() {
        guard let device else { return }
        let format = device.activeFormat
        let fastest = CMTimeGetSeconds(format.minExposureDuration)
        var abilities = ExposureAbilities(canLockISO: true, canSetShutterWithAutoISO: false, hasVariableAperture: false)   // below iOS 27: a set shutter and ISO only
        var stops = [Double(device.lensAperture)]
        if #available(iOS 27.0, *) {
            let capability = DeviceApertureCapability(format: format)
            // Probed at two shutters, and compared with a tolerance: the capability may round the ISO it would use.
            let probes = [CMTime(value: 1, timescale: 60), CMTime(value: 1, timescale: 250)]
            let middle = (format.minISO * format.maxISO).squareRoot()
            func gives(_ iso: Float) -> Bool {
                probes.allSatisfy { d in capability.sensorISO(aperture: nil, duration: d, iso: iso).map { abs($0 - iso) <= Swift.max(0.5, abs(iso) * 0.01) } ?? false }
            }
            abilities = ExposureAbilities(
                canLockISO: gives(middle),
                canSetShutterWithAutoISO: gives(AVCaptureDevice.autoISO),
                hasVariableAperture: capability.isVariable)
            if capability.isVariable { stops = capability.recommendedStops.map(Double.init) }
        }
        let max = Swift.max(1, device.maxWhiteBalanceGain)
        let kelvins = stride(from: 2500.0, through: 10000, by: 100).filter { k in
            let g = device.deviceWhiteBalanceGains(for: .init(temperature: Float(k), tint: 0))
            return [g.redGain, g.greenGain, g.blueGain].allSatisfy { (1...max).contains($0) }
        }
        report.yield(.limits(CameraLimits(
            abilities: abilities,
            shutterFastest: fastest, shutterSlowest: Swift.max(fastest, Swift.min(1, CMTimeGetSeconds(format.maxExposureDuration), longestFrame(of: format))),
            isoLowest: Double(format.minISO), isoHighest: Double(format.maxISO),
            apertureStops: stops,
            kelvinCoolest: kelvins.first ?? 5500, kelvinWarmest: kelvins.last ?? 5500,   // no temperature in range: none to choose from
            canSetFocus: device.isLockingFocusWithCustomLensPositionSupported)))
    }

    /// Key-value observation reports on whatever thread changed the value; readbacks are paced on the session queue.
    private func watch(_ device: AVCaptureDevice) {
        watches = [
            device.observe(\.iso) { [weak self] _, _ in self?.paceReadback() },
            device.observe(\.exposureDuration) { [weak self] _, _ in self?.paceReadback() },
            device.observe(\.lensAperture) { [weak self] _, _ in self?.paceReadback() },
            device.observe(\.lensPosition) { [weak self] _, _ in self?.paceReadback() },
            device.observe(\.deviceWhiteBalanceGains) { [weak self] _, _ in self?.paceReadback() },
            device.observe(\.exposureTargetOffset) { [weak self] _, _ in self?.paceReadback() },
            device.observe(\.exposureMode) { [weak self] _, _ in self?.paceReadback() },
            device.observe(\.focusMode) { [weak self] _, _ in self?.paceReadback() },
        ]
        if let subjectWatch { NotificationCenter.default.removeObserver(subjectWatch) }
        subjectWatch = NotificationCenter.default.addObserver(forName: AVCaptureDevice.subjectAreaDidChangeNotification, object: device, queue: nil) {
            [weak self] _ in self?.sessionQueue.async { self?.sceneChanged() }
        }
    }

    private func paceReadback() {
        let due: DispatchTime? = pacing.withLock { p in
            guard !p.scheduled else { return nil }
            p.scheduled = true
            return Swift.max(.now(), p.last + .milliseconds(100))
        }
        guard let due else { return }
        sessionQueue.asyncAfter(deadline: due) { [self] in publish() }
    }

    /// A command landed: report at once, outside the ten-a-second pace.
    private func landed() {
        sessionQueue.async { [self] in publish() }
    }

    private func publish() {
        pacing.withLock { $0 = (false, .now()) }
        guard let device else { return }
        // Right after a switch (the front camera most of all) the gains can lie outside 1...max, and the conversion then throws.
        let white = device.temperatureAndTintValues(for: device.deviceWhiteBalanceGains.clamped(max: device.maxWhiteBalanceGain))
        // What the camera holds, not what was asked: exposure locked, and focus too where it can be.
        let locked = device.exposureMode == .locked && (!device.isFocusModeSupported(.locked) || device.focusMode == .locked)
        report.yield(.readback(CameraReadback(
            shutter: CMTimeGetSeconds(device.exposureDuration),
            iso: Double(device.iso),
            aperture: Double(device.lensAperture),
            lensPosition: Double(device.lensPosition),
            kelvin: Double(white.temperature),
            tint: Double(white.tint),
            meterOffset: Double(device.exposureTargetOffset),
            isLocked: locked)))
    }

    // MARK: stills

    /// `taken` is called once the light is in, before the photograph is processed.
    func still(_ size: StillSize, _ format: StillFormat, angle: CGFloat?, taken: @escaping @Sendable () -> Void) async throws -> CapturedStill {
        try await withCheckedThrowingContinuation { done in
            sessionQueue.async { [self] in shoot(size, format, angle: angle, taken: taken, done) }
        }
    }

    /// On the session queue. What the format asks for where the camera offers it (StillPlan), otherwise the processed photograph:
    /// never a refusal for want of RAW. RAW + JPEG is one request; the delegate is called once for each file.
    private func shoot(_ size: StillSize, _ format: StillFormat, angle: CGFloat?, taken: @escaping @Sendable () -> Void, _ done: CheckedContinuation<CapturedStill, Error>) {
        if let session, session.isInterrupted { return done.resume(throwing: StillError.interrupted(interruption ?? "The camera is paused.")) }
        guard let session, session.isRunning, let device else { return done.resume(throwing: StillError.notReady) }
        guard let photo else { return done.resume(throwing: StillError.failed("The camera cannot take photographs.")) }
        var abilities = stillAbilities.withLock { $0 }
        abilities.depth = photo.isDepthDataDeliveryEnabled   // as the output is now: a depth request it would not take raises an exception
        let plan = StillPlan.plan(format, size, abilities: abilities, hevc: photo.availablePhotoCodecTypes.contains(.hevc),
                                  zoomed: device.videoZoomFactor != zoomBase, depthWanted: depthWanted)
        let codec = plan.processed.map { [AVVideoCodecKey: $0 == .hevc ? AVVideoCodecType.hevc : .jpeg] }
        let settings: AVCapturePhotoSettings, raw: Layer?
        if let kind = plan.raw, let type = photo.availableRawPhotoPixelFormatTypes.first(where: { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) == (kind == .proRAW) }) {
            settings = AVCapturePhotoSettings(rawPixelFormatType: type, processedFormat: codec)
            raw = kind == .proRAW ? .proRAW : .sensorRAW
            if kind == .bayer { settings.photoQualityPrioritization = .speed }   // and no dimensions: Bayer RAW throws on anything higher
        } else {
            settings = AVCapturePhotoSettings(format: codec ?? [AVVideoCodecKey: AVVideoCodecType.jpeg])
            settings.photoQualityPrioritization = .balanced    // .quality stops the viewfinder for 0.3 s at each shot
            raw = nil
        }
        // Only a mode the output has: any other raises an exception Swift cannot catch.
        let flash: AVCaptureDevice.FlashMode = switch orders.withLock({ $0.flash }) { case .auto: .auto; case .on: .on; default: .off }
        if photo.supportedFlashModes.contains(flash) { settings.flashMode = flash; if flash == .on, !device.isFlashAvailable { report.yield(.noLight) } }
        // A ProRAW shot is 12 MP without it. A depth shot is never asked for the largest: 12 MP, as the plan keeps it.
        if raw != .sensorRAW { settings.maxPhotoDimensions = dimensions(full: plan.full && !plan.depth, device: device, photo: photo) }
        if plan.depth {
            settings.isDepthDataDeliveryEnabled = true
            settings.embedsDepthDataInPhoto = false   // depth lives in its own layer file only
        }
        var paths: [Layer: String] = [:]
        if plan.depth { paths[.depth] = "tiff" }
        if let raw { paths[raw] = "dng" }
        if raw == nil || codec != nil { paths[.processed] = plan.processed == .hevc ? "heic" : "jpg" }
        var files: [Layer: URL] = [:]
        do { for (layer, ext) in paths { files[layer] = try StillFiles.make(ext) } } catch {
            log.error("No file for the photograph: \(error.localizedDescription, privacy: .public)")
            return done.resume(throwing: StillError.failed("The photograph could not be written."))
        }
        // Horizon-level at the moment of the shot; the file carries it as its orientation tag.
        if let connection = photo.connection(with: .video) { turn(connection, to: angle ?? self.angle) }
        let known = StillDelegate.Known(shotAt: Date(), exposureSeconds: CMTimeGetSeconds(device.exposureDuration), iso: Double(device.iso),
                                        fNumber: Double(device.lensAperture),
                                        lens: DepthCamera.lensName(device.localizedName, constituents: device.constituentDevices.map { ($0.deviceType, $0.localizedName) }))
        let id = settings.uniqueID
        let delegate = StillDelegate(files: files, known: known, log: log, taken: taken, done: done) { [self] in
            sessionQueue.async { self.stills[id] = nil }
        }
        stills[id] = delegate
        photo.capturePhoto(with: settings, delegate: delegate)
    }

    /// The largest dimensions for full resolution; for 12 MP the largest at or under 12 MP (the smallest offered where none is).
    private func dimensions(full: Bool, device: AVCaptureDevice, photo: AVCapturePhotoOutput) -> CMVideoDimensions {
        guard !full else { return photo.maxPhotoDimensions }
        func area(_ d: CMVideoDimensions) -> Int { Int(d.width) * Int(d.height) }
        let offered = device.activeFormat.supportedMaxPhotoDimensions.filter { area($0) <= area(photo.maxPhotoDimensions) }
        return offered.filter { area($0) <= 12_700_000 }.max { area($0) < area($1) } ?? offered.min { area($0) < area($1) } ?? photo.maxPhotoDimensions
    }

    private static func sentence(for note: Notification) -> String {
        let raw = note.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int ?? -1
        switch AVCaptureSession.InterruptionReason(rawValue: raw) {
        case .videoDeviceInUseByAnotherClient, .audioDeviceInUseByAnotherClient: return "A call or another app is using the camera."
        case .videoDeviceNotAvailableWithMultipleForegroundApps: return "The camera is not available with multiple apps on screen."
        case .videoDeviceNotAvailableDueToSystemPressure: return "The camera is too hot and has paused."
        case .videoDeviceNotAvailableInBackground: return "The camera pauses while the app is in the background."
        default: return "The camera is paused."
        }
    }

    // MARK: frameQueue

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output is AVCaptureAudioDataOutput {      // on the sound's own queue
            let onSound = sink.withLock { $0.onSound }
            onSound?(sampleBuffer, connection.audioChannels.map(\.averagePowerLevel))
            return
        }
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let (onFrame, colour) = sink.withLock { ($0.onFrame, $0.colour) }
        // While the camera changes over, a frame may not yet be what its colour says.
        guard let onFrame, colour.isLog == (CVPixelBufferGetPixelFormatType(buffer) != kCVPixelFormatType_32BGRA) else { return }
        let size = CGSize(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer))
        #if DEBUG
        onFrame(CameraFrame(buffer: buffer, colour: colour, size: size, rotation: connection.videoRotationAngle, time: time))   // the angle is for the stats line only
        #else
        onFrame(CameraFrame(buffer: buffer, colour: colour, size: size, time: time))
        #endif
    }
}

/// One shot's delegate. Writes the photograph to its file and finishes the waiting call exactly once.
// @unchecked: AVFoundation calls it on one queue, one callback at a time; `written` is touched only there, and `done` is in a Mutex.
private final class StillDelegate: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    /// What the device said at the shot, for what the photograph's own metadata leaves out.
    struct Known { var shotAt: Date, exposureSeconds: Double, iso: Double, fNumber: Double, lens: String }

    private let files: [Layer: URL], known: Known, log: Logger   // one file per photograph asked for: a RAW, the processed photo, or both
    private let done: Mutex<CheckedContinuation<CapturedStill, Error>?>
    private let taken, finished: @Sendable () -> Void
    private var written: [Layer: CaptureMetadata] = [:]
    private var failure: StillError?

    init(files: [Layer: URL], known: Known, log: Logger, taken: @escaping @Sendable () -> Void, done: CheckedContinuation<CapturedStill, Error>, finished: @escaping @Sendable () -> Void) {
        self.files = files; self.known = known; self.log = log
        self.done = Mutex(done)
        self.taken = taken; self.finished = finished
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didCapturePhotoFor resolvedSettings: AVCaptureResolvedPhotoSettings) { taken() }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let layer = photo.isRawPhoto ? files.keys.first { $0 == .sensorRAW || $0 == .proRAW } : .processed
        guard let layer, let file = files[layer], written[layer] == nil else { return }   // one photograph per file
        if let error { return failure = stillError(error) }
        guard let data = photo.fileDataRepresentation() else { return failure = .failed("The camera returned no photograph.") }
        do {
            try data.write(to: file)
            var made = metadata(photo.metadata)
            if photo.resolvedSettings.isFlashEnabled, made.numbers["Flash"] == nil { made.numbers["Flash"] = 1 }
            written[layer] = made
        } catch {
            log.error("The photograph could not be written: \(error.localizedDescription, privacy: .public)")
            failure = .failed("The photograph could not be written.")
        }
        if layer == .processed, written[.processed] != nil, let depthFile = files[.depth] { keepDepth(photo, in: depthFile) }
    }

    /// The depth beside the processed photo, upright by the photo's own orientation tag. Any failure drops the layer, never the shot.
    private func keepDepth(_ photo: AVCapturePhoto, in file: URL) {
        guard let depth = photo.depthData else { return log.notice("The camera delivered no depth: the shot keeps none") }
        let tag = (photo.metadata[kCGImagePropertyOrientation as String] as? NSNumber).flatMap { CGImagePropertyOrientation(rawValue: $0.uint32Value) } ?? .up
        do {
            try DepthFile.write(depth, orientation: tag, to: file)
            written[.depth] = written[.processed]
        } catch {
            log.error("The depth could not be written: \(error.localizedDescription, privacy: .public); the shot keeps none")
        }
    }

    /// Whatever arrived is kept: a RAW + JPEG shot whose JPEG failed is still a shot.
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        let kept = error == nil ? files.filter { written[$0.key] != nil } : [:]
        let outcome: Result<CapturedStill, Error> = if let error { .failure(stillError(error)) }
            else if let metadata = written[.processed] ?? written.values.first { .success(CapturedStill(files: kept, metadata: metadata)) }
            else { .failure(failure ?? StillError.failed("The camera returned no photograph.")) }
        for (layer, file) in files where kept[layer] == nil { try? FileManager.default.removeItem(at: file) }
        done.withLock { d in d.take() }?.resume(with: outcome)
        finished()
    }

    private func stillError(_ error: Error) -> StillError {
        log.error("The shot failed: \(error.localizedDescription, privacy: .public)")
        return (error as? AVError)?.code == .sessionWasInterrupted ? .interrupted("The camera was interrupted.") : .failed("The camera could not take the photograph.")
    }

    private func metadata(_ m: [String: Any]) -> CaptureMetadata {
        let exif = m[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
        let tiff = m[kCGImagePropertyTIFFDictionary as String] as? [String: Any] ?? [:]
        var made = CaptureMetadata(
            shotAt: known.shotAt, timeZone: .current,
            exposureSeconds: exif[kCGImagePropertyExifExposureTime as String] as? Double ?? known.exposureSeconds,
            iso: (exif[kCGImagePropertyExifISOSpeedRatings as String] as? [Double])?.first ?? known.iso,
            fNumber: exif[kCGImagePropertyExifFNumber as String] as? Double ?? known.fNumber,
            focalLengthMM: exif[kCGImagePropertyExifFocalLength as String] as? Double,
            lensModel: exif[kCGImagePropertyExifLensModel as String] as? String ?? known.lens,
            make: tiff[kCGImagePropertyTIFFMake as String] as? String ?? "Apple",
            model: tiff[kCGImagePropertyTIFFModel as String] as? String ?? Self.modelIdentifier)
        made.readTags(exif)
        return made
    }

    /// The phone's model identifier (e.g. "iPhone18,1"), for a photograph whose metadata does not name it.
    private static let modelIdentifier: String = {
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }()
}

extension AVCaptureDevice.WhiteBalanceGains {
    /// Into the device's 1...max: gains outside it (or not a number) make AVFoundation throw, which ends the app.
    func clamped(max: Float) -> Self {
        func clamp(_ v: Float) -> Float { v.isFinite ? Swift.min(Swift.max(v, 1), Swift.max(1, max)) : 1 }   // NaN would pass min/max
        return .init(redGain: clamp(redGain), greenGain: clamp(greenGain), blueGain: clamp(blueGain))
    }
}

extension VideoFormat {
    init(_ f: AVCaptureDevice.Format) {
        let d = CMVideoFormatDescriptionGetDimensions(f.formatDescription), ranges = f.videoSupportedFrameRateRanges, pixels = CMFormatDescriptionGetMediaSubType(f.formatDescription)
        let rich = pixels == kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange
        self.init(width: Int(d.width), height: Int(d.height), slowest: ranges.map(\.minFrameRate).min() ?? 0, fastest: ranges.map(\.maxFrameRate).max() ?? 0,
                  field: Double(f.videoFieldOfView), isPlain: pixels == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                  isLog: (rich || pixels == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange) && f.supportedColorSpaces.contains { $0 == .appleLog || $0 == .appleLog2 }, isRich: rich)
    }
}
