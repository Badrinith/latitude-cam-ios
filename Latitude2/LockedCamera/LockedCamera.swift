@preconcurrency import AVFoundation
import CoreLocation
import LatitudeKit
import os

/// The back camera on a locked phone. Each photograph is written to the folder iOS keeps for the app, which puts it on the roll when it
/// opens (CaptureModel.takeIn).
/// @unchecked: everything mutable is used on `queue` only, but for the coordinator, which is made and read on the main actor.
final class LockedCamera: NSObject, AVCapturePhotoCaptureDelegate, AVCaptureSessionControlsDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let folder: URL, queue = DispatchQueue(label: "com.latitude.cam.two.locked"), photo = AVCapturePhotoOutput()
    private let film: LockedFilm?      // nil: the picture as the camera sees it
    /// The place to write in each photograph, when the owner turned that on. Only read on the main actor.
    @MainActor private let whereabouts: CLLocationManager?
    private let onKept: @MainActor @Sendable (Bool) -> Void
    private var isMade = false
    @MainActor private var coordinator: AVCaptureDevice.RotationCoordinator?, watching: NSKeyValueObservation?
    @MainActor private weak var picture: AVCaptureVideoPreviewLayer?
    private static let log = Logger(subsystem: "com.latitude.cam.two", category: "locked")
    /// The widest set of lenses this phone has, so the zoom crosses them.
    static let device = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera],
                                                         mediaType: .video, position: .back).devices.first

    @MainActor init(folder: URL, film: LockedFilm?, places: Bool, onKept: @escaping @MainActor @Sendable (Bool) -> Void) {
        self.folder = folder; self.film = film; self.onKept = onKept
        let manager = places ? CLLocationManager() : nil
        manager?.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        whereabouts = manager
        // The app asks for location, never this: not allowed here, the photographs have no place.
        if let manager, [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus) { manager.startUpdatingLocation() }
    }

    func start() {
        queue.async { [self] in
            if !isMade { isMade = make() }
            if isMade, !session.isRunning { session.startRunning() }
        }
    }
    @MainActor func stop() { whereabouts?.stopUpdatingLocation(); queue.async { [self] in if session.isRunning { session.stopRunning() } } }

    private func make() -> Bool {
        guard let device = Self.device, let input = try? AVCaptureDeviceInput(device: device) else { return false }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        guard session.canAddInput(input), session.canAddOutput(photo) else { return false }
        session.addInput(input); session.addOutput(photo)
        if let film, session.canAddOutput(film.output) { session.addOutput(film.output) }
        // A set of lenses starts on its widest: 1x is where it changes to the next.
        if device.deviceType != .builtInWideAngleCamera, device.deviceType != .builtInDualCamera,
           let one = device.virtualDeviceSwitchOverVideoZoomFactors.first, (try? device.lockForConfiguration()) != nil {
            device.videoZoomFactor = CGFloat(truncating: one); device.unlockForConfiguration()
        }
        if session.supportsControls {
            session.setControlsDelegate(self, queue: queue)
            let zoom = AVCaptureSystemZoomSlider(device: device)
            if session.canAddControl(zoom) { session.addControl(zoom) }
        }
        return true
    }

    /// Keeps the live picture level as the phone turns.
    @MainActor func follow(_ layer: AVCaptureVideoPreviewLayer) {
        guard coordinator == nil, let device = Self.device else { return }
        let made = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: layer)
        coordinator = made; picture = layer
        watching = made.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] c, _ in
            let angle = c.videoRotationAngleForHorizonLevelPreview
            Task { @MainActor in self?.level(angle) }
        }
    }
    @MainActor private func level(_ angle: CGFloat) {
        if let to = picture?.connection, to.isVideoRotationAngleSupported(angle) { to.videoRotationAngle = angle }
        queue.async { [self] in
            if let to = film?.output.connection(with: .video), to.isVideoRotationAngleSupported(angle) { to.videoRotationAngle = angle }
        }
    }

    @MainActor func take() {
        let angle = coordinator?.videoRotationAngleForHorizonLevelCapture ?? 90, place = Place(whereabouts?.location, now: Date())
        queue.async { [self] in
            guard session.isRunning, let connection = photo.connection(with: .video), connection.isActive else { return tell(false) }
            if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
            let hevc = photo.availablePhotoCodecTypes.contains(.hevc)
            let settings = hevc ? AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc]) : AVCapturePhotoSettings()
            if let place { settings.metadata = [kCGImagePropertyGPSDictionary as String: place.gps] }
            photo.capturePhoto(with: settings, delegate: self)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard error == nil, let data = photo.fileDataRepresentation() else {
            Self.log.error("no photograph: \(String(describing: error), privacy: .public)")
            return tell(false)
        }
        do {
            // Named by time, so the app takes them in the order they were taken.
            try data.write(to: folder.appendingPathComponent("\(Int(Date().timeIntervalSince1970 * 1000)).heic"), options: .atomic)
            tell(true)
        } catch {
            Self.log.error("the photograph could not be written: \(error, privacy: .public)")
            tell(false)
        }
    }
    private func tell(_ kept: Bool) { Task { @MainActor [onKept] in onKept(kept) } }

    // The system's own overlay needs nothing from the screen.
    func sessionControlsDidBecomeActive(_ session: AVCaptureSession) {}
    func sessionControlsWillEnterFullscreenAppearance(_ session: AVCaptureSession) {}
    func sessionControlsWillExitFullscreenAppearance(_ session: AVCaptureSession) {}
    func sessionControlsDidBecomeInactive(_ session: AVCaptureSession) {}
}
