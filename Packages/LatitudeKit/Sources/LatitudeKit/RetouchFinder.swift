import Foundation
import Metal

/// A small log2-luminance copy of a picture, for the retouch finders. Row-major, top row first.
public struct LumaImage: Sendable {
    public let width: Int
    public let height: Int
    public let values: [Float]

    public init(width: Int, height: Int, values: [Float]) {
        precondition(width > 0 && height > 0 && values.count == width * height, "LumaImage needs width * height values")
        self.width = width; self.height = height; self.values = values
    }

    /// The negative scaled to a 1024 px long edge, read back once: log2 of linear P3 luminance, floored at 1e-4.
    public static func make(from open: OpenNegative, gpu: GPU) throws -> LumaImage {
        guard let cb = gpu.developQueue.makeCommandBuffer() else { throw GPUError.outOfMemory }
        let small = try open.scaled(toLongEdge: RetouchFinder.lumaLongEdge, gpu: gpu, on: cb)
        cb.commit()
        cb.waitUntilCompleted()
        if cb.status == .error { throw cb.error ?? GPUError.outOfMemory }   // a zeroed texture would read as a flat, dust-free picture
        let t = small.image.texture, px = gpu.read(t)
        let (wr, wg, wb) = RetouchFinder.lumaWeights
        let v = (0..<t.width * t.height).map { i in
            Float(log2(max(wr * Double(px[i * 4]) + wg * Double(px[i * 4 + 1]) + wb * Double(px[i * 4 + 2]), RetouchFinder.lumaFloor)))
        }
        return LumaImage(width: t.width, height: t.height, values: v)
    }

    fileprivate func at(_ x: Int, _ y: Int) -> Float { values[min(max(y, 0), height - 1) * width + min(max(x, 0), width - 1)] }
}

/// Plan 7C builder's calls 7 and 8: a heal spot's source and dust specks, found by measuring the picture. Nothing generative.
/// Positions are normalised to the picture's width and height, radii to its long edge, like `RetouchSpot`.
public enum RetouchFinder {
    // Every tunable number is here.
    static let lumaLongEdge = 1024
    static let lumaWeights = (0.2290, 0.6917, 0.0793)       // linear P3
    static let lumaFloor = 1e-4
    // Source search.
    static let sourceDistances = [2.2, 3.0, 4.0]            // in radii
    static let sourceAngles = 16
    static let sourceDiscMargin = 1.1                       // a candidate's disc x this must fit the picture
    static let ringInner = 1.0, ringOuter = 1.5             // the ring scored, in radii
    static let ringSamplesRadial = 3, ringSamplesAround = 16
    static let distancePenalty = 0.002                      // per radius of distance
    // Dust.
    static let blurSigma = 6.0                              // px
    static let minResidual = -0.12                          // log2, about 8 % darker
    static let localMinHalf = 2                             // 5 x 5
    static let edgeMargin = 0.02                            // of the long edge
    static let ringNear = 6.0, ringFar = 12.0               // px, the smoothness ring
    static let maxRingDeviation = 0.06                      // std of luma on that ring
    static let blobDirections = 8
    static let blobStep = 0.25, blobReach = 12.0            // px
    static let minBlobRadius = 1.2                          // px; a one-pixel dip is noise or a hot pixel, never dust (added to call 8)
    static let radiusScale = 2.2
    static let radiusRange = 0.004...0.03
    static let maxDust = 40

    /// Where to copy from for a spot at `centre`: the best match for the spot's surroundings, a little way off.
    public static func source(for centre: SIMD2<Double>, radius: Double, in img: LumaImage) -> SIMD2<Double> {
        let w = Double(img.width), h = Double(img.height), R = radius * max(w, h), m = sourceDiscMargin * R
        let c = SIMD2(centre.x * w, centre.y * h)
        func luma(_ p: SIMD2<Double>) -> Double { Double(img.at(Int(p.x.rounded(.down)), Int(p.y.rounded(.down)))) }
        var ring: [SIMD2<Double>] = []
        for j in 0..<ringSamplesRadial {
            let r = R * (ringInner + (ringOuter - ringInner) * (Double(j) + 0.5) / Double(ringSamplesRadial))
            for k in 0..<ringSamplesAround {
                let a = 2 * Double.pi * Double(k) / Double(ringSamplesAround)
                ring.append(SIMD2(r * cos(a), r * sin(a)))
            }
        }
        let here = ring.map { luma(c + $0) }
        var best: (score: Double, p: SIMD2<Double>)?, nearest: (d: Double, p: SIMD2<Double>)?
        for d in sourceDistances {
            for k in 0..<sourceAngles {
                let a = 2 * Double.pi * Double(k) / Double(sourceAngles), p = c + SIMD2(cos(a), sin(a)) * d * R
                if p.x >= m, p.x <= w - m, p.y >= m, p.y <= h - m {
                    var sum = 0.0
                    for (o, v) in zip(ring, here) { let e = luma(p + o) - v; sum += e * e }
                    let score = sum / Double(ring.count) + distancePenalty * d
                    if best == nil || score < best!.score { best = (score, p) }
                } else if p.x >= 0, p.x <= w, p.y >= 0, p.y <= h, nearest == nil || d < nearest!.d {
                    nearest = (d, p)
                }
            }
        }
        var p = best?.p ?? nearest?.p ?? c
        if best == nil {        // keep the disc inside where the picture is big enough to hold it
            if w > 2 * m { p.x = min(max(p.x, m), w - m) }
            if h > 2 * m { p.y = min(max(p.y, m), h - m) }
        }
        return SIMD2(min(max(p.x / w, 0), 1), min(max(p.y / h, 0), 1))
    }

