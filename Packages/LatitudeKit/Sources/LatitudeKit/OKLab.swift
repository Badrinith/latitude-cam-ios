import Foundation
import simd

/// OKLab on linear Display P3: the space the mixer and grade work in. The shader receives the matrices through DevelopParams.
public enum OKLab {
    /// Linear Display P3 to LMS: the OKLab M1 (linear sRGB to LMS) times `GamutFit.p3ToSRGB`.
    public static let fromLinearP3 = simd_float3x3(rows: [
        SIMD3(0.4122214708, 0.5363325363, 0.0514459929),
        SIMD3(0.2119034982, 0.6806995451, 0.1073969566),
        SIMD3(0.0883024619, 0.2817188376, 0.6299787005)]) * GamutFit.p3ToSRGB
    /// Cube-rooted LMS to OKLab: the OKLab M2.
    public static let toLab = simd_float3x3(rows: [
        SIMD3(0.2104542553, 0.7936177850, -0.0040720468),
        SIMD3(1.9779984951, -2.4285922050, 0.4505937099),
        SIMD3(0.0259040371, 0.7827717662, -0.8086757660)])
    static let fromLab = simd_inverse(toLab)
    static let fromLMS = simd_inverse(fromLinearP3)

    private static func cbrt(_ v: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3(copysign(pow(abs(v.x), 1 / 3), v.x), copysign(pow(abs(v.y), 1 / 3), v.y), copysign(pow(abs(v.z), 1 / 3), v.z))
    }

    /// L, a, b of a linear Display P3 colour.
    public static func lab(_ p3: SIMD3<Float>) -> SIMD3<Float> { toLab * cbrt(fromLinearP3 * p3) }

    /// The inverse of `lab`.
    public static func p3(_ lab: SIMD3<Float>) -> SIMD3<Float> {
        let c = fromLab * lab
        return fromLMS * (c * c * c)
    }

    /// L, chroma and hue in degrees 0..<360.
    public static func lch(_ p3: SIMD3<Float>) -> SIMD3<Float> {
        let l = lab(p3)
        var h = atan2(l.z, l.y) * 180 / .pi
        if h < 0 { h += 360 }
        return SIMD3(l.x, (l.y * l.y + l.z * l.z).squareRoot(), h)
    }
}
