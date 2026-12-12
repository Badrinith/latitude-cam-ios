import CoreImage
import Foundation
import simd

public enum ChartError: Error, Equatable {
    /// A patch's sample reached 0.98 of full scale in some channel (1-based patch number).
    case clipped(patch: Int)
    /// Not four corners, or the chart lies outside the image.
    case corners
}

/// The result of fitting one 3×3 camera matrix to every patch of every shot.
public struct ChartFit: Sendable {
    public let matrix: simd_double3x3
    public let meanDeltaE: Double
    public let worstDeltaE: Double
    /// ΔE 2000 per shot, per patch (24 each), after the fit.
    public let perPatch: [[Double]]
}

/// The ColorChecker Classic: reference colours, patch geometry, sampling and the matrix fit.
public enum ColourChart {
    /// CIELAB D50, patches 1–24 in reading order (X-Rite/Calibrite, charts made after November 2014).
    public static let reference: [SIMD3<Double>] = [
        SIMD3(37.54, 14.37, 14.92), SIMD3(64.66, 19.27, 17.50), SIMD3(49.32, -3.82, -22.54),
        SIMD3(43.46, -12.74, 22.72), SIMD3(54.94, 9.61, -24.79), SIMD3(70.48, -32.26, -0.37),
        SIMD3(62.73, 35.83, 56.50), SIMD3(39.43, 10.75, -45.17), SIMD3(50.57, 48.64, 16.67),
        SIMD3(30.10, 22.54, -20.87), SIMD3(71.77, -24.13, 58.19), SIMD3(71.51, 18.24, 67.37),
        SIMD3(28.37, 15.42, -49.80), SIMD3(54.38, -39.72, 32.27), SIMD3(42.43, 51.05, 28.62),
        SIMD3(81.80, 2.67, 80.41), SIMD3(50.63, 51.28, -14.12), SIMD3(49.57, -29.71, -28.32),
        SIMD3(95.19, -1.03, 2.93), SIMD3(81.29, -0.57, 0.44), SIMD3(66.89, -0.75, -0.06),
        SIMD3(50.76, -0.13, 0.14), SIMD3(35.63, -0.46, -0.48), SIMD3(20.64, 0.07, -0.46),
    ]

    // MARK: Colour conversion (linear Display P3 ⇄ Lab D50, Bradford-adapted)

    private static let p3ToXYZ = simd_double3x3(rows: [
        SIMD3(0.4865709486, 0.2656676932, 0.1982172852),
        SIMD3(0.2289745641, 0.6917385218, 0.0792869141),
        SIMD3(0.0, 0.0451133819, 1.0439443689),
    ])
    private static let bradfordD65toD50 = simd_double3x3(rows: [
        SIMD3(1.0478112, 0.0228866, -0.0501270),
        SIMD3(0.0295424, 0.9904844, -0.0170491),
        SIMD3(-0.0092345, 0.0150436, 0.7521316),
    ])
    private static let toD50 = bradfordD65toD50 * p3ToXYZ
    private static let fromD50 = toD50.inverse
    private static let d50 = SIMD3(0.96422, 1.0, 0.82521)

