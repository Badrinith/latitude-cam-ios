import CoreGraphics
import Foundation
import simd

/// Where each output pixel of a crop comes from in the source. Positions are in pixels, top-left origin, so pixel (i, j) has its
/// centre at (i + 0.5, j + 0.5). The map is one homography: output → crop rect → straighten⁻¹ → perspective⁻¹ → turns⁻¹ → flip.
public struct CropGeometry: Sendable {
    public let crop: Crop
    public let fullSize: CGSize
    /// The bounding box of the picture after flip, turns, perspective and straighten: the space `crop.rect` is normalized in.
    public let transformedSize: CGSize
    public let outputSize: CGSize
    /// Output pixels to source pixels, in double precision.
    private let h: simd_double3x3
    /// Normalized transformed-box positions to source pixels.
    private let fromBox: simd_double3x3

    /// The crop's values clamped (`Crop.clamped()`), and its rectangle kept inside the source (`clampedRect`).
    public init(crop: Crop, fullSize: CGSize) {
        var c = crop.clamped()
        c.rect = Self.clampedRect(c, fullSize: fullSize)
        self.init(exactly: c, fullSize: fullSize)
    }

    private init(exactly c: Crop, fullSize: CGSize) {
        crop = c; self.fullSize = fullSize
        let W = Double(fullSize.width), H = Double(fullSize.height)
        func m(_ r0: SIMD3<Double>, _ r1: SIMD3<Double>, _ r2: SIMD3<Double> = [0, 0, 1]) -> simd_double3x3 { simd_double3x3(rows: [r0, r1, r2]) }
        // Inverse steps, each from a later stage's coordinates back to the earlier stage's. Flip and turns are exact in binary.
        var back = c.flipped ? m([-1, 0, W], [0, 1, 0]) : matrix_identity_double3x3
        var size = (w: W, h: H)
        for _ in 0..<c.quarterTurns {                                  // one clockwise turn sends (x, y) to (h - y, x)
            back = back * m([0, 1, 0], [-1, 0, size.h])
            size = (size.h, size.w)
        }
        let hw = size.w / 2, hh = size.h / 2
        back = back * m([1, 0, hw], [0, 1, hh])                        // from centred coordinates
        // Perspective: the centred picture's corners move to a trapezoid; corner (sx, sy) with sx, sy = ±1.
        let a = 0.3
        func corner(_ sx: Double, _ sy: Double) -> SIMD2<Double> {
            [sx * hw * (1 - a * c.vertical * sy), sy * hh * (1 + a * c.horizontal * sx)]
        }
        var quad = [corner(-1, -1), corner(1, -1), corner(1, 1), corner(-1, 1)]
        if c.vertical != 0 || c.horizontal != 0 {
            let toSquare = m([1 / (2 * hw), 0, 0.5], [0, 1 / (2 * hh), 0.5])
            back = back * toSquare.inverse * Self.squareToQuad(quad).inverse
        }
        let t = c.straighten * .pi / 180, cs = cos(t), sn = sin(t)  // clockwise on screen (y down)
        back = back * m([cs, sn, 0], [-sn, cs, 0])
        quad = quad.map { [cs * $0.x - sn * $0.y, sn * $0.x + cs * $0.y] }
        let lo = quad.reduce(SIMD2(repeating: Double.infinity)) { simd_min($0, $1) }
        let hi = quad.reduce(SIMD2(repeating: -Double.infinity)) { simd_max($0, $1) }
        let box = hi - lo
        transformedSize = CGSize(width: box.x, height: box.y)
        let r = c.rect
        let pw = Double(r.width) * box.x, ph = Double(r.height) * box.y
        var ow = max(1, pw.rounded()), oh = max(1, ph.rounded())
        if let ratio = c.aspect.ratio {                                // a fixed ratio stays exact: the short side follows the long
            if pw >= ph { oh = max(1, (ow / ratio).rounded()) } else { ow = max(1, (oh / ratio).rounded()) }
        }
        outputSize = CGSize(width: ow, height: oh)
        fromBox = back * m([box.x, 0, lo.x], [0, box.y, lo.y])
        h = back * m([Double(r.width) * box.x / ow, 0, lo.x + Double(r.minX) * box.x],
                     [0, Double(r.height) * box.y / oh, lo.y + Double(r.minY) * box.y])
    }

    /// Heckbert's unit square → quad, corners in order (0,0), (1,0), (1,1), (0,1).
    private static func squareToQuad(_ q: [SIMD2<Double>]) -> simd_double3x3 {
        let d1 = q[1] - q[2], d2 = q[3] - q[2], d3 = q[0] - q[1] + q[2] - q[3]
        let den = d1.x * d2.y - d2.x * d1.y
        let g = (d3.x * d2.y - d2.x * d3.y) / den, k = (d1.x * d3.y - d3.x * d1.y) / den
        return simd_double3x3(rows: [
            [q[1].x - q[0].x + g * q[1].x, q[3].x - q[0].x + k * q[3].x, q[0].x],
            [q[1].y - q[0].y + g * q[1].y, q[3].y - q[0].y + k * q[3].y, q[0].y],
            [g, k, 1]])
    }

    private static func apply(_ m: simd_double3x3, _ p: CGPoint) -> CGPoint {
        let v = m * SIMD3(Double(p.x), Double(p.y), 1)
        return CGPoint(x: v.x / v.z, y: v.y / v.z)
    }

    /// The source position an output position samples.
    public func source(ofOutput p: CGPoint) -> CGPoint { Self.apply(h, p) }

