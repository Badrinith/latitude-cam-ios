import LatitudeKit
import SwiftUI

extension CameraDesign {
    /// Settings and Pro in every design, where Classic's top bar has them on an upright phone: 52 pt keys level with the safe area's
    /// top, settings 12 pt in at the left and Pro 12 pt in at the right, for either hand.
    static func keys(size: CGSize, safe: Insets) -> (settings: CGRect, pro: CGRect) {
        let side = CameraLayout.toolSide
        return (CGRect(x: safe.left + 12, y: safe.top, width: side, height: side),
                CGRect(x: size.width - safe.right - 12 - side, y: safe.top, width: side, height: side))
    }
}

/// The settings key, the same in every design: a 52 pt glass keycap with the gear.
struct SettingsKey: View {
    var press: () -> Void = {}
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "gearshape").font(.system(size: 22, weight: .semibold)).foregroundStyle(.white)
                .dynamicTypeSize(...DynamicTypeSize.large).upright()
        }
        .buttonStyle(Keycap(size: CameraLayout.toolSide, onPress: press))
        .accessibilityLabel("Settings")
        .accessibilityShowsLargeContentViewer { Label("Settings", systemImage: "gearshape") }
    }
}

/// The Pro key, the same in every design: a 52 pt glass keycap reading PRO, lit amber while the manual controls are on.
struct ProKey: View {
    let on: Bool
    var press: () -> Void = {}
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            Text("PRO").font(.system(size: 14, weight: .bold, design: .monospaced)).tracking(0.4)
                .foregroundStyle(on ? Color.onAmber : .white)
                .lineLimit(1).minimumScaleFactor(0.6)
                .dynamicTypeSize(...DynamicTypeSize.large)    // a fixed 52 pt cap: the large content viewer has the word
                .upright()
        }
        .buttonStyle(Keycap(lit: on, size: CameraLayout.toolSide, onPress: press))
        .accessibilityLabel("Pro controls")
        .accessibilityValue(on ? "on" : "off, automatic")
        .accessibilityHint("Shows the manual controls. Off, the camera sets exposure, focus and white balance itself.")
        .accessibilityShowsLargeContentViewer { Text("PRO") }
    }
}
