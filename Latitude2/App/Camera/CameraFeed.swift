import AVFoundation
import LatitudeKit
import os
import Synchronization

/// One upright camera frame. The pixel buffer is kept alive by this value.
/// Frames come from the capture pool: keep them no longer than it takes to draw, or the camera drops frames.
struct CameraFrame: @unchecked Sendable {   // CVPixelBuffer is not Sendable; the buffer is never written after capture
    let buffer: CVPixelBuffer               // 32BGRA
    let colour: FrameColour
    let size: CGSize
    var rotation: CGFloat? = nil            // the angle the camera turned it by, for the debug figures; nil for a synthetic frame
}

@MainActor protocol FrameSource: AnyObject {
    var status: FeedStatus { get }
    var onFrame: (@Sendable (CameraFrame) -> Void)? { get set }     // called off the main thread
    var onStatus: (@MainActor (FeedStatus) -> Void)? { get set }
    func start()
    func stop()
    func attach(previewLayer: CALayer)                              // the layer the frames are shown in
}

/// The back wide camera, delivering upright BGRA frames.
@MainActor final class CameraFeed: FrameSource {
    private(set) var status: FeedStatus = .starting {
        didSet { if status != oldValue { onStatus?(status) } }
    }
    var onStatus: (@MainActor (FeedStatus) -> Void)?
    var onFrame: (@Sendable (CameraFrame) -> Void)? {
        get { capture.sink.withLock { $0.onFrame } }
        set { capture.sink.withLock { $0.onFrame = newValue } }
    }

    private let capture = Capture()
    private var wanted = false
    private weak var previewLayer: CALayer?
    private var rotation: (coordinator: AVCaptureDevice.RotationCoordinator, watch: NSKeyValueObservation)?

    private(set) var limits = CameraLimits.none {
        didSet { if limits != oldValue { onLimits?(limits) } }
    }
    var onLimits: (@MainActor (CameraLimits) -> Void)?
    var onReadback: (@MainActor (CameraReadback) -> Void)?
    var onRefused: (@MainActor (ControlKey) -> Void)?
    private(set) var readback: CameraReadback?    // nil until the camera has reported

    init() {
        let events = capture.events
        Task { [weak self] in
            for await event in events { self?.handle(event) }
        }
        let reports = capture.reports
        Task { [weak self] in
            for await report in reports {
                guard let self else { return }
                switch report {
                case let .limits(limits): self.limits = limits
                case let .readback(readback): self.readback = readback; onReadback?(readback)
                case let .refused(key): onRefused?(key)
                }
            }
        }
    }

    func setExposure(_ command: ExposureCommand) { capture.order(.exposure) { $0.exposure = command } }
    func setFocus(lensPosition: Double?) { capture.order(.focus) { $0.focus = lensPosition } }
    func setWhiteBalance(kelvin: Double?) { capture.order(.whiteBalance) { $0.kelvin = kelvin } }
    func setLocked(_ locked: Bool) { capture.order(.lock) { $0.locked = locked } }

    /// Puts the ladder on the Camera Control button, if this phone has one; a slide on it reports the stop it reached, on the main actor.
    func showOnButton(_ ladder: ButtonLadder, onSelect: @escaping @MainActor @Sendable (Int) -> Void) {
        capture.showOnButton(ladder, onSelect: onSelect)
    }

