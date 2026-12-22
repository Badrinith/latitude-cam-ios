import Foundation
import Metal
import simd

/// What the editor works out from the picture itself: Auto, and the white under a finger. All measured, nothing generative.
public enum PictureHelp {
    /// The Light tools that set a picture right: mid tones towards grey, bright and dark ends brought in, a flat picture given contrast.
    /// Values are absolute, so pressing it twice changes nothing.
    public static func auto(_ img: LumaImage) -> (exposure: Double, contrast: Double, highlights: Double, shadows: Double, whites: Double, blacks: Double) {
        let sorted = img.values.filter(\.isFinite).map { Double($0) - log2(0.18) }.sorted()      // stops from mid grey
        guard let darkest = sorted.first, let brightest = sorted.last, brightest - darkest > 0.05 else { return (0, 0, 0, 0, 0, 0) }
        func at(_ p: Double) -> Double { sorted[Int((Double(sorted.count - 1) * p).rounded())] }
        func hold(_ v: Double, _ r: ClosedRange<Double>) -> Double { (min(max(v, r.lowerBound), r.upperBound) * 100).rounded() / 100 }
        // A night picture stays a night picture: only part of the way, and never past where the lights would go.
        let ev = hold(min(-0.5 * at(0.5), max(3.2 - at(0.98), 0)), -1.2...1.4)
        let low = at(0.02) + ev, dark = at(0.15) + ev, high = at(0.98) + ev
        return (ev, hold((4.5 - (at(0.95) - at(0.05))) * 0.08, -0.1...0.3), hold(-(high - 1.4) * 0.3, -0.7...0),
                hold((-2.2 - dark) * 0.22, 0...0.6), hold((1.6 - high) * 0.2, 0...0.3), hold(-(low + 3.5) * 0.12, -0.25...0))
    }

    /// The temperature and tint that turn `rgb` (linear Display P3, as the camera saw it) grey. Nil for black or a broken value.
    public static func white(_ rgb: SIMD3<Double>, asShot: WhitePoint) -> (kelvin: Double, tint: Double)? {
        guard rgb.x.isFinite, rgb.y.isFinite, rgb.z.isFinite, rgb.min() > 1e-5 else { return nil }
        let c = SIMD3<Float>(rgb)
        func miss(_ mired: Double, _ tint: Double) -> Double {
            let v = WhiteBalance.matrix(asShot: asShot, temperature: 1e6 / mired, tint: tint) * c
            let r = log2(Double(max(v.x, 1e-6) / max(v.y, 1e-6))), b = log2(Double(max(v.z, 1e-6) / max(v.y, 1e-6)))
            return r * r + b * b
        }
        // A grid round the best point so far, four times finer each time: one smooth valley, so it closes in on the bottom.
        let warm = 1e6 / 12000, cool = 1e6 / 2000        // the temperature tool's ends
        var best = (m: (warm + cool) / 2, t: 0.0), span = (m: (cool - warm) / 2, t: 1.0)
        for _ in 0..<6 {
            let from = best
            var least = Double.infinity
            for i in -6...6 { for j in -6...6 {
                let m = min(max(from.m + span.m * Double(i) / 6, warm), cool), t = min(max(from.t + span.t * Double(j) / 6, -1), 1), e = miss(m, t)
                if e < least { least = e; best = (m, t) }
            } }
            span = (span.m / 3, span.t / 3)
        }
        return (1e6 / best.m, best.t)
    }
}

extension OpenNegative {
    /// The colour round `at` (normalised to the upright picture), linear and as the camera saw it: the mean of a patch 1 % wide.
    public func colour(at: SIMD2<Double>, gpu: GPU) throws -> SIMD3<Double> {
        guard let cb = gpu.developQueue.makeCommandBuffer() else { throw GPUError.outOfMemory }
        let small = try scaled(toLongEdge: 512, gpu: gpu, on: cb).image.texture
        cb.commit()
        cb.waitUntilCompleted()
        if cb.status == .error { throw cb.error ?? GPUError.outOfMemory }
        let px = gpu.read(small), x = Int(at.x * Double(small.width)), y = Int(at.y * Double(small.height))
        var sum = SIMD3<Double>.zero, n = 0.0
        for j in y - 2...y + 2 { for i in x - 2...x + 2 where i >= 0 && j >= 0 && i < small.width && j < small.height {
            let k = (j * small.width + i) * 4
            sum += SIMD3(Double(px[k]), Double(px[k + 1]), Double(px[k + 2])); n += 1
        } }
        return n > 0 ? sum / n : .zero
    }
}