    /// Small dark specks that differ sharply from a smooth surround: x, y and radius, deepest first, at most `maxDust`.
    public static func dust(in img: LumaImage) -> [SIMD3<Double>] {
        let w = img.width, h = img.height, long = Double(max(w, h)), margin = edgeMargin * long
        let blurred = blur(img), res = (0..<w * h).map { img.values[$0] - blurred[$0] }
        func r(_ x: Int, _ y: Int) -> Float { res[min(max(y, 0), h - 1) * w + min(max(x, 0), w - 1)] }
        var found: [(depth: Float, spot: SIMD3<Double>)] = []
        for y in 0..<h {
            for x in 0..<w {
                let v = res[y * w + x]
                guard v <= Float(minResidual), Double(x) > margin, Double(x) < Double(w) - margin, Double(y) > margin, Double(y) < Double(h) - margin
                else { continue }
                var isMin = true
                scan: for dy in -localMinHalf...localMinHalf { for dx in -localMinHalf...localMinHalf where (dx != 0 || dy != 0) {
                    if r(x + dx, y + dy) <= v { isMin = false; break scan }
                } }
                guard isMin, deviation(img, x, y) <= maxRingDeviation else { continue }
                let blob = blobRadius(res, w, h, x, y, v)
                guard blob >= minBlobRadius else { continue }
                let radius = min(max(radiusScale * blob / long, radiusRange.lowerBound), radiusRange.upperBound)
                found.append((v, SIMD3((Double(x) + 0.5) / Double(w), (Double(y) + 0.5) / Double(h), radius)))
            }
        }
        return found.sorted { $0.depth < $1.depth }.prefix(maxDust).map(\.spot)
    }

    /// Separable Gaussian, edges clamped.
    private static func blur(_ img: LumaImage) -> [Float] {
        let w = img.width, h = img.height, reach = Int((3 * blurSigma).rounded(.up))
        var k = (-reach...reach).map { Float(exp(-Double($0 * $0) / (2 * blurSigma * blurSigma))) }
        let total = k.reduce(0, +); k = k.map { $0 / total }
        var tmp = [Float](repeating: 0, count: w * h), out = tmp
        for y in 0..<h { for x in 0..<w {
            var s: Float = 0
            for i in -reach...reach { s += k[i + reach] * img.at(x + i, y) }
            tmp[y * w + x] = s
        } }
        for y in 0..<h { for x in 0..<w {
            var s: Float = 0
            for i in -reach...reach { s += k[i + reach] * tmp[min(max(y + i, 0), h - 1) * w + x] }
            out[y * w + x] = s
        } }
        return out
    }

    /// Standard deviation of luma on the ring `ringNear`...`ringFar` px around (x, y).
    private static func deviation(_ img: LumaImage, _ x: Int, _ y: Int) -> Double {
        var n = 0.0, sum = 0.0, sq = 0.0, e = Int(ringFar.rounded(.up))
        for dy in -e...e { for dx in -e...e {
            let d = hypot(Double(dx), Double(dy)), px = x + dx, py = y + dy
            guard d >= ringNear, d <= ringFar, px >= 0, px < img.width, py >= 0, py < img.height else { continue }
            let v = Double(img.values[py * img.width + px]); n += 1; sum += v; sq += v * v
        } }
        guard n > 0 else { return 0 }
        return sqrt(max(sq / n - (sum / n) * (sum / n), 0))
    }

    /// The mean distance, over `blobDirections` directions, at which the residual rises above half its minimum.
    private static func blobRadius(_ res: [Float], _ w: Int, _ h: Int, _ x: Int, _ y: Int, _ minimum: Float) -> Double {
        var total = 0.0
        for k in 0..<blobDirections {
            let a = 2 * Double.pi * Double(k) / Double(blobDirections), dx = cos(a), dy = sin(a)
            var t = blobStep
            while t < blobReach {
                let px = Int((Double(x) + 0.5 + dx * t).rounded(.down)), py = Int((Double(y) + 0.5 + dy * t).rounded(.down))
                if px < 0 || px >= w || py < 0 || py >= h || res[py * w + px] > minimum / 2 { break }
                t += blobStep
            }
            total += t
        }
        return total / Double(blobDirections)
    }
}
