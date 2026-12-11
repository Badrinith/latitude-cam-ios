import LatitudeKit
import SwiftUI

/// The lens key, one of the camera's glass tool buttons: it shows the lens in use ("0.5", "1×", "3×", a glyph for the front camera).
/// A tap steps through the back lenses; a long press offers every lens, the front camera with them. Lit amber away from the wide.
/// VoiceOver: "Lens", the lens as its value, adjustable by swiping up and down through every lens.
struct LensPicker: View {
    let camera: LensCamera?
    var onChoose: () -> Void = {}      // after a lens is chosen, so the Camera Control follows it
    var row = false                     // the upright lens band: every back lens at once, one tap to any of them
    var onPress: () -> Void = {}
    @State private var shown: Lens?     // the camera is not observable: what it was last told, once told


    var body: some View {
        if row, let camera, camera.lenses.filter({ !$0.front }).count > 1 {
            lensRow(camera)
        } else if let camera, camera.lenses.count > 1 {
            let lens = shown ?? camera.lens
            let all = Lens.sorted(camera.lenses)
            let lit = lens.map { $0.front || $0.zoom != 1 } ?? false
            Button { choose(Lens.nextBack(after: lens, in: all), on: camera) } label: {
                face(lens).foregroundStyle(lit ? Color.onAmber : .white).upright()
            }
            .buttonStyle(Keycap(lit: lit, size: CameraLayout.toolSide, onPress: onPress))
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

    /// The back lenses as one row of choices in a glass capsule, as in Apple's Camera: "0.5", "1", "2", "4", "8"; the lens in use
    /// is an amber disc with its "×". The front camera is the camera switch's.
    private func lensRow(_ camera: LensCamera) -> some View {
        let back = Lens.sorted(camera.lenses).filter { !$0.front }
        let lens = shown ?? camera.lens
        return HStack(spacing: 2) {
            ForEach(back, id: \.id) { l in
                let on = l == lens
                Button { onPress(); choose(l, on: camera) } label: {
                    Text(on ? l.label : l.number).font(.system(size: on ? 14 : 13, weight: .bold, design: .monospaced))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(on ? Color.onAmber : .white)
                        .frame(width: 40, height: 40)
                        .background { if on { Circle().fill(Color.amber) } }
                        .contentShape(.circle)
                        .upright()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l.spoken)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.horizontal, 4)
        .frame(height: CameraLayout.toolSide)
        .instrumentGlass(in: .capsule, interactive: false, lit: false)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Lens")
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
        onChoose()
    }
}