    /// The output position a source position lands on: `source(ofOutput:)` inverted. Not finite where the map is degenerate.
    public func output(ofSource p: CGPoint) -> CGPoint { Self.apply(h.inverse, p) }

    /// Output pixels to source pixels: q = H (p, 1), then divide by z.
    public var homography: simd_float3x3 {
        simd_float3x3(columns: (SIMD3<Float>(h.columns.0), SIMD3<Float>(h.columns.1), SIMD3<Float>(h.columns.2)))
    }

    /// A source rectangle that holds every source position `r` (in output pixels) samples: its perimeter mapped every 8 px,
    /// grown by 4 px, clipped to the source.
    public func sourceRect(forOutput r: CGRect) -> CGRect {
        let full = CGRect(origin: .zero, size: fullSize)
        guard [r.minX, r.minY, r.width, r.height].allSatisfy(\.isFinite) else { return full }
        var pts: [CGPoint] = []
        // At most 4096 steps a side: a huge rectangle samples more coarsely instead of trapping in Int().
        let nx = max(1, Int(min(r.width / 8, 4096).rounded(.up))), ny = max(1, Int(min(r.height / 8, 4096).rounded(.up)))
        for i in 0...nx {
            let x = r.minX + r.width * CGFloat(i) / CGFloat(nx)
            pts += [CGPoint(x: x, y: r.minY), CGPoint(x: x, y: r.maxY)]
        }
        for j in 0...ny {
            let y = r.minY + r.height * CGFloat(j) / CGFloat(ny)
            pts += [CGPoint(x: r.minX, y: y), CGPoint(x: r.maxX, y: y)]
        }
        let s = pts.map(source(ofOutput:))
        guard s.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return full }
        let xs = s.map(\.x), ys = s.map(\.y)
        let box = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!).insetBy(dx: -4, dy: -4)
        return box.intersection(full)
    }

    /// The same transform with `rect` the whole transformed box, for the editor's canvas.
    public func uncropped() -> CropGeometry {
        var c = crop; c.rect = CGRect(x: 0, y: 0, width: 1, height: 1); c.aspect = .original; c.turned = false  // no ratio to force
        return CropGeometry(exactly: c, fullSize: fullSize)
    }

    /// `crop.rect` kept inside the source: all four corners map inside it (1.5 px inside when straightened or in perspective). A rectangle too large to fit shrinks, keeping its
    /// aspect, to the largest that fits about the picture's centre; it then moves from there toward where it was, as far as it fits.
    public static func clampedRect(_ crop: Crop, fullSize: CGSize) -> CGRect {
        let g = CropGeometry(exactly: crop.clamped(), fullSize: fullSize)
        let r = g.crop.rect
        let W = Double(fullSize.width), H = Double(fullSize.height)
        // A tilted edge is read bilinearly: 1.5 px in, no output pixel blends in the source's edge pixels. Flips and turns
        // keep pixel centres on pixel centres, so they need none, and a neutral crop stays the whole picture.
        let c = g.crop, m = c.straighten != 0 || c.vertical != 0 || c.horizontal != 0 ? min(1.5, W / 4, H / 4) : 0
        func inside(_ p: CGPoint) -> Bool {
            let s = apply(g.fromBox, p)
            return s.x >= m && s.y >= m && s.x <= W - m && s.y <= H - m
        }
        func rect(_ c: CGPoint, _ k: Double) -> CGRect {
            CGRect(x: c.x - r.width * k / 2, y: c.y - r.height * k / 2, width: r.width * k, height: r.height * k)
        }
        func fits(_ q: CGRect) -> Bool {
            inside(CGPoint(x: q.minX, y: q.minY)) && inside(CGPoint(x: q.maxX, y: q.minY))
                && inside(CGPoint(x: q.maxX, y: q.maxY)) && inside(CGPoint(x: q.minX, y: q.maxY))
        }
        if fits(r) { return r }
        // The picture in the box is convex, so a rectangle that fits about an inside point fits there at any smaller scale,
        // and at any point between two places it fits.
        func search(_ ok: (Double) -> Bool) -> Double {
            if ok(1) { return 1 }
            var lo = 0.0, hi = 1.0
            for _ in 0..<50 { let mid = (lo + hi) / 2; if ok(mid) { lo = mid } else { hi = mid } }
            return lo
        }
        let s = apply(g.fromBox.inverse, CGPoint(x: W / 2, y: H / 2))  // the source centre, in the box
        let k = search { fits(rect(s, $0)) }
        let t = search { fits(rect(CGPoint(x: s.x + (r.midX - s.x) * $0, y: s.y + (r.midY - s.y) * $0), k)) }
        return rect(CGPoint(x: s.x + (r.midX - s.x) * t, y: s.y + (r.midY - s.y) * t), k)
    }

    /// The largest centred rectangle of `aspect` in the transformed box, in its normalized coordinates. A ratio follows the
    /// picture's orientation (wide on a landscape box) unless `turned`.
    public static func centredRect(aspect: CropAspect, turned: Bool, transformedSize b: CGSize) -> CGRect {
        let landscape = b.width >= b.height
        let ratio = aspect.ratio.map { landscape != turned ? $0 : 1 / $0 } ?? Double(b.width / b.height)  // width over height
        var w = 1.0, h = 1.0
        if Double(b.width / b.height) > ratio { w = ratio * Double(b.height / b.width) } else { h = Double(b.width / b.height) / ratio }
        return CGRect(x: (1 - w) / 2, y: (1 - h) / 2, width: w, height: h)
    }
}
