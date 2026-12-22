import LatitudeKit
import SwiftUI
import simd

/// A gradient's or an oval's handles, in points on the canvas; the shape itself is kept as two points of the upright source.
enum ShapeMath {
    static let reach: CGFloat = 34
    enum Handle: Equatable { case first, second, across, whole }

    /// The handles, nearest the finger first when they lie together: a gradient's two ends; an oval's right and lower edge; then the whole.
    static func handles(_ m: Mask) -> [(Handle, SIMD2<Double>)] {
        let s = m.shape
        return m.kind == .radial
            ? [(.first, SIMD2(s.x + s.z, s.y)), (.across, SIMD2(s.x, s.y + s.w)), (.whole, SIMD2(s.x, s.y))]
            : [(.first, SIMD2(s.x, s.y)), (.second, SIMD2(s.z, s.w)), (.whole, SIMD2((s.x + s.z) / 2, (s.y + s.w) / 2))]
    }

    /// `m`'s shape with `h` put at `p`, or for the whole moved by `by`; both in source units.
    static func moved(_ m: Mask, _ h: Handle, to p: SIMD2<Double>, by d: SIMD2<Double>) -> SIMD4<Double> {
        var s = m.shape
        switch (h, m.kind == .radial) {
        case (.first, true): s.z = max(0.02, abs(p.x - s.x))
        case (.across, _): s.w = max(0.02, abs(p.y - s.y))
        case (.first, false): s.x = p.x; s.y = p.y
        case (.second, _): s.z = p.x; s.w = p.y
        case (.whole, true): s.x += d.x; s.y += d.y
        case (.whole, false): s += SIMD4(d.x, d.y, d.x, d.y)
        }
        return s
    }
}

/// Draws a gradient or an oval over the photo and moves it by a finger: a handle, or the whole of it from anywhere else.
struct ShapePad: View {
    let model: EditorModel
    let id: UUID
    let fullSize: CGSize
    @State private var drag: (handle: ShapeMath.Handle, from: Mask)?
    @GestureState private var touching = false
    @Environment(\.feel) private var feel

    private var mask: Mask? { model.recipe.masks.first { $0.id == id } }

    var body: some View {
        GeometryReader { g in
            if let m = mask {
                let at = { (p: SIMD2<Double>) in RetouchMath.canvasPoint(p, in: g.size, crop: model.recipe.crop, fullSize: fullSize) ?? .zero }
                ZStack {
                    outline(m, at).stroke(.white, style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                    ForEach(Array(ShapeMath.handles(m).enumerated()), id: \.offset) { _, h in
                        Circle().fill(h.0 == .whole ? Color.accent : .white).frame(width: 14, height: 14)
                            .scaleEffect(drag?.handle == h.0 ? 1.5 : 1).animation(Liquid.key, value: drag?.handle)
                            .position(at(h.1))
                    }
                }
                .shadow(color: .black.opacity(0.6), radius: 3)
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 2)
                    .updating($touching) { _, t, _ in t = true }
                    .onChanged { v in pull(v, g.size, at) }
                    .onEnded { _ in end() })
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(AreaWords.title(model.recipe, id) + " on the photo")
                .accessibilityAdjustableAction { d in nudge(m, d == .increment ? 1.1 : 1 / 1.1) }
                .accessibilityHint("Swipe up or down to change its size.")
                .accessibilityAction(named: "Move right") { nudge(m, 1, 0.05, 0) }
                .accessibilityAction(named: "Move left") { nudge(m, 1, -0.05, 0) }
                .accessibilityAction(named: "Move down") { nudge(m, 1, 0, 0.05) }
                .accessibilityAction(named: "Move up") { nudge(m, 1, 0, -0.05) }
            }
        }
        .onChange(of: touching) { _, t in if !t { end() } }
        .onDisappear(perform: end)
    }

    private func pull(_ v: DragGesture.Value, _ size: CGSize, _ at: (SIMD2<Double>) -> CGPoint) {
        guard let m = drag?.from ?? mask else { return }
        if drag == nil {
            let near = ShapeMath.handles(m).map { ($0.0, hypot(at($0.1).x - v.startLocation.x, at($0.1).y - v.startLocation.y)) }.min { $0.1 < $1.1 }
            drag = (near.map { $0.1 <= ShapeMath.reach ? $0.0 : .whole } ?? .whole, m)
            feel(.lockBump); model.beginGesture()
        }
        let crop = model.recipe.crop
        guard let d = drag, model.gesturing,
              let a = BrushMath.point(v.startLocation, in: size, crop: crop, fullSize: fullSize), let b = BrushMath.point(v.location, in: size, crop: crop, fullSize: fullSize) else { return }
        model.change { $0[mask: id].shape = ShapeMath.moved(m, d.handle, to: b, by: b - a) }
    }

    private func end() { if drag != nil { drag = nil; model.endGesture() } }

    /// VoiceOver: larger or smaller about its middle, or moved a twentieth of the photo.
    private func nudge(_ m: Mask, _ k: Double, _ dx: Double = 0, _ dy: Double = 0) {
        var s = m.shape
        if m.kind == .radial { s.z *= k; s.w *= k; s.x += dx; s.y += dy } else {
            let c = SIMD2((s.x + s.z) / 2, (s.y + s.w) / 2), h = SIMD2(s.z - s.x, s.w - s.y) / 2 * k, d = SIMD2(dx, dy)
            s = SIMD4(lowHalf: c - h + d, highHalf: c + h + d)
        }
        model.change { $0[mask: id].shape = s }
    }

    private func outline(_ m: Mask, _ at: (SIMD2<Double>) -> CGPoint) -> Path {
        let s = m.shape
        var p = Path()
        if m.kind == .radial {
            p.addLines((0...64).map { i in let a = Double(i) / 32 * .pi; return at(SIMD2(s.x + s.z * cos(a), s.y + s.w * sin(a))) })
        } else {
            let a = at(SIMD2(s.x, s.y)), b = at(SIMD2(s.z, s.w)), n = max(1, hypot(b.x - a.x, b.y - a.y)), side = CGPoint(x: -(b.y - a.y) / n * 60, y: (b.x - a.x) / n * 60)
            for q in [a, b] { p.move(to: CGPoint(x: q.x - side.x, y: q.y - side.y)); p.addLine(to: CGPoint(x: q.x + side.x, y: q.y + side.y)) }
            p.move(to: a); p.addLine(to: b)
        }
        return p
    }
}
