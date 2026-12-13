import LatitudeKit
import SwiftUI

/// The lens key, one of the camera's glass tool buttons: it shows the lens in use ("0.5", "1×", "3×", a glyph for the front camera).
/// A tap steps through the back lenses; a long press offers every lens, the front camera with them. Lit amber away from the wide.
/// VoiceOver: "Lens", the lens as its value, adjustable by swiping up and down through every lens.
struct LensPicker: View {
    let camera: LensCamera?
    var onChoose: () -> Void = {}      // after a lens is chosen, so the Camera Control follows it
    var row = false                     // upright, on a tall phone: the lens wheel, one focal length at a time
    var turns = 0                       // a lens chosen elsewhere (the camera switch, the Camera Control): read it again
    var onStep: () -> Void = {}         // each detent the wheel passes: a haptic tick
    var open = CGSize(width: 176, height: 60)   // the wheel opened out, from the layout: clear of the dial's ring
    var lift: CGFloat = 0               // how far its centre rises above the slot's when open
    @State private var drag: CGFloat = 0          // the wheel's give under the finger between detents
    @State private var dragging = false
    @State private var stepped = 0                // detents passed in this drag
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var onPress: () -> Void = {}
    @State private var shown: Lens?     // the camera is not observable: what it was last told, once told


    var body: some View {
        content.onChange(of: turns) { shown = camera?.lens }
    }

    @ViewBuilder private var content: some View {
        if row, let camera, camera.lenses.count > 1 {
            lensWheel(camera)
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

    /// The lens wheel: one focal length at a time ("1×"), amber, on a knurled glass band. A sideways drag turns it: the knurl runs
    /// under the finger and each 36 pt passes a detent (a haptic tick) to the next lens, dragging left to the longer ones. The front
    /// camera (the camera-switch mark) is the first stop, before the ultra wide. Neighbours fade in while the finger is down and
    /// out slowly after. A tap steps to the next stop, round.
    private func lensWheel(_ camera: LensCamera) -> some View {
        let all = Lens.sorted(camera.lenses), back = all.filter(\.front) + all.filter { !$0.front }   // the front, then the back by zoom
        let lens = shown ?? camera.lens
        let at = lens.flatMap { back.firstIndex(of: $0) } ?? back.firstIndex { $0.zoom == 1 } ?? 0
        return ZStack {
            ForEach(Array(back.enumerated()), id: \.element.id) { i, l in
                let d = i - at
                Group {
                    if l.front { Image(systemName: "arrow.triangle.2.circlepath.camera").font(.system(size: d == 0 ? (dragging ? 22 : 18) : 15, weight: .semibold)) }
                    else { Text(d == 0 ? l.label : l.number).font(.system(size: d == 0 ? (dragging ? 20 : 16) : 15, weight: .bold, design: .monospaced)).monospacedDigit() }
                }
                    .foregroundStyle(d == 0 ? Color.amber : .white)
                    .opacity(d == 0 ? 1 : abs(d) == 1 && dragging ? 0.5 : 0)
                    .offset(x: CGFloat(d) * (dragging ? min(52, open.width / 2 - 26) : 44) + drag)   // neighbours inside a narrowed wheel
                    .upright()
                    .accessibilityHidden(true)
            }
        }
        // Under a finger (a turn or a tap) it opens out leftward (176 × 60 on a Pro Max), its neighbours in view, lifted over the
        // picture as far as the layout says so it never covers the dial, and closes again after.
        .frame(minWidth: dragging ? open.width : 0, maxWidth: dragging ? open.width : .infinity, minHeight: dragging ? open.height : 0, maxHeight: dragging ? open.height : .infinity)
        .background { knurl(phase: CGFloat(at) * -44 + drag).padding(.horizontal, 6).padding(.vertical, 3) }
        .clipShape(.capsule)
        .contentShape(.capsule)
        .instrumentGlass(in: .capsule, interactive: false, lit: false)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: at)
        .animation(reduceMotion ? nil : .easeInOut(duration: dragging ? 0.25 : 0.8), value: dragging)
        .offset(y: dragging ? -lift : 0)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .trailing)   // keeps the slot's size; the opened wheel overflows leftward
        .onTapGesture {
            onPress(); choose(back[(at + 1) % back.count], on: camera)
            dragging = true
            Task { try? await Task.sleep(for: .seconds(1.2)); if stepped == 0, drag == 0 { dragging = false } }
        }
        .gesture(DragGesture(minimumDistance: 6)
            .onChanged { g in
                dragging = true
                let steps = Int((-g.translation.width / 36).rounded(.towardZero)) - stepped
                guard steps != 0 else { drag = (g.translation.width + CGFloat(stepped) * 36) * 0.4; return }
                let to = min(max(at + steps.signum(), 0), back.count - 1)
                stepped += steps.signum()
                if to != at { onStep(); choose(back[to], on: camera) }
                drag = 0
            }
            .onEnded { _ in stepped = 0; drag = 0; dragging = false })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Lens")
        .accessibilityValue(lens?.spoken ?? "")
        .accessibilityHint("Swipe up or down for the other lenses and the front camera.")
        .accessibilityAdjustableAction { direction in
            let next = direction == .increment ? min(at + 1, back.count - 1) : max(at - 1, 0)
            if next != at { onStep(); choose(back[next], on: camera) }
        }
    }

    /// The wheel's knurl: fine ridges at a 3.5 pt pitch along its top and bottom edges, running with the turn, faded out at the ends
    /// as if curving away round a drum. Clear of the middle, where the focal length is read.
    private func knurl(phase: CGFloat) -> some View {
        Canvas { context, size in
            let pitch: CGFloat = 3.5, band: CGFloat = 9
            let shift = phase.truncatingRemainder(dividingBy: pitch)
            var x = shift - pitch
            while x < size.width + pitch {
                for y in [0, size.height - band] {
                    context.fill(Path(CGRect(x: x, y: y, width: 1.2, height: band)), with: .color(.white.opacity(0.22)))
                    context.fill(Path(CGRect(x: x + 1.2, y: y, width: 0.8, height: band)), with: .color(.black.opacity(0.35)))
                }
                x += pitch
            }
        }
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.25),
                                     .init(color: .black, location: 0.75), .init(color: .clear, location: 1)],
                             startPoint: .leading, endPoint: .trailing))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func face(_ lens: Lens?) -> some View {
        if lens?.front == true {
            Image(systemName: "arrow.triangle.2.circlepath.camera").font(.system(size: 18, weight: .semibold))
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
