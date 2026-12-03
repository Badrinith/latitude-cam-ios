import AVFoundation
import LatitudeKit
import os
import SwiftUI

@main
struct Latitude2App: App {
    @State private var source: FrameSource = Self.makeSource()
    @State private var renderer: ViewfinderRenderer? = Self.makeRenderer()
    @State private var capture: CaptureModel?        // set once started; until then the lens says "Getting ready."
    @State private var opening = false

    var body: some Scene {
        WindowGroup {
            if let renderer {
                CameraScreen(source: source, renderer: renderer, capture: capture)
                    .task {
                        guard !opening, capture == nil else { return }
                        opening = true
                        guard let made = await Self.makeCapture(source) else { return }
                        await made.start()
                        capture = made
                    }
            } else {
                Text("This device cannot draw the viewfinder.")
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.black)
            }
        }
    }

    /// The synthetic picture when asked for (LAT2_FEED=synthetic, debug builds only) or when there is no back wide camera, as in the simulator.
    /// LAT2_REFUSE_ISO=1 (debug builds, as a launch argument or in the environment) makes it refuse a locked ISO, as the iPhone Duo does.
    private static func makeSource() -> FrameSource {
        #if DEBUG
        let process = ProcessInfo.processInfo
        let refusesISO = process.environment["LAT2_REFUSE_ISO"] == "1" || process.arguments.contains("LAT2_REFUSE_ISO=1")
        if process.environment["LAT2_FEED"] == "synthetic" { return SyntheticFeed(refusesLockedISO: refusesISO) }
        #else
        let refusesISO = false
        #endif
        if AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) == nil { return SyntheticFeed(refusesLockedISO: refusesISO) }
        return CameraFeed()
    }

    private static let log = Logger(subsystem: "com.latitude.cam.two", category: "capture")

    /// The store and roll book in Application Support/Negatives (backed up, never cleaned automatically), opened only once protected
    /// data is available: a locked device would make a good rolls.json unreadable, and the book would set it aside as damaged.
    /// DEBUG with the synthetic feed: a temporary store and an in-memory library, so the simulator never touches the Mac's Photos.
    @MainActor private static func makeCapture(_ source: FrameSource) async -> CaptureModel? {
        guard let camera = source as? StillCamera else { return nil }
        // Subscribed before the check, so an unlock between the two is not missed.
        let unlocked = NotificationCenter.default.notifications(named: UIApplication.protectedDataDidBecomeAvailableNotification)
        if !UIApplication.shared.isProtectedDataAvailable {
            for await _ in unlocked where UIApplication.shared.isProtectedDataAvailable { break }
        }
        #if DEBUG
        let synthetic = source is SyntheticFeed
        #else
        let synthetic = false
        #endif
        let root = (synthetic ? URL.temporaryDirectory : URL.applicationSupportDirectory).appendingPathComponent("Negatives", isDirectory: true)
        let library: PhotoLibrary = synthetic ? MemoryPhotoLibrary() : SystemPhotoLibrary()
        do {
            let store = try NegativeStore(root: root)
            let gpu = try GPU.shared()
            return CaptureModel(camera: camera, store: store, rolls: try RollBook(root: root), library: library,
                                exporter: Exporter(developer: try Developer(gpu: gpu, store: store), gpu: gpu),
                                freeSpace: {
                                    // shortcut: an unreadable figure does not refuse the shot; a full disk still fails the store's write.
                                    (try? root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
                                        .volumeAvailableCapacityForImportantUsage ?? .max
                                })
        } catch {
            log.error("the store could not be opened: \(error, privacy: .public)")
            return nil
        }
    }

    private static func makeRenderer() -> ViewfinderRenderer? {
        let renderer: ViewfinderRenderer
        do {
            renderer = try ViewfinderRenderer(gpu: GPU.shared())
        } catch {
            Logger(subsystem: "com.latitude.cam.two", category: "viewfinder").error("viewfinder could not be made: \(error, privacy: .public)")
            return nil
        }
        // The neutral look without grain: grain shimmers when the live picture is scaled down to the screen.
        var live = Recipe.neutral
        live.film.grain = 0
        renderer.recipe = live
        return renderer
    }
}
