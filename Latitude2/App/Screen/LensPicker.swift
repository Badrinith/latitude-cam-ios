import LatitudeKit
import SwiftUI

/// The lens key, one of the camera's glass tool buttons: it shows the lens in use ("0.5", "1×", "3×", a glyph for the front camera).
/// A tap steps through the back lenses; a long press offers every lens, the front camera with them. Lit amber away from the wide.
/// VoiceOver: "Lens", the lens as its value, adjustable by swiping up and down through every lens.
struct LensPicker: View {
    let camera: LensCamera?
    var onPress: () -> Void = {}
    @State private var shown: Lens?     // the camera is not observable: what it was last told, once told

    /// The slot under the gallery key in the tool column; where the hand swap takes that slot (wide, quarter dial), the next one along.
    /// Two points larger each way, for a 48 pt touch around the 44 pt key.
    static func slot(in layout: CameraLayout) -> CGRect {
        let t = layout.tools
        let rect = layout.swap == nil ? t[3] : t[0].offsetBy(dx: t[0].minX - t[1].minX, dy: t[0].minY - t[1].minY)
        return rect.insetBy(dx: -2, dy: -2)
    }

    var body: some View {
        if let camera, camera.lenses.count > 1 {
            let lens = shown ?? camera.lens
            let all = Lens.sorted(camera.lenses)
            let lit = lens.map { $0.front || $0.zoom != 1 } ?? false
            Button { choose(Lens.nextBack(after: lens, in: all), on: camera) } label: {
                face(lens).foregroundStyle(lit ? Color.onAmber : .white).upright()
            }
            .buttonStyle(Keycap(lit: lit, onPress: onPress))
            .frame(width: 48, height: 48)
            // The ring outside the 44 pt key takes the tap too.
            .background { Color.clear.contentShape(.rect).onTapGesture { onPress(); choose(Lens.nextBack(after: lens, in: all), on: camera) } }
            .contextMenu {
                ForEach(all, id: \.id) { l in
                    Button { choose(l, on: camera) } label: {
                        if l == lens { Label(l.spoken, systemImage: "checkmark") } else { Text(l.spoken) }
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Lens")
            .accessibilityValue(lens?.spoken ?? "")
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Steps through the back lenses. Swipe up or down for every lens, the front camera too.")
            .accessibilityAction { choose(Lens.nextBack(after: lens, in: all), on: camera) }
            .accessibilityAdjustableAction { direction in
                let at = lens.flatMap { all.firstIndex(of: $0) } ?? 0
                let next = direction == .increment ? min(at + 1, all.count - 1) : max(at - 1, 0)
                choose(all[next], on: camera)
            }
        }
    }

    @ViewBuilder private func face(_ lens: Lens?) -> some View {
        if lens?.front == true {
            Image(systemName: "person.crop.circle").font(.system(size: 18, weight: .semibold))
        } else {
            Text(lens?.label ?? "1×").font(.system(size: 13, weight: .bold, design: .monospaced)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private func choose(_ lens: Lens?, on camera: LensCamera) {
        guard let lens else { return }
        camera.choose(lens)
        shown = camera.lens
    }
}
