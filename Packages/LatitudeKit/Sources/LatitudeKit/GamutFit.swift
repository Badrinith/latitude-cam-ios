import simd

/// What an export does with colours the target space cannot hold, one pixel in the target's linear light.
public enum GamutFit {
    /// Linear Display P3 to linear sRGB, row-major (so `p3ToSRGB * rgb` with a column vector).
    public static let p3ToSRGB = simd_float3x3(rows: [
        SIMD3(1.2249401, -0.2249404, 0.0000000),
        SIMD3(-0.0420569, 1.0420571, 0.0000000),
        SIMD3(-0.0196376, -0.0786361, 1.0982735)])
    public static let srgbLuma = SIMD3<Float>(0.2126, 0.7152, 0.0722)
    public static let p3Luma = SIMD3<Float>(0.2290, 0.6917, 0.0793)

    /// True when any channel is below -1/1024 or above 1 + 1/1024: past what 8 or 10 bits could tell apart from the edge.
    public static func outside(_ rgb: SIMD3<Float>) -> Bool {
        let e: Float = 1.0 / 1024
        return rgb.min() < -e || rgb.max() > 1 + e
    }

    public static func fit(_ rgb: SIMD3<Float>, luma: SIMD3<Float>, _ how: ExportOptions.Fit) -> SIMD3<Float> {
        let f = fit(rgb.x, rgb.y, rgb.z, luma: luma, how)
        return SIMD3(f.0, f.1, f.2)
    }

    /// `fit` on plain floats: the export loop calls this per pixel, and SIMD operators are slow in a Debug build.
    static func fit(_ r: Float, _ g: Float, _ b: Float, luma: SIMD3<Float>, _ how: ExportOptions.Fit) -> (Float, Float, Float) {
        switch how {
        case .clip: return (min(max(r, 0), 1), min(max(g, 0), 1), min(max(b, 0), 1))
        case .keepHue:
            if min(r, g, b) >= 0 && max(r, g, b) <= 1 { return (r, g, b) }
            // Pull towards the grey of the same luminance by the least amount that brings every channel inside.
            let y = min(max(r * luma.x + g * luma.y + b * luma.z, 0), 1)
            var s: Float = 1
            let d0 = r - y, d1 = g - y, d2 = b - y       // spelled out: an array here would allocate per pixel
            if d0 > 0, y + d0 > 1 { s = min(s, (1 - y) / d0) } else if d0 < 0, y + d0 < 0 { s = min(s, y / -d0) }
            if d1 > 0, y + d1 > 1 { s = min(s, (1 - y) / d1) } else if d1 < 0, y + d1 < 0 { s = min(s, y / -d1) }
            if d2 > 0, y + d2 > 1 { s = min(s, (1 - y) / d2) } else if d2 < 0, y + d2 < 0 { s = min(s, y / -d2) }
            return (min(max(y + s * (r - y), 0), 1), min(max(y + s * (g - y), 0), 1), min(max(y + s * (b - y), 0), 1))
        }
    }
}
