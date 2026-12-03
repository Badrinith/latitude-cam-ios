import AVFoundation
import LatitudeKit
import os
import SwiftUI

@main
struct Latitude2App: App {
    @State private var source: FrameSource = Self.makeSource()
    @State private var renderer: ViewfinderRenderer? = Self.makeRenderer()

    var body: some Scene {
        WindowGroup {
            if let renderer {
                CameraScreen(source: source, renderer: renderer)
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