    func start() {
        wanted = true
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            handle(.authorised)
            capture.start()
        case .notDetermined:
            Task { [weak self] in
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                guard let self, self.wanted else { return }
                if granted {
                    self.handle(.authorised)
                    self.capture.start()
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
        capture.stop()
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
        guard rotation?.coordinator.device == nil, let previewLayer,
              let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else { return }
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
        let capture = capture
        let watch = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { coordinator, _ in
            capture.setRotation(coordinator.videoRotationAngleForHorizonLevelPreview)
        }
        rotation = (coordinator, watch)
    }
}

/// The capture session and its sample-buffer delegate, kept off the main actor.
// @unchecked: session state is touched only on `sessionQueue`; what other threads touch is in the `sink`, `orders` and `pacing` Mutexes.
private final class Capture: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureSessionControlsDelegate, @unchecked Sendable {
    struct Sink { var onFrame: (@Sendable (CameraFrame) -> Void)?; var colour = FrameColour.sRGB }
    enum Part: Hashable, CaseIterable { case exposure, focus, whiteBalance, lock }
    /// The last command of each kind, and the kinds given since they were last carried out.
    struct Orders: Sendable {
        var exposure = ExposureCommand.automatic, focus: Double?, kelvin: Double?, locked = false
        var waiting: Set<Part> = []
    }
    enum Report: Sendable { case limits(CameraLimits), readback(CameraReadback), refused(ControlKey) }

    let sink = Mutex(Sink())
    let events: AsyncStream<FeedEvent>
    private let emit: AsyncStream<FeedEvent>.Continuation
    let reports: AsyncStream<Report>
    private let report: AsyncStream<Report>.Continuation
    private let orders = Mutex(Orders())
    private let pacing = Mutex((scheduled: false, last: DispatchTime(uptimeNanoseconds: 0)))   // readbacks at most ten a second

    private let sessionQueue = DispatchQueue(label: "Latitude2.camera.session")
    private let frameQueue = DispatchQueue(label: "Latitude2.camera.frames")
    // sessionQueue only, from here down
    private var session: AVCaptureSession?
    private var device: AVCaptureDevice?
    private var output: AVCaptureVideoDataOutput?
    private var observers: [NSObjectProtocol] = []
    private var wantsRunning = false
    private var restarting = false
    private var watches: [NSKeyValueObservation] = []
    private var angle: CGFloat = 90     // the coordinator's angle once it reports; 90 is upright for a portrait phone
    private var button: (ladder: ButtonLadder, onSelect: @MainActor @Sendable (Int) -> Void)?   // what the Camera Control should offer
    private var picker: (ladder: ButtonLadder, control: AVCaptureIndexPicker)?                    // what it offers now
    private var pickerShows: Int?          // the stop the picker last reported or was given
    private var pickerSaid: Int?           // the stop the picker itself last reported: never pushed back to it
    private var refused: ButtonLadder?     // a picker the session would not take: not asked for again until the key or its stops change
    private let log = Logger(subsystem: "com.latitude.cam.two", category: "camera")

    override init() {
        (events, emit) = AsyncStream.makeStream()
        (reports, report) = AsyncStream.makeStream()
        super.init()
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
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

    func showOnButton(_ ladder: ButtonLadder, onSelect: @escaping @MainActor @Sendable (Int) -> Void) {
        sessionQueue.async { [self] in
            button = (ladder, onSelect)
            showButton()
        }
    }

    func setRotation(_ degrees: CGFloat) {
        sessionQueue.async { [self] in
            angle = degrees
            orient()
        }
    }

    // MARK: sessionQueue

    private func configure() -> AVCaptureSession? {
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            emit.yield(.noDevice)
            return nil
        }
        let session = AVCaptureSession()
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.setSampleBufferDelegate(self, queue: frameQueue)

        let input: AVCaptureDeviceInput
        do {
            input = try AVCaptureDeviceInput(device: camera)
        } catch {
            log.error("Camera input could not be created: \(error.localizedDescription, privacy: .public)")
            emit.yield(.setupFailed)
            return nil
        }
        session.beginConfiguration()
        session.sessionPreset = .photo
        guard session.canAddInput(input), session.canAddOutput(output) else {
            session.commitConfiguration()
            log.error("Camera input or output could not be added to the session")
            emit.yield(.setupFailed)
            return nil
        }
        session.addInput(input)
        session.addOutput(output)
        session.commitConfiguration()
        lockThirtyFramesASecond(camera)

        self.session = session
        self.device = camera
        self.output = output
        orient()
        // The controls delegate is set once, before any control is offered.
        if session.supportsControls { session.setControlsDelegate(self, queue: sessionQueue) }
        showButton()
        observe(session)
        watch(camera)
        return session
    }

    /// One picker on the Camera Control, made again only when the key or its stops change; otherwise only its stop moves.
    /// The action queue is set before the stop: a picker asserts against its queue, and the other order crashes.
    private func showButton() {
        guard let session, session.supportsControls, let (ladder, onSelect) = button else { return }
        let index = min(max(ladder.selected, 0), ladder.labels.count - 1)
        func same(_ other: ButtonLadder?) -> Bool { other?.title == ladder.title && other?.labels == ladder.labels }
        if let picker, same(picker.ladder) {
            // Only a value the slide did not reach (a wall, a refused stop) or one set elsewhere is pushed back; never the slide's own echo.
            // Once the model has moved away from what the picker said, that echo is spent: a return to it must be pushed.
            if index != pickerSaid, index != pickerShows { picker.control.selectedIndex = index; pickerShows = index; pickerSaid = nil }
            return
        }
        let offered = ladder.labels.count > 1       // one stop (a fixed aperture) is nothing to choose
        if same(refused) || (picker == nil && !offered) { return }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if let old = picker?.control { session.removeControl(old) }
        picker = nil
        pickerSaid = nil
        refused = nil
        guard session.maxControlsCount > 0, offered else { return }
        let control = AVCaptureIndexPicker(ladder.title, symbolName: ladder.symbol, numberOfIndexes: ladder.labels.count,
                                           localizedTitleTransform: { ladder.pickerTitle($0) })
        control.setActionQueue(sessionQueue) { [weak self] index in
            self?.pickerShows = index         // on the session queue, like everything else here
            self?.pickerSaid = index
            Task { @MainActor in onSelect(index) }
        }
        control.selectedIndex = index
        guard session.canAddControl(control) else {
            refused = ladder
            return log.notice("The Camera Control refused the picker")
        }
        session.addControl(control)
        picker = (ladder, control)
        pickerShows = index
    }

    // The system's own overlay needs nothing from the screen.
    func sessionControlsDidBecomeActive(_ session: AVCaptureSession) {}
    func sessionControlsWillEnterFullscreenAppearance(_ session: AVCaptureSession) {}
    func sessionControlsWillExitFullscreenAppearance(_ session: AVCaptureSession) {}
    func sessionControlsDidBecomeInactive(_ session: AVCaptureSession) {}

    /// Horizon-level for the preview layer, at the rotation coordinator's angle.
    /// A refused angle falls back to 90, 270, then 0, so the frame is never left unrotated without a try.
    private func orient() {
        guard let connection = output?.connection(with: .video) else { return }
        if let angle = [angle, 90, 270, 0].first(where: { connection.isVideoRotationAngleSupported($0) }) {
            connection.videoRotationAngle = angle
        }
    }

    /// A dim room must not halve the frame rate: hold 30 frames a second when the format allows it.
    private func lockThirtyFramesASecond(_ camera: AVCaptureDevice) {
        guard camera.activeFormat.videoSupportedFrameRateRanges.contains(where: { $0.minFrameRate <= 30 && 30 <= $0.maxFrameRate }) else {
            log.notice("The camera's format does not support 30 frames a second; its own rate is kept")
            return
        }
        do {
            try camera.lockForConfiguration()
            camera.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30)
            camera.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 30)
            camera.unlockForConfiguration()
        } catch {
            log.error("The camera could not be held at 30 frames a second: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func readColour() {
        let colour: FrameColour = device?.activeColorSpace == .P3_D65 ? .displayP3 : .sRGB
        sink.withLock { $0.colour = colour }
    }

    private func observe(_ session: AVCaptureSession) {
        let centre = NotificationCenter.default
        observers = [
            centre.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: nil) { [weak self] note in
                guard let self else { return }
                let reason = Self.sentence(for: note)
                sessionQueue.async { self.emit.yield(.interrupted(reason)) }
            },
            centre.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: nil) { [weak self] _ in
                guard let self else { return }
                sessionQueue.async {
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
    private func resume() {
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
        if parts.contains(.whiteBalance) { setWhiteBalance(o.kelvin, on: device) }
        if o.locked {
            if parts.contains(.lock) {   // the lens rest: hold exposure and focus where they are
                if device.isExposureModeSupported(.locked) { device.exposureMode = .locked }
                if device.isFocusModeSupported(.locked) { device.focusMode = .locked }
            }
        } else {
            if !parts.isDisjoint(with: [.exposure, .lock]) { setExposure(o.exposure, on: device) }
            if !parts.isDisjoint(with: [.focus, .lock]) { setFocus(o.focus, on: device) }
        }
        device.unlockForConfiguration()
        publish()
    }

    /// Inside the configuration lock. `.held` reads the live value now; values are clamped to the active format,
    /// and a set shutter is never longer than 1/30 so the viewfinder keeps its 30 frames a second.
    /// A value that is not finite and above zero drops the command: min and max would pass a NaN through to the camera.
    private func setExposure(_ command: ExposureCommand, on device: AVCaptureDevice) {
        guard case let .manual(shutter, iso, aperture) = command else {
            if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
            return
        }
        func usable(_ setting: ExposureSetting) -> Bool { if case let .value(v) = setting { v.isFinite && v > 0 } else { true } }
        guard usable(shutter), usable(iso), usable(aperture) else { return log.notice("An exposure value that is not a number was dropped") }
        guard device.isExposureModeSupported(.custom) else { return log.notice("The camera takes no custom exposure") }
        let format = device.activeFormat
        let slowest = CMTimeMinimum(format.maxExposureDuration, CMTime(value: 1, timescale: 30))
        let seconds: Double = if case let .value(s) = shutter { s } else { CMTimeGetSeconds(device.exposureDuration) }   // below iOS 27, automatic falls back to the live value
        let set = CMTimeClampToRange(CMTime(seconds: seconds, preferredTimescale: 1_000_000),
                                          range: CMTimeRange(start: format.minExposureDuration, end: slowest))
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

    private func setFocus(_ lensPosition: Double?, on device: AVCaptureDevice) {
        if let lensPosition {
            guard lensPosition.isFinite else { return log.notice("A lens position that is not a number was dropped") }
            guard device.isLockingFocusWithCustomLensPositionSupported else { return }
            device.setFocusModeLocked(lensPosition: Float(min(max(lensPosition, 0), 1))) { [self] _ in landed() }
        } else if device.isFocusModeSupported(.continuousAutoFocus) {
            device.focusMode = .continuousAutoFocus
        }
    }

    /// Gains outside 1...maxWhiteBalanceGain throw, and the temperature conversion can return them.
    private func setWhiteBalance(_ kelvin: Double?, on device: AVCaptureDevice) {
        if let kelvin {
            guard kelvin.isFinite, kelvin > 0 else { return log.notice("A white balance that is not a number was dropped") }
            guard device.isWhiteBalanceModeSupported(.locked) else { return }
            let gains = Self.clamped(device.deviceWhiteBalanceGains(for: .init(temperature: Float(kelvin), tint: 0)), max: device.maxWhiteBalanceGain)
            device.setWhiteBalanceModeLocked(with: gains) { [self] _ in landed() }
        } else if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
            device.whiteBalanceMode = .continuousAutoWhiteBalance
        }
    }

    private static func clamped(_ g: AVCaptureDevice.WhiteBalanceGains, max: Float) -> AVCaptureDevice.WhiteBalanceGains {
        func clamp(_ v: Float) -> Float { Swift.min(Swift.max(v, 1), Swift.max(1, max)) }
        return .init(redGain: clamp(g.redGain), greenGain: clamp(g.greenGain), blueGain: clamp(g.blueGain))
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
        let kelvins = stride(from: 2800.0, through: 8400, by: 100).filter { k in
            let g = device.deviceWhiteBalanceGains(for: .init(temperature: Float(k), tint: 0))
            return [g.redGain, g.greenGain, g.blueGain].allSatisfy { (1...max).contains($0) }
        }
        report.yield(.limits(CameraLimits(
            abilities: abilities,
            shutterFastest: fastest, shutterSlowest: Swift.max(fastest, Swift.min(1.0 / 30, CMTimeGetSeconds(format.maxExposureDuration))),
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
        // What the camera holds, not what was asked: exposure locked, and focus too where it can be.
        let locked = device.exposureMode == .locked && (!device.isFocusModeSupported(.locked) || device.focusMode == .locked)
        report.yield(.readback(CameraReadback(
            shutter: CMTimeGetSeconds(device.exposureDuration),
            iso: Double(device.iso),
            aperture: Double(device.lensAperture),
            lensPosition: Double(device.lensPosition),
            kelvin: Double(device.temperatureAndTintValues(for: device.deviceWhiteBalanceGains).temperature),
            meterOffset: Double(device.exposureTargetOffset),
            isLocked: locked)))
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
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let (onFrame, colour) = sink.withLock { ($0.onFrame, $0.colour) }
        guard let onFrame else { return }
        let size = CGSize(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer))
        #if DEBUG
        onFrame(CameraFrame(buffer: buffer, colour: colour, size: size, rotation: connection.videoRotationAngle))   // the angle is for the stats line only
        #else
        onFrame(CameraFrame(buffer: buffer, colour: colour, size: size))
        #endif
    }
}
