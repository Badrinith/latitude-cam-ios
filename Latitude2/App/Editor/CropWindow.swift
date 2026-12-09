import LatitudeKit
import SwiftUI

/// The crop window's arithmetic, in the transformed picture's normalized coordinates (top-left origin, 0...1).
enum CropWindowMath {
    static let unit = CGRect(x: 0, y: 0, width: 1, height: 1)

    /// `rect` moved by `by`, stopping at the edges of `bounds`.
    static func moved(_ rect: CGRect, by d: CGSize, in bounds: CGRect) -> CGRect {
        CGRect(x: min(max(rect.minX + d.width, bounds.minX), bounds.maxX - rect.width),
               y: min(max(rect.minY + d.height, bounds.minY), bounds.maxY - rect.height), width: rect.width, height: rect.height)
    }

    /// `rect` with `corner` (0 top-left, 1 top-right, 2 bottom-right, 3 bottom-left) dragged by `by`; the opposite corner stays.
    /// With a `ratio` (width over height, normalized) the shape stays. Never below `minimum` a side, never outside 0...1.
    static func resized(_ rect: CGRect, corner: Int, by d: CGSize, ratio: Double?, minimum: Double) -> CGRect {
        let sx: CGFloat = corner == 1 || corner == 2 ? 1 : -1, sy: CGFloat = corner >= 2 ? 1 : -1
        let ax = sx > 0 ? rect.minX : rect.maxX, ay = sy > 0 ? rect.minY : rect.maxY       // the corner that stays
        let wc = Double(rect.width + sx * d.width), hc = Double(rect.height + sy * d.height)
        let maxW = Double(sx > 0 ? 1 - ax : ax), maxH = Double(sy > 0 ? 1 - ay : ay)
        var w: Double, h: Double
        if let r = ratio, r > 0, r.isFinite {
            w = min(max(max(wc, hc * r), minimum, minimum * r), maxW, maxH * r)            // staying inside wins over the minimum
            h = w / r
        } else {
            w = min(max(wc, minimum), maxW); h = min(max(hc, minimum), maxH)
        }
        return CGRect(x: sx > 0 ? ax : ax - w, y: sy > 0 ? ay : ay - h, width: w, height: h)
    }

    /// `rect` scaled about its centre by `k` (VoiceOver's grow and shrink), kept at least `minimum` and inside 0...1.
    static func scaled(_ rect: CGRect, by k: Double, minimum: Double) -> CGRect {
        let f = min(max(k, minimum / Double(min(rect.width, rect.height))), 1 / Double(max(rect.width, rect.height)))
        let w = rect.width * f, h = rect.height * f
        return moved(CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h), by: .zero, in: unit)
    }

    /// `crop`'s window after its geometry changed from `old`'s: the same size in pixels and the same place on the picture
    /// (turned with it), fitted inside the new box, then kept inside the source (`CropGeometry.clampedRect`).
    static func refit(_ crop: Crop, from old: Crop, fullSize: CGSize) -> CGRect {
        let ob = CropGeometry(crop: old, fullSize: fullSize).transformedSize, nb = CropGeometry(crop: crop, fullSize: fullSize).transformedSize
        let r = old.rect
        var d = CGPoint(x: (r.midX - 0.5) * ob.width, y: (r.midY - 0.5) * ob.height)    // pixels from the box's centre
        var s = CGSize(width: r.width * ob.width, height: r.height * ob.height)
        for _ in 0..<(((crop.quarterTurns - old.quarterTurns) % 4 + 4) % 4) {     // one clockwise turn: (x, y) to (-y, x)
            d = CGPoint(x: -d.y, y: d.x); s = CGSize(width: s.height, height: s.width)
        }
        var w = s.width / nb.width, h = s.height / nb.height
        let k = min(1, 1 / w, 1 / h); w *= k; h *= k
        var c = crop
        c.rect = moved(CGRect(x: 0.5 + d.x / nb.width - w / 2, y: 0.5 + d.y / nb.height - h / 2, width: w, height: h), by: .zero, in: unit)
        return CropGeometry.clampedRect(c, fullSize: fullSize)
    }

    /// `rect` if it lies inside the source; else as far from `old` toward it as still does, so a drag stops at the picture's edge
    /// instead of shrinking the window.
    static func kept(_ rect: CGRect, from old: CGRect, crop: Crop, fullSize: CGSize) -> CGRect {
        func fits(_ q: CGRect) -> Bool {
            var c = crop; c.rect = q
            let k = CropGeometry.clampedRect(c, fullSize: fullSize)
            return [k.minX - q.minX, k.minY - q.minY, k.width - q.width, k.height - q.height].allSatisfy { abs($0) <= 1e-9 }
        }
        if fits(rect) { return rect }
        guard fits(old) else { var c = crop; c.rect = rect; return CropGeometry.clampedRect(c, fullSize: fullSize) }
        func lerp(_ t: CGFloat) -> CGRect {
            CGRect(x: old.minX + (rect.minX - old.minX) * t, y: old.minY + (rect.minY - old.minY) * t,
                   width: old.width + (rect.width - old.width) * t, height: old.height + (rect.height - old.height) * t)
        }
        var lo: CGFloat = 0, hi: CGFloat = 1
        for _ in 0..<30 { let mid = (lo + hi) / 2; if fits(lerp(mid)) { lo = mid } else { hi = mid } }
        return lerp(lo)
    }

    /// Taller than wide in pixels: fractions alone cannot say (0.5 × 0.6 of a 4:3 box is wide).
    static func isTall(_ rect: CGRect, in box: CGSize) -> Bool { rect.width * box.width < rect.height * box.height }

    /// "4:5, 80% of the picture": the aspect and the share of the picture's box the window holds.
    static func accessibilityValue(_ crop: Crop) -> String {
        let share = Double(crop.rect.width * crop.rect.height)
        return "\(crop.aspect.title), \(Int((min(max(share, 0), 1) * 100).rounded()))% of the picture"
    }
}

