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
    private let controls: [LockedControl], onFilm: @MainActor @Sendable (FilmStock) -> Void
    private var hand: LockedHand?, chosenFilm: String?     // a film picked here; nil: the roll's own
    private let loaded: String?
    private var watches: [NSObjectProtocol] = []
    @MainActor private var coordinator: AVCaptureDevice.RotationCoordinator?, watching: NSKeyValueObservation?
    @MainActor private weak var picture: AVCaptureVideoPreviewLayer?
    private static let log = Logger(subsystem: "com.latitude.cam.two", category: "locked")
    /// The widest set of lenses this phone has, so the zoom crosses them; the main lens alone if something is to be set by hand.
    private let device: AVCaptureDevice?

    @MainActor init(folder: URL, film: LockedFilm?, loaded: String?, places: Bool, controls: [LockedControl], onFilm: @escaping @MainActor @Sendable (FilmStock) -> Void,
                    onKept: @escaping @MainActor @Sendable (Bool) -> Void) {
        self.folder = folder; self.film = film; self.loaded = loaded; self.controls = controls; self.onFilm = onFilm; self.onKept = onKept
        let sets: [AVCaptureDevice.DeviceType] = controls.contains(where: \.isManual) ? [] : [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera]
        device = AVCaptureDevice.DiscoverySession(deviceTypes: sets + [.builtInWideAngleCamera], mediaType: .video, position: .back).devices.first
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
            Self.log.notice("made \(self.isMade), running \(self.session.isRunning), controls \(self.session.controls.count)")
        }
    }
    var isRunning: Bool { session.isRunning }
    /// Apple's Camera warms up on the Lock Screen as this one opens. iOS then gives the Camera Control away and does not give it back,
    /// though the picture keeps running; only a fresh start of the session asks for it again.
    func renew() {
        queue.async { [self] in
            guard session.isRunning else { return }
            session.stopRunning(); session.startRunning()
            Self.log.notice("renewed, running \(self.session.isRunning)")
        }
    }
    @MainActor func stop() { whereabouts?.stopUpdatingLocation(); queue.async { [self] in if session.isRunning { session.stopRunning() } } }

    private func make() -> Bool {
        guard let device, let input = try? AVCaptureDeviceInput(device: device) else { Self.log.error("no camera to open"); return false }
        watch()
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        guard session.canAddInput(input), session.canAddOutput(photo) else { Self.log.error("the camera or its photo output was refused"); return false }
        session.addInput(input); session.addOutput(photo)
        if let film, session.canAddOutput(film.output) { session.addOutput(film.output) }
        // A set of lenses starts on its widest: 1x is where it changes to the next.
        if device.deviceType != .builtInWideAngleCamera, device.deviceType != .builtInDualCamera,
           let one = device.virtualDeviceSwitchOverVideoZoomFactors.first, (try? device.lockForConfiguration()) != nil {
            device.videoZoomFactor = CGFloat(truncating: one); device.unlockForConfiguration()
        }
        if session.supportsControls {
            session.setControlsDelegate(self, queue: queue)
            hand = LockedHand(device)
            for control in controls.compactMap({ make($0, for: device) }).prefix(session.maxControlsCount) where session.canAddControl(control) { session.addControl(control) }
        }
        return true
    }

    /// Nil where there is nothing to choose.
    private func make(_ control: LockedControl, for device: AVCaptureDevice) -> AVCaptureControl? {
        switch control {
        case .zoom: return AVCaptureSystemZoomSlider(device: device)
        case .exposure: return AVCaptureSystemExposureBiasSlider(device: device)
        case .film:
            guard let film else { return nil }
            let stocks = FilmStock.all + FilmStock.luts       // an imported LUT is the app's own: it cannot be read here
            return picker("Film", "film.stack", stocks.map(\.name), at: stocks.firstIndex { $0.id == loaded } ?? 0) { [weak self] i in
                guard let self else { return }
                chosenFilm = stocks[i].id; film.load(stocks[i])
                Task { @MainActor [onFilm] in onFilm(stocks[i]) }
            }
        case .shutter, .aperture, .iso, .focus, .white, .tint:
            guard let (title, symbol, ladder) = hand?.offers(control), ladder.stops.count > 1 else { return nil }
            return picker(title, symbol, ladder.stops.map(\.label), at: ladder.autoIndex ?? 0) { [weak self] i in self?.hand?.set(control, to: ladder.stops[i].value) }
        }
    }
    /// The action queue is set before the stop: a picker asserts against its queue.
    private func picker(_ title: String, _ symbol: String, _ labels: [String], at index: Int, _ pick: @escaping @Sendable (Int) -> Void) -> AVCaptureControl {
        let made = AVCaptureIndexPicker(title, symbolName: symbol, localizedIndexTitles: labels)
        made.setActionQueue(queue, action: pick)
        made.selectedIndex = index
        return made
    }

    /// Why the picture stopped, for the log.
    private func watch() {
        guard watches.isEmpty else { return }
        for name in [AVCaptureSession.wasInterruptedNotification, AVCaptureSession.interruptionEndedNotification, AVCaptureSession.runtimeErrorNotification] {
            watches.append(NotificationCenter.default.addObserver(forName: name, object: session, queue: nil) { note in
                Self.log.notice("\(name.rawValue, privacy: .public) \(String(describing: note.userInfo), privacy: .public)")
            })
        }
    }
    deinit { watches.forEach(NotificationCenter.default.removeObserver) }

    /// Keeps the live picture level as the phone turns.
    @MainActor func follow(_ layer: AVCaptureVideoPreviewLayer) {
        guard coordinator == nil, let device else { return }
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
            guard session.isRunning, let connection = photo.connection(with: .video), connection.isActive else {
                Self.log.error("press refused: running \(self.session.isRunning), interrupted \(self.session.isInterrupted)")
                return tell(false)
            }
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
            try data.write(to: folder.appendingPathComponent(LockedShot.name(at: Date(), film: chosenFilm)), options: .atomic)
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
