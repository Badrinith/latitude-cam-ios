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

    init() {
        let events = capture.events
        Task { [weak self] in
            for await event in events { self?.handle(event) }
        }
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
// @unchecked: session state is touched only on `sessionQueue`; what the frame queue reads is in the `sink` Mutex.
private final class Capture: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    struct Sink { var onFrame: (@Sendable (CameraFrame) -> Void)?; var colour = FrameColour.sRGB }

    let sink = Mutex(Sink())
    let events: AsyncStream<FeedEvent>
    private let emit: AsyncStream<FeedEvent>.Continuation

    private let sessionQueue = DispatchQueue(label: "Latitude2.camera.session")
    private let frameQueue = DispatchQueue(label: "Latitude2.camera.frames")
    // sessionQueue only, from here down
    private var session: AVCaptureSession?
    private var device: AVCaptureDevice?
    private var output: AVCaptureVideoDataOutput?
    private var observers: [NSObjectProtocol] = []
    private var wantsRunning = false
    private var restarting = false
    private var angle: CGFloat = 90     // the coordinator's angle once it reports; 90 is upright for a portrait phone
    private let log = Logger(subsystem: "com.latitude.cam.two", category: "camera")

    override init() {
        (events, emit) = AsyncStream.makeStream()
        super.init()
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
        emit.finish()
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
            }
        }
    }

    func stop() {
        sessionQueue.async { [self] in
            wantsRunning = false
            restarting = false
            session?.stopRunning()
            emit.yield(.stopped)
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
        observe(session)
        return session
    }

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
                sessionQueue.async { self.emit.yield(.interruptionEnded) }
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
        } else {
            emit.yield(.runtimeError("The session did not start again"))
        }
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
