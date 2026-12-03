import Foundation
import simd

/// A white in CIE xy with its correlated colour temperature.
public struct WhitePoint: Sendable, Equatable {
    public var xy: SIMD2<Double>
    public var kelvin: Double
    public init(xy: SIMD2<Double>, kelvin: Double) { self.xy = xy; self.kelvin = kelvin }
    public static let d65 = WhitePoint(xy: [0.3127, 0.3290], kelvin: 6504)
}

/// White balance as a Bradford chromatic adaptation in linear Display P3, from the frame's as-shot white.
public enum WhiteBalance {
    /// CIE xy on the Planckian locus (Kang et al. 2002); the input is clamped to 1667...25000 K.
    public static func locus(_ kelvin: Double) -> SIMD2<Double> {
        let t = min(max(kelvin, 1667), 25000)
        let x: Double = t <= 4000
            ? -0.2661239e9 / (t*t*t) - 0.2343589e6 / (t*t) + 0.8776956e3 / t + 0.179910
            : -3.0258469e9 / (t*t*t) + 2.1070379e6 / (t*t) + 0.2226347e3 / t + 0.240390
        let y: Double
        if t <= 2222 { y = -1.1063814*x*x*x - 1.34811020*x*x + 2.18555832*x - 0.20219683 }
        else if t <= 4000 { y = -0.9549476*x*x*x - 1.37418593*x*x + 2.09137015*x - 0.16748867 }
        else { y = 3.0817580*x*x*x - 5.87338670*x*x + 3.75112997*x - 0.37001483 }
        return [x, y]
    }

    private static func uv(_ xy: SIMD2<Double>) -> SIMD2<Double> {
        let d = -2 * xy.x + 12 * xy.y + 3
        return [4 * xy.x / d, 6 * xy.y / d]
    }
    private static func xy(_ uv: SIMD2<Double>) -> SIMD2<Double> {
        let d = 2 * uv.x - 8 * uv.y + 4
        return [3 * uv.x / d, 2 * uv.y / d]
    }

    /// The white that becomes neutral: the as-shot white moved along the locus by locus(T) - locus(T as shot), then across it by tint.
    public static func target(asShot: WhitePoint, temperature: Double?, tint: Double) -> SIMD2<Double> {
        let asShot = usable(asShot)
        let t = temperature ?? asShot.kelvin
        var xy = asShot.xy + locus(t) - locus(asShot.kelvin)
        let tint = min(max(tint, -1), 1)
        if tint != 0 {
            // Across the locus: the normal of its tangent in uv, pointing to the green side (+v). Green target = magenta picture.
            let a = uv(locus(t * 0.99)), b = uv(locus(t * 1.01))
            let tangent = simd_normalize(b - a)
            var normal = SIMD2<Double>(-tangent.y, tangent.x)
            if normal.y < 0 { normal = -normal }
            xy = Self.xy(uv(xy) + normal * (tint * 0.02))
        }
        return xy
    }

    /// Linear Display P3 in and out. Exactly the identity, without arithmetic, when there is nothing to change.
    public static func matrix(asShot: WhitePoint, temperature: Double?, tint: Double) -> simd_float3x3 {
        if temperature == nil && tint == 0 { return matrix_identity_float3x3 }
        let asShot = usable(asShot)
        let target = target(asShot: asShot, temperature: temperature, tint: tint)
        let m = rgbToXYZ.inverse * adapt(from: target, to: WhitePoint.d65.xy) * adapt(from: WhitePoint.d65.xy, to: asShot.xy) * rgbToXYZ
        // Keep a grey's luminance: Bradford alone moves it a little.
        let grey = m * SIMD3<Double>(repeating: 1)
        let scale = 1 / simd_dot(luminanceWeights, grey)
        let n = m * scale
        return simd_float3x3(columns: (SIMD3<Float>(n.columns.0), SIMD3<Float>(n.columns.1), SIMD3<Float>(n.columns.2)))
    }

    /// A white the camera could not have measured (y near zero, or not a number) reads as D65, so the maths never divides by zero.
    private static func usable(_ w: WhitePoint) -> WhitePoint {
        w.xy.y > 1e-4 && w.xy.x.isFinite && w.xy.y.isFinite && w.kelvin.isFinite ? w : .d65
    }

    private static let rgbToXYZ = simd_double3x3(rows: [
        [0.4865709, 0.2656677, 0.1982173],
        [0.2289746, 0.6917385, 0.0792869],
        [0.0000000, 0.0451134, 1.0439444],
    ])
    private static let luminanceWeights = SIMD3<Double>(0.2289746, 0.6917385, 0.0792869)
    private static let bradford = simd_double3x3(rows: [
        [0.8951, 0.2664, -0.1614],
        [-0.7502, 1.7135, 0.0367],
        [0.0389, -0.0685, 1.0296],
    ])

    private static func white(_ xy: SIMD2<Double>) -> SIMD3<Double> { [xy.x / xy.y, 1, (1 - xy.x - xy.y) / xy.y] }

    /// The XYZ matrix taking a colour seen under white `from` to the same appearance under white `to`.
    private static func adapt(from: SIMD2<Double>, to: SIMD2<Double>) -> simd_double3x3 {
        let s = bradford * white(from), d = bradford * white(to)
        return bradford.inverse * simd_double3x3(diagonal: d / s) * bradford
    }
}