    /// Linear Display P3 → CIELAB D50 (D65 to D50 by Bradford), for comparing against `reference`.
    public static func lab(linearP3 c: SIMD3<Double>) -> SIMD3<Double> {
        func f(_ t: Double) -> Double { t > 216.0 / 24389 ? cbrt(t) : (24389.0 / 27 * t + 16) / 116 }
        let xyz = toD50 * c / d50
        let fx = f(xyz.x), fy = f(xyz.y), fz = f(xyz.z)
        return SIMD3(116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))
    }

    /// CIELAB D50 → linear Display P3.
    static func linearP3(lab: SIMD3<Double>) -> SIMD3<Double> {
        func inv(_ t: Double) -> Double { t * t * t > 216.0 / 24389 ? t * t * t : (116 * t - 16) * 27 / 24389 }
        let fy = (lab.x + 16) / 116
        let xyz = SIMD3(inv(fy + lab.y / 500), inv(fy), inv(fy - lab.z / 200)) * d50
        return fromD50 * xyz
    }

    static let referenceLinear: [SIMD3<Double>] = reference.map { linearP3(lab: $0) }

    // MARK: Geometry

    // The Classic in units of one patch pitch: 6 × 4 cells inside a frame with a quarter-pitch margin all round.
    private static let margin = 0.25, frameW = 6.5, frameH = 4.5
    /// Side of the sampled square, as a share of a cell (the central 40 %).
    private static let sampleShare = 0.4

    /// Maps a point given in pitch units (frame origin top-left) through the four outer corners (clockwise from top-left).
    private static func map(_ x: Double, _ y: Double, _ k: [CGPoint]) -> CGPoint {
        let u = x / frameW, v = y / frameH
        func mix(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
            (1 - v) * ((1 - u) * a + u * b) + v * ((1 - u) * d + u * c)
        }
        return CGPoint(x: mix(k[0].x, k[1].x, k[2].x, k[3].x), y: mix(k[0].y, k[1].y, k[2].y, k[3].y))
    }

    /// The 24 patch centres, in reading order, from the chart's four outer corners clockwise from top-left.
    public static func patchCentres(corners: [CGPoint]) -> [CGPoint] {
        precondition(corners.count == 4, "a chart has four corners")
        return (0..<24).map { map(margin + 0.5 + Double($0 % 6), margin + 0.5 + Double($0 / 6), corners) }
    }

    // MARK: Sampling

    /// Mean linear Display P3 over the central 40 % of each patch. `corners` are in pixels of `image`, y down.
    /// shortcut: bilinear corner mapping and a 9 × 9 point grid per patch, no perspective; upgrade if charts are shot at a steep angle.
    public static func sample(_ image: CIImage, corners: [CGPoint]) throws -> [SIMD3<Double>] {
        guard corners.count == 4 else { throw ChartError.corners }
        let e = image.extent
        guard e.width.isFinite, e.height.isFinite else { throw ChartError.corners }
        // Work in y-up image coordinates, render only the chart's bounding box.
        let k = corners.map { CGPoint(x: e.minX + $0.x, y: e.maxY - $0.y) }
        let box = CGRect(x: k.map(\.x).min()!, y: k.map(\.y).min()!, width: 0, height: 0)
            .union(CGRect(x: k.map(\.x).max()!, y: k.map(\.y).max()!, width: 0, height: 0))
            .insetBy(dx: -1, dy: -1).integral.intersection(e)
        guard box.width >= 24, box.height >= 16 else { throw ChartError.corners }
        let w = Int(box.width), h = Int(box.height)
        guard let space = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3) else { throw ChartError.corners }
        let context = CIContext(options: [.workingColorSpace: space, .outputColorSpace: space])
        var pixels = [Float](repeating: 0, count: w * h * 4)
        pixels.withUnsafeMutableBytes {
            context.render(image, toBitmap: $0.baseAddress!, rowBytes: w * 16, bounds: box, format: .RGBAf, colorSpace: space)
        }
        func pixel(_ p: CGPoint) -> SIMD3<Double> {
            let x = min(max(Int((p.x - box.minX).rounded(.down)), 0), w - 1)
            let y = min(max(Int((p.y - box.minY).rounded(.down)), 0), h - 1)
            let i = ((h - 1 - y) * w + x) * 4 // bitmap rows run top-down
            return SIMD3(Double(pixels[i]), Double(pixels[i + 1]), Double(pixels[i + 2]))
        }
        let n = 9, half = sampleShare / 2
        return try (0..<24).map { patch in
            let cx = margin + 0.5 + Double(patch % 6), cy = margin + 0.5 + Double(patch / 6)
            var sum = SIMD3<Double>(repeating: 0)
            for j in 0..<n { for i in 0..<n {
                let dx = (Double(i) + 0.5) / Double(n) * 2 * half - half, dy = (Double(j) + 0.5) / Double(n) * 2 * half - half
                sum += pixel(map(cx + dx, cy + dy, k))
            } }
            let mean = sum / Double(n * n)
            if max(mean.x, mean.y, mean.z) >= 0.98 { throw ChartError.clipped(patch: patch + 1) }
            return mean
        }
    }

    // MARK: Fit

    /// The per-shot diagonal gain that makes patches 20–23 match the reference greys: it sets white and exposure together.
    static func neutralGain(_ shot: [SIMD3<Double>]) -> SIMD3<Double> {
        var ref = SIMD3<Double>(repeating: 0), got = SIMD3<Double>(repeating: 0)
        for i in 19...22 { ref += referenceLinear[i]; got += shot[i] }
        return ref / got
    }

    private static func matrix(_ p: [Double]) -> simd_double3x3 {
        simd_double3x3(rows: [SIMD3(p[0], p[1], 1 - p[0] - p[1]), SIMD3(p[2], p[3], 1 - p[2] - p[3]), SIMD3(p[4], p[5], 1 - p[4] - p[5])])
    }

    private static func errors(_ m: simd_double3x3, _ data: [[SIMD3<Double>]]) -> [[Double]] {
        data.map { shot in (0..<24).map { MatchFigure.deltaE2000(reference[$0], lab(linearP3: m * shot[$0])) } }
    }

    /// One matrix, rows summing to 1, shared by every shot, minimising the mean ΔE 2000 over all patches of all shots.
    public static func fit(_ shots: [[SIMD3<Double>]]) -> ChartFit {
        precondition(!shots.isEmpty && shots.allSatisfy { $0.count == 24 }, "each shot has 24 patches")
        let data = shots.map { shot -> [SIMD3<Double>] in let g = neutralGain(shot); return shot.map { $0 * g } }

        // Linear least squares per row: (ref_i − m_c) = a (m_a − m_c) + b (m_b − m_c).
        var start = [Double]()
        for row in 0..<3 {
            var s11 = 0.0, s12 = 0.0, s22 = 0.0, t1 = 0.0, t2 = 0.0
            for shot in data { for p in 0..<24 {
                let m = shot[p], r = referenceLinear[p][row]
                let u = m.x - m.z, v = m.y - m.z, y = r - m.z
                s11 += u * u; s12 += u * v; s22 += v * v; t1 += u * y; t2 += v * y
            } }
            let det = s11 * s22 - s12 * s12
            start += abs(det) > 1e-12 ? [(t1 * s22 - t2 * s12) / det, (t2 * s11 - t1 * s12) / det] : [Double(row == 0 ? 1 : 0), Double(row == 1 ? 1 : 0)]
        }

        func cost(_ p: [Double]) -> Double {
            let e = errors(matrix(p), data)
            return e.reduce(0) { $0 + $1.reduce(0, +) } / Double(24 * data.count)
        }
        let best = nelderMead(start, cost)
        let m = matrix(best)
        let per = errors(m, data)
        let all = per.flatMap { $0 }
        return ChartFit(matrix: m, meanDeltaE: all.reduce(0, +) / Double(all.count), worstDeltaE: all.max() ?? 0, perPatch: per)
    }

    /// Plain Nelder–Mead; stops when the simplex' values agree to 1e-7 (tighter than the brief's 1e-4, for matrix accuracy).
    private static func nelderMead(_ x0: [Double], _ f: ([Double]) -> Double) -> [Double] {
        let n = x0.count
        var pts = [x0]
        for i in 0..<n { var p = x0; p[i] += 0.05; pts.append(p) }
        var vals = pts.map(f)
        for _ in 0..<4000 {
            let order = vals.indices.sorted { vals[$0] < vals[$1] }
            pts = order.map { pts[$0] }; vals = order.map { vals[$0] }
            if vals[n] - vals[0] < 1e-7 { break }
            let c = (0..<n).map { d in pts[0..<n].reduce(0) { $0 + $1[d] } / Double(n) }
            func along(_ t: Double) -> [Double] { (0..<n).map { c[$0] + t * (pts[n][$0] - c[$0]) } }
            let xr = along(-1), fr = f(xr)
            if fr < vals[0] {
                let xe = along(-2), fe = f(xe)
                if fe < fr { pts[n] = xe; vals[n] = fe } else { pts[n] = xr; vals[n] = fr }
            } else if fr < vals[n - 1] {
                pts[n] = xr; vals[n] = fr
            } else {
                let xc = fr < vals[n] ? along(-0.5) : along(0.5), fc = f(xc)
                if fc < min(fr, vals[n]) { pts[n] = xc; vals[n] = fc } else {
                    for i in 1...n { pts[i] = (0..<n).map { pts[0][$0] + 0.5 * (pts[i][$0] - pts[0][$0]) }; vals[i] = f(pts[i]) }
                }
            }
        }
        return pts[vals.indices.min { vals[$0] < vals[$1] }!]
    }
}
