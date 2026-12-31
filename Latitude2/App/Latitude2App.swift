import AVFoundation
import LatitudeKit
import LockedCameraCapture
import os
import SwiftUI

@main
struct Latitude2App: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate   // the orientations each screen may take
    @State private var source: FrameSource = Self.makeSource()
    @State private var renderer: ViewfinderRenderer? = Self.makeRenderer()
    @State private var capture: CaptureModel?        // set once started; until then the lens says "Getting ready."
    @State private var gallery: (model: GalleryModel, images: FrameImages)?   // made with capture, from its darkroom
    @State private var captureFailed = false         // the store or GPU could not be opened; tried again on the next activation
    @State private var opening = false
    @State private var pendingRecipe: URL?          // a shared recipe or LUT that arrived before the shelf was open
    @State private var notice = RecipeNotice()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            switch ProcessInfo.processInfo.environment["LAT2_SCREEN"] {
            case "gallery": GalleryDemo()
            case "settings": GalleryDemo(settings: true)
            case "editor": GalleryDemo(editor: true)
            case "firstrun": FirstRunScreen(start: FirstRunScreen.Page.allCases.first { "\($0)" == ProcessInfo.processInfo.environment["LAT2_TOUR"] } ?? .films) {}   // LAT2_TOUR=pro: that page
            case "launch": LaunchScreen()           // the launch card, held for screenshots
            default: camera
            }
            #else
            camera
            #endif
        }
    }

    /// Reads the shared look or LUT and saves it under a free name; held until the shelves are open if it arrives first.
    @MainActor private func addRecipe(_ url: URL) {
        guard let shelf = capture?.darkroom.shelf else { pendingRecipe = url; return }
        pendingRecipe = nil
        if LUTShelf.isLUT(url), let luts = capture?.darkroom.luts {
            Task { notice.alert = await luts.add(url); RecipeImport.discardCopy(url) }
            return
        }
        defer { RecipeImport.discardCopy(url) }     // iOS copied it into Documents/Inbox
        notice.alert = RecipeImport.add(url, to: shelf)
    }

    @ViewBuilder private var camera: some View {
        cameraContent
            .onOpenURL { addRecipe($0) }
            .onChange(of: capture != nil) { _, ready in
                if ready, let url = pendingRecipe { addRecipe(url) }
            }
            .recipeNotice()
            .environment(notice)
            .modifier(LaunchSplash())
    }

    @ViewBuilder private var cameraContent: some View {
        if let renderer {
            CameraScreen(source: source, renderer: renderer, capture: capture, captureFailed: captureFailed,
                         gallery: gallery?.model, images: gallery?.images)
                .task { await openCapture() }
                .task(id: capture != nil) { if let capture { await Self.takeInLocked(capture) } }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active, captureFailed { Task { await openCapture() } }
                    // Before the phone can lock: the film, the location switch and the Camera Control's choices, for the locked camera.
                    if phase != .active, let film = capture?.roll?.stockID { Task { try? await CaptureIntent.updateAppContext(.init(film: film, places: Preferences.location, controls: Preferences.buttonControls.map(\.rawValue))) } }
                }
        } else {
            Text("This device cannot draw the viewfinder.")
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black)
        }
    }

    /// The photographs taken on the locked phone, now and as more arrive. A folder goes only once everything in it is on the roll.
    @MainActor private static func takeInLocked(_ capture: CaptureModel) async {
        let manager = LockedCameraCaptureManager.shared
        for await update in manager.sessionContentUpdates {
            let folders: [URL] = switch update {
            case .initial(let urls): urls
            case .added(let url): [url]
            default: []
            }
            for folder in folders where await capture.takeIn(folder) { try? await manager.invalidateSessionContent(at: folder) }
        }
    }

    /// Opens the store and starts capture, once at a time; a failure is shown by the lens and tried again on the next activation.
    @MainActor private func openCapture() async {
        guard !opening, capture == nil else { return }
        opening = true
        defer { opening = false }
        do {
            guard let made = try await Self.makeCapture(source) else { return }   // nil: cancelled while waiting
            await made.start()
            // Developed pictures are a cache: iOS may clear them, and they are made again from the negatives.
            let images = FrameImages(developer: made.darkroom.developer, store: made.darkroom.store,
                                     cacheFolder: URL.cachesDirectory.appendingPathComponent("Frames", isDirectory: true),
                                     matteMaker: made.darkroom.matteMaker)
            gallery = (GalleryModel(darkroom: made.darkroom, images: images), images)
            capture = made
            captureFailed = false
        } catch {
            Self.log.error("the store could not be opened: \(error, privacy: .public)")
            captureFailed = true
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
    /// DEBUG with the synthetic feed: a temporary store and an in-memory library (the system one with LAT2_PHOTOS=system).
    /// Nil if the wait was cancelled; throws if the store or the GPU cannot be opened.
    @MainActor private static func makeCapture(_ source: FrameSource) async throws -> CaptureModel? {
        guard let camera = source as? StillCamera else { return nil }
        // Subscribed before the check, so an unlock between the two is not missed.
        let unlocked = NotificationCenter.default.notifications(named: UIApplication.protectedDataDidBecomeAvailableNotification)
        if !UIApplication.shared.isProtectedDataAvailable {
            for await _ in unlocked where UIApplication.shared.isProtectedDataAvailable { break }
        }
        guard !Task.isCancelled else { return nil }
        #if DEBUG
        let synthetic = source is SyntheticFeed
        // LAT2_PHOTOS=system: the synthetic feed writes to the simulator's own Photos, for the end-to-end check.
        let memory = synthetic && ProcessInfo.processInfo.environment["LAT2_PHOTOS"] != "system"
        let library: PhotoLibrary = memory ? MemoryPhotoLibrary() : SystemPhotoLibrary()
        #else
        let synthetic = false
        let library: PhotoLibrary = SystemPhotoLibrary()
        #endif
        let root = (synthetic ? URL.temporaryDirectory : URL.applicationSupportDirectory).appendingPathComponent("Negatives", isDirectory: true)
        return CaptureModel(camera: camera, darkroom: try Darkroom(root: root, library: library),
                            freeSpace: { [root] in
                                // shortcut: an unreadable figure does not refuse the shot; a full disk still fails the store's write.
                                (try? root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
                                    .volumeAvailableCapacityForImportantUsage ?? .max
                            })
    }

    private static func makeRenderer() -> ViewfinderRenderer? {
        let renderer: ViewfinderRenderer
        do {
            renderer = try ViewfinderRenderer(gpu: GPU.shared())
        } catch {
            Logger(subsystem: "com.latitude.cam.two", category: "viewfinder").error("viewfinder could not be made: \(error, privacy: .public)")
            return nil
        }
        // Neutral and without grain until capture is open; the camera screen then sets the roll's film (CaptureModel.liveRecipe).
        var live = Recipe.neutral
        live.film.grain = 0
        renderer.recipe = live
        return renderer
    }
}
