import LatitudeKit
import SwiftUI
import simd

/// Where the spots are on the canvas, and which circle a touch is on (builder's call 10).
enum RetouchMath {
    enum Part { case destination, source }

    /// The smallest radius a circle answers a touch within, in points.
    static let hitRadius = 22.0

    /// A normalised pre-crop source position as a point on the canvas (the uncropped picture drawn at `picture`'s size): `BrushMath.point` inverted.
    static func canvasPoint(_ p: SIMD2<Double>, in picture: CGSize, crop: Crop, fullSize: CGSize) -> CGPoint? {
        guard picture.width > 0, picture.height > 0, fullSize.width > 0, fullSize.height > 0 else { return nil }
        let g = CropGeometry(crop: crop, fullSize: fullSize).uncropped(), out = g.outputSize
        let o = g.output(ofSource: CGPoint(x: p.x * Double(fullSize.width), y: p.y * Double(fullSize.height)))
        let c = CGPoint(x: o.x / out.width * picture.width, y: o.y / out.height * picture.height)
        return c.x.isFinite && c.y.isFinite ? c : nil
    }

    /// A spot's disc as drawn: its radius in points.
    static func radius(of spot: RetouchSpot, in picture: CGSize, crop: Crop, fullSize: CGSize) -> Double {
        let out = CropGeometry(crop: crop, fullSize: fullSize).uncropped().outputSize
        return spot.radius * Double(max(fullSize.width, fullSize.height)) * Double(picture.width / max(out.width, 1))
    }

    /// `part` of `spot` moved `steps` radii across the canvas (x right, y down, in points), as a normalised pre-crop position; nil without a picture.
    static func moved(_ spot: RetouchSpot, _ part: Part, by steps: CGVector, in picture: CGSize, crop: Crop, fullSize: CGSize) -> SIMD2<Double>? {
        guard let c = canvasPoint(part == .source ? SIMD2(spot.sx, spot.sy) : SIMD2(spot.x, spot.y), in: picture, crop: crop, fullSize: fullSize) else { return nil }
        let r = CGFloat(radius(of: spot, in: picture, crop: crop, fullSize: fullSize))
        return BrushMath.point(CGPoint(x: c.x + steps.dx * r, y: c.y + steps.dy * r), in: picture, crop: crop, fullSize: fullSize)
    }

    /// The circle nearest `canvas` within its reach (at least `hitRadius`, or the disc's own radius). Of equal distances the later spot
    /// wins, and a spot's destination beats its source.
    static func hit(_ canvas: CGPoint, spots: [RetouchSpot], in picture: CGSize, crop: Crop, fullSize: CGSize) -> (id: UUID, part: Part)? {
        var best: (id: UUID, part: Part, d: Double)?
        for s in spots {
            let reach = max(hitRadius, radius(of: s, in: picture, crop: crop, fullSize: fullSize))
            for (part, p) in [(Part.source, SIMD2(s.sx, s.sy)), (.destination, SIMD2(s.x, s.y))] {
                guard let c = canvasPoint(p, in: picture, crop: crop, fullSize: fullSize) else { continue }
                let d = Double(hypot(c.x - canvas.x, c.y - canvas.y))
                if d <= reach, d <= (best?.d ?? .infinity) { best = (s.id, part, d) }
            }
        }
        return best.map { ($0.id, $0.part) }
    }
}

/// What a touch on the pad needs to know.
struct RetouchPadContext {
    var picture: CGSize
    var fullSize: CGSize
    var settings: RetouchSettings
    /// The picture as luminance for the source finder, or nil while it is not ready: the spot then takes the editor's own fallback source.
    var luma: LumaImage?
}

/// One touch on the pad: a short touch is a tap (adds a spot on empty picture, selects one it is on); a touch that starts on a circle and
/// moves drags it, as one undo step; a touch that starts on empty picture and moves does nothing.
struct RetouchTouching {
    static let tapSlop = 6.0

    private enum Phase {
        case idle
        case pressing(start: CGPoint, on: (id: UUID, part: RetouchMath.Part)?)
        case dragging(start: CGPoint, id: UUID, part: RetouchMath.Part, grab: CGSize)
        case ignoring(start: CGPoint)
    }
    private var phase = Phase.idle

    private var start: CGPoint? {
        switch phase {
        case .idle: nil
        case .pressing(let s, _), .dragging(let s, _, _, _), .ignoring(let s): s
        }
    }

