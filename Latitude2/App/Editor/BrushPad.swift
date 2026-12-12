import LatitudeKit
import SwiftUI
import simd

/// From a touch on the canvas to a point of a brush stroke (builder's call 6).
enum BrushMath {
    static let maxPoints = 4096

    /// `canvas`, a point on the uncropped picture drawn at `picture`'s size, as a normalised pre-crop source position.
    /// Off the picture (a straightened corner) it is still returned: the raster clips it.
    static func point(_ canvas: CGPoint, in picture: CGSize, crop: Crop, fullSize: CGSize) -> SIMD2<Double>? {
        guard picture.width > 0, picture.height > 0, fullSize.width > 0, fullSize.height > 0 else { return nil }
        let g = CropGeometry(crop: crop, fullSize: fullSize).uncropped(), out = g.outputSize
        let s = g.source(ofOutput: CGPoint(x: canvas.x / picture.width * out.width, y: canvas.y / picture.height * out.height))
        let p = SIMD2(Double(s.x / fullSize.width), Double(s.y / fullSize.height))
        return p.x.isFinite && p.y.isFinite ? p : nil
    }

    /// `s` with `p` appended; nil when `p` is nearer the last point than the raster's dab spacing (in long-edge units, so
    /// flow builds up the same whatever the touch rate), or the stroke is full. `fullSize` gives the picture's shape.
    static func adding(_ p: SIMD2<Double>, to s: BrushStroke, fullSize: CGSize = CGSize(width: 1, height: 1)) -> BrushStroke? {
        guard s.points.count / 2 < maxPoints else { return nil }
        if s.points.count >= 2 {
            let w = Double(fullSize.width), h = Double(fullSize.height), long = max(w, h)
            let d = (p - SIMD2(s.points[s.points.count - 2], s.points[s.points.count - 1])) * SIMD2(w / long, h / long)
            guard simd_length(d) >= s.radius * MaskRaster.dabSpacing else { return nil }
        }
        var s = s
        s.points += [p.x, p.y]
        return s
    }
}

/// One touch's stroke on a brush mask: the first point begins a gesture and a stroke, later points extend it, and `lift`
/// ends the gesture, so a stroke is one undo step and the next touch starts a new one.
struct BrushStroking {
    private(set) var painting = false

    @MainActor mutating func touch(_ p: SIMD2<Double>, mask id: UUID, brush: BrushSettings, fullSize: CGSize, model: EditorModel) {
        guard model.recipe.masks.contains(where: { $0.id == id }) else { return }
        if !painting {
            painting = true
            model.beginGesture()
            let s = BrushStroke(points: [p.x, p.y], radius: brush.radius, feather: brush.feather, flow: brush.flow, erase: brush.erase)
            model.change { $0[mask: id].strokes.append(s) }
        } else if model.gesturing, let last = model.recipe[mask: id].strokes.last,
                  let s = BrushMath.adding(p, to: last, fullSize: fullSize) {
            // An undo mid-stroke ends the gesture: the rest of that touch paints nothing rather than one step per point.
            model.change { r in let n = r[mask: id].strokes.count; r[mask: id].strokes[n - 1] = s }
        }
    }

    @MainActor mutating func lift(_ model: EditorModel) {
        guard painting else { return }
        painting = false
        model.endGesture()
    }
}

/// A clear pad over the picture that paints the chosen brush mask. One stroke, from touch-down to lift, is one undo step.
struct BrushPad: View {
    let model: EditorModel
    let id: UUID
    let brush: BrushSettings
    let fullSize: CGSize
    @State private var stroking = BrushStroking()
    /// Resets on cancel as well as on lift (a call, Control Center), which `onEnded` does not see.
    @GestureState private var touching = false

    var body: some View {
        GeometryReader { g in
            Color.clear.contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .updating($touching) { _, t, _ in t = true }
                    .onChanged { v in
                        guard let p = BrushMath.point(v.location, in: g.size, crop: model.recipe.crop, fullSize: fullSize) else { return }
                        stroking.touch(p, mask: id, brush: brush, fullSize: fullSize, model: model)
                    }
                    // A touch-down and lift inside one screen update may never flip `touching`: lift here too (lifting is idempotent).
                    .onEnded { _ in stroking.lift(model) })
        }
        .onChange(of: touching) { _, t in if !t { stroking.lift(model) } }
        .onDisappear { stroking.lift(model) }
        .accessibilityHidden(true)       // not offered under VoiceOver: the canvas's hint says so
    }
}