/// The crop drawn over the editor's picture, which shows the whole transformed box. Everything outside the window is dimmed,
/// so the source's smeared edges past a straighten or perspective sit under the dim. While `editing`, four 44 pt corners
/// resize it, a drag inside moves it, and VoiceOver can grow, shrink and move it; otherwise it is a thin line.
struct CropWindow: View {
    let model: EditorModel
    let fullSize: CGSize
    let editing: Bool

    @State private var start: (rect: CGRect, corner: Int?)?
    /// Clears itself when the touch ends or is cancelled; onEnded is not called on cancel.
    @GestureState private var touching = false
    @State private var atEdge = false            // the last move was held back by the picture's edge
    @Environment(\.feel) private var feel

    private static let minimum = 0.05, step = 0.05

    var body: some View {
        GeometryReader { geo in
            let s = geo.size, r = model.recipe.crop.rect
            let frame = CGRect(x: r.minX * s.width, y: r.minY * s.height, width: r.width * s.width, height: r.height * s.height)
            ZStack(alignment: .topLeading) {
                Path { p in p.addRect(CGRect(origin: .zero, size: s)); p.addRect(frame) }
                    .fill(.black.opacity(editing ? 0.6 : 0.8), style: FillStyle(eoFill: true))
                Path { $0.addRect(frame) }.stroke(.white.opacity(editing ? 0.9 : 0.5), lineWidth: editing ? 1 : 0.5)
                if editing {
                    ForEach(0..<4, id: \.self) { i in handle(i).position(Self.corners(frame)[i]) }
                }
            }
            .contentShape(.rect)
            .gesture(drag(s, frame))
            .onChange(of: touching) { _, t in if !t, start != nil { start = nil; model.endGesture() } }
            .onDisappear { if start != nil { start = nil; model.endGesture() } }
        }
        .allowsHitTesting(editing)
        .accessibilityHidden(!editing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Crop")
        .accessibilityValue(CropWindowMath.accessibilityValue(model.recipe.crop))
        .accessibilityAdjustableAction { d in
            switch d {
            case .increment: set(CropWindowMath.scaled(model.recipe.crop.rect, by: 1 + Self.step, minimum: Self.minimum))
            case .decrement: set(CropWindowMath.scaled(model.recipe.crop.rect, by: 1 - Self.step, minimum: Self.minimum))
            @unknown default: break
            }
        }
        .accessibilityAction(named: "Move left") { nudge(-Self.step, 0) }
        .accessibilityAction(named: "Move right") { nudge(Self.step, 0) }
        .accessibilityAction(named: "Move up") { nudge(0, -Self.step) }
        .accessibilityAction(named: "Move down") { nudge(0, Self.step) }
    }

    private static func corners(_ f: CGRect) -> [CGPoint] {
        [CGPoint(x: f.minX, y: f.minY), CGPoint(x: f.maxX, y: f.minY), CGPoint(x: f.maxX, y: f.maxY), CGPoint(x: f.minX, y: f.maxY)]
    }

    /// An L along the window's corner, in a 44 pt square centred on it.
    private func handle(_ i: Int) -> some View {
        let sx: CGFloat = i == 1 || i == 2 ? -1 : 1, sy: CGFloat = i >= 2 ? -1 : 1, c = CGPoint(x: 22, y: 22)
        return Path { p in
            p.move(to: CGPoint(x: c.x + sx * 18, y: c.y)); p.addLine(to: c); p.addLine(to: CGPoint(x: c.x, y: c.y + sy * 18))
        }
        .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        .frame(width: 44, height: 44)
    }

    /// One undo step per drag. A drag starting within 22 pt of a corner resizes, keeping the window's shape; inside, it moves.
    private func drag(_ s: CGSize, _ frame: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touching) { _, t, _ in t = true }
            .onChanged { g in
                if start == nil {
                    let p = g.startLocation, corners = Self.corners(frame)
                    let near = corners.indices.min { hypot(corners[$0].x - p.x, corners[$0].y - p.y) < hypot(corners[$1].x - p.x, corners[$1].y - p.y) }!
                    let corner: Int? = hypot(corners[near].x - p.x, corners[near].y - p.y) <= 22 ? near : nil
                    guard corner != nil || frame.contains(p), s.width > 0, s.height > 0 else { return }
                    start = (model.recipe.crop.rect, corner)
                    atEdge = false
                    model.beginGesture()
                }
                guard let st = start else { return }
                let d = CGSize(width: g.translation.width / s.width, height: g.translation.height / s.height)
                set(st.corner.map { CropWindowMath.resized(st.rect, corner: $0, by: d, ratio: Double(st.rect.width / st.rect.height), minimum: Self.minimum) }
                    ?? CropWindowMath.moved(st.rect, by: d, in: CropWindowMath.unit))
            }
    }

    private func nudge(_ dx: Double, _ dy: Double) {
        set(CropWindowMath.moved(model.recipe.crop.rect, by: CGSize(width: dx, height: dy), in: CropWindowMath.unit))
    }

    private func set(_ rect: CGRect) {
        let c = model.recipe.crop, kept = CropWindowMath.kept(rect, from: c.rect, crop: c, fullSize: fullSize)
        if kept != rect, !atEdge { feel(.wall) }
        atEdge = kept != rect
        if kept != c.rect { model.change { $0.crop.rect = kept } }
    }
}
