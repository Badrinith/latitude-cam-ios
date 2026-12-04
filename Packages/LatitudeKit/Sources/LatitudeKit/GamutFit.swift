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
        switch how {
        case .clip: return simd_clamp(rgb, .zero, .one)
        case .keepHue:
            if rgb.min() >= 0 && rgb.max() <= 1 { return rgb }
            // Pull towards the grey of the same luminance by the least amount that brings every channel inside.
            let y = min(max(simd_dot(rgb, luma), 0), 1), d = rgb - SIMD3(repeating: y)
            var s: Float = 1
            for c in 0..<3 {
                if d[c] > 0, y + d[c] > 1 { s = min(s, (1 - y) / d[c]) }
                else if d[c] < 0, y + d[c] < 0 { s = min(s, y / -d[c]) }
            }
            return simd_clamp(SIMD3(repeating: y) + s * d, .zero, .one)
        }
    }
}