    /// `p` is where the finger is, `from` where this touch began (it tells one touch from the next).
    @MainActor mutating func touch(_ p: CGPoint, from: CGPoint, _ c: RetouchPadContext, model: EditorModel) {
        if let s = start, s != from { cancel(model: model) }
        let crop = model.recipe.crop
        if case .idle = phase {
            phase = .pressing(start: from, on: RetouchMath.hit(from, spots: model.recipe.spots, in: c.picture, crop: crop, fullSize: c.fullSize))
        }
        if case .pressing(let s, let on) = phase, hypot(p.x - s.x, p.y - s.y) > Self.tapSlop {
            guard let on, let spot = model.recipe.spots.first(where: { $0.id == on.id }),
                  let at = RetouchMath.canvasPoint(on.part == .source ? SIMD2(spot.sx, spot.sy) : SIMD2(spot.x, spot.y), in: c.picture, crop: crop, fullSize: c.fullSize)
            else { phase = .ignoring(start: s); return }
            model.beginGesture()
            model.selectedSpotID = on.id
            phase = .dragging(start: s, id: on.id, part: on.part, grab: CGSize(width: at.x - s.x, height: at.y - s.y))
        }
        // An undo mid-drag ends the gesture: the rest of that touch moves nothing rather than one step per point.
        if case .dragging(_, let id, let part, let grab) = phase, model.gesturing,
           let q = BrushMath.point(CGPoint(x: p.x + grab.width, y: p.y + grab.height), in: c.picture, crop: crop, fullSize: c.fullSize) {
            model.setSpot(id) { if part == .source { $0.sx = q.x; $0.sy = q.y } else { $0.x = q.x; $0.y = q.y } }
        }
    }

    /// The finger lifted: a tap acts now, a drag ends. Idempotent.
    @MainActor mutating func lift(_ c: RetouchPadContext, model: EditorModel) {
        defer { phase = .idle }
        switch phase {
        case .pressing(let s, let on):
            if let on { model.selectedSpotID = on.id; return }
            guard let p = BrushMath.point(s, in: c.picture, crop: model.recipe.crop, fullSize: c.fullSize),
                  (0.0...1).contains(p.x), (0.0...1).contains(p.y) else { return }      // a straightened corner has no picture under it
            model.addSpot(at: p, radius: c.settings.radius, opacity: c.settings.opacity, kind: c.settings.kind, luma: c.luma, aspect: Double(c.fullSize.width / c.fullSize.height))
        case .dragging: model.endGesture()
        case .idle, .ignoring: break
        }
    }

    /// The system took the touch: no tap, and an open drag ends.
    @MainActor mutating func cancel(model: EditorModel) {
        if case .dragging = phase { model.endGesture() }
        phase = .idle
    }
}

/// A clear pad over the picture while Retouch is open, with the spots drawn on it. Each spot is also an accessibility element.
struct RetouchPad: View {
    let model: EditorModel
    @Binding var settings: RetouchSettings
    let fullSize: CGSize
    let luma: LumaImage?
    @State private var touching = RetouchTouching()
    /// Resets on cancel as well as on lift, which `onEnded` does not see.
    @GestureState private var down = false

