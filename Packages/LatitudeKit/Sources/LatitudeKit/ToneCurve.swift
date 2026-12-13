import Foundation
import simd

/// The five-point tone curve as a lookup table the shader reads (plan 3A, builder's call 6).
public enum ToneCurve {
    /// Uniform Catmull-Rom through five points at x = 0, 1/4, 1/2, 3/4, 1, as the mockup's `lut()`, except that the end
    /// guide points are reflected (2p0 - p1) rather than repeated: repeating bends a straight line near both ends, and the
    /// identity curve must be exactly the identity.
    /// `size` entries at x = i / (size - 1), each clamped to 0...1.
    public static func lut(_ points: [Double], size: Int = 256) -> [Float] {
        guard points.count == 5, size > 1 else { return (0..<max(size, 0)).map { Float($0) / Float(max(size - 1, 1)) } }
        let p = [2 * points[0] - points[1]] + points + [2 * points[4] - points[3]]
        return (0..<size).map { i in
            let x = Double(i) / Double(size - 1) * 4, k = min(3, Int(x)), t = x - Double(k)
            let a = p[k], b = p[k + 1], c = p[k + 2], d = p[k + 3]
            let y = 0.5 * ((2 * b) + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (-a + 3 * b - 3 * c + d) * t * t * t)
            return Float(min(max(y, 0), 1))
        }
    }

    /// One row per input value: `.r = red(all(x))`, `.g = green(all(x))`, `.b = blue(all(x))`. The channel curves are read
    /// from their 256-entry tables with linear interpolation, as the shader reads the result.
    public static func combined(_ c: ToneCurves) -> [SIMD4<Float>] {
        let all = lut(c.all), channels = [lut(c.red), lut(c.green), lut(c.blue)]
        func read(_ table: [Float], _ v: Float) -> Float {
            let p = min(max(v, 0), 1) * 255, lo = Int(p), hi = min(lo + 1, 255)
            return table[lo] + (table[hi] - table[lo]) * (p - Float(lo))
        }
        return all.map { v in SIMD4(read(channels[0], v), read(channels[1], v), read(channels[2], v), 1) }
    }

    /// `combined(base)` then `combined(local)`: each channel of a base row read through the local table's same channel, with
    /// linear interpolation as the shader reads it.
    public static func composed(_ base: ToneCurves, then local: ToneCurves) -> [SIMD4<Float>] {
        let l = combined(local)
        func read(_ v: Float, _ c: Int) -> Float {
            let p = min(max(v, 0), 1) * Float(l.count - 1), lo = Int(p), hi = min(lo + 1, l.count - 1)
            return l[lo][c] + (l[hi][c] - l[lo][c]) * (p - Float(lo))
        }
        return combined(base).map { SIMD4(read($0.x, 0), read($0.y, 1), read($0.z, 2), 1) }
    }
}
