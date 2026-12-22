import SwiftUI
import WidgetKit

@main
struct CaptureWidgets: WidgetBundle {
    var body: some Widget { CaptureButton() }
}

/// The button for the Lock Screen, Control Center and the Action button.
struct CaptureButton: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.latitude.cam.two.capture") {
            ControlWidgetButton(action: CaptureIntent()) { Label("Film-Prograph", systemImage: "camera.aperture") }
        }
        .displayName("Film-Prograph")
        .description("Opens the camera.")
    }
}