    var body: some View {
        GeometryReader { g in
            let c = RetouchPadContext(picture: g.size, fullSize: fullSize, settings: settings, luma: luma)
            let crop = model.recipe.crop, spots = model.recipe.spots
            ZStack(alignment: .topLeading) {
                Color.clear.contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .updating($down) { _, t, _ in t = true }
                        .onChanged { v in touching.touch(v.location, from: v.startLocation, c, model: model) }
                        .onEnded { v in touching.touch(v.location, from: v.startLocation, c, model: model); touching.lift(c, model: model) })
                    .accessibilityHidden(true)
                // The element VoiceOver sees is its own layer, so its action is not tangled with the touch gesture.
                Color.clear.allowsHitTesting(false)
                    .accessibilityElement()
                    .accessibilityLabel("Picture")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint("Double tap to \(settings.kind == .clone ? "clone" : "heal") a spot in the middle of the picture.")
                    // VoiceOver cannot aim a touch: its default action adds a spot at the centre, selected, so the spot's own actions can move, switch or delete it.
                    .accessibilityAction {
                        guard let p = BrushMath.point(CGPoint(x: g.size.width / 2, y: g.size.height / 2), in: g.size, crop: crop, fullSize: fullSize) else { return }
                        model.addSpot(at: SIMD2(min(max(p.x, 0), 1), min(max(p.y, 0), 1)), radius: settings.radius, opacity: settings.opacity, kind: settings.kind, luma: luma,
                                      aspect: Double(fullSize.width / fullSize.height))
                    }
                Canvas { ctx, _ in
                    for s in spots { draw(s, selected: s.id == model.selectedSpotID, crop: crop, size: g.size, in: &ctx) }
                }
                .allowsHitTesting(false).accessibilityHidden(true)
                ForEach(Array(spots.enumerated()), id: \.element.id) { i, s in
                    if let at = RetouchMath.canvasPoint(SIMD2(s.x, s.y), in: g.size, crop: crop, fullSize: fullSize) {
                        Color.clear.frame(width: 44, height: 44)
                            .position(at)
                            .allowsHitTesting(false)
                            .accessibilityElement()
                            .accessibilityLabel("\(s.kind == .heal ? "Heal" : "Clone") spot \(i + 1) of \(spots.count)")
                            .accessibilityAddTraits(s.id == model.selectedSpotID ? [.isButton, .isSelected] : .isButton)
                            .accessibilityAction { model.selectedSpotID = s.id }
                            // VoiceOver lists custom actions last first.
                            .modifier(MoveActions { part, steps in move(s.id, part, steps, g.size) })
                            .accessibilityAction(named: s.kind == .heal ? "Switch to clone" : "Switch to heal") {
                                model.endGesture(); model.setSpot(s.id) { $0.kind = $0.kind == .heal ? .clone : .heal }
                            }
                            .accessibilityAction(named: "Delete") { model.deleteSpot(s.id) }
                            .accessibilityAction(named: "Select") { model.selectedSpotID = s.id }
                    }
                }
            }
        }
        .onChange(of: down) { _, d in if !d { touching.cancel(model: model) } }
        .onDisappear { touching.cancel(model: model) }
    }

    /// One undo step: a circle of the spot moved a radius across the picture as seen, so up is up on screen however the picture is turned. The selection stays.
    private func move(_ id: UUID, _ part: RetouchMath.Part, _ steps: CGVector, _ size: CGSize) {
        guard let spot = model.recipe.spots.first(where: { $0.id == id }),
              let q = RetouchMath.moved(spot, part, by: steps, in: size, crop: model.recipe.crop, fullSize: fullSize) else { return }
        model.endGesture()
        model.setSpot(id) { if part == .source { $0.sx = q.x; $0.sy = q.y } else { $0.x = q.x; $0.y = q.y } }
    }

    /// Destination solid, source dashed, a line between; the selected spot is brighter. A dark underlay keeps them readable on any picture.
    private func draw(_ s: RetouchSpot, selected: Bool, crop: Crop, size: CGSize, in ctx: inout GraphicsContext) {
        guard let d = RetouchMath.canvasPoint(SIMD2(s.x, s.y), in: size, crop: crop, fullSize: fullSize),
              let o = RetouchMath.canvasPoint(SIMD2(s.sx, s.sy), in: size, crop: crop, fullSize: fullSize) else { return }
        let r = max(6, RetouchMath.radius(of: s, in: size, crop: crop, fullSize: fullSize))
        func circle(_ c: CGPoint) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)) }
        var link = Path(); link.move(to: d); link.addLine(to: o)
        let white = Color.white.opacity(selected ? 1 : 0.6)
        for (colour, extra) in [(Color.black.opacity(0.5), 1.5), (white, 0.0)] {
            let w = (selected ? 2.0 : 1.0) + extra
            ctx.stroke(link, with: .color(colour), style: StrokeStyle(lineWidth: w * 0.6, dash: [3, 3]))
            ctx.stroke(circle(d), with: .color(colour), lineWidth: w)
            ctx.stroke(circle(o), with: .color(colour), style: StrokeStyle(lineWidth: w, dash: [4, 3]))
        }
    }
}

/// Move up, down, left and right for each circle of a spot, declared last first as VoiceOver lists them last first.
private struct MoveActions: ViewModifier {
    let move: (RetouchMath.Part, CGVector) -> Void

    func body(content: Content) -> some View {
        let dirs = [CGVector(dx: 0, dy: -1), CGVector(dx: 0, dy: 1), CGVector(dx: -1, dy: 0), CGVector(dx: 1, dy: 0)]    // up, down, left, right
        return content
            .accessibilityAction(named: "Move source right") { move(.source, dirs[3]) }
            .accessibilityAction(named: "Move source left") { move(.source, dirs[2]) }
            .accessibilityAction(named: "Move source down") { move(.source, dirs[1]) }
            .accessibilityAction(named: "Move source up") { move(.source, dirs[0]) }
            .accessibilityAction(named: "Move right") { move(.destination, dirs[3]) }
            .accessibilityAction(named: "Move left") { move(.destination, dirs[2]) }
            .accessibilityAction(named: "Move down") { move(.destination, dirs[1]) }
            .accessibilityAction(named: "Move up") { move(.destination, dirs[0]) }
    }
}
