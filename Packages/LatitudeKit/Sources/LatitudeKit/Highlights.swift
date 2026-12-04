import Metal

/// How much of a frame the sensor clipped, read from its RAW, and what that says about the meter's limit.
public enum Highlights {
    /// The share of pixels with a clipped channel. A channel's clipped pixels are those at or above 0.995 of its maximum,
    /// counted only when they are at least 0.05 % of the image (a lone hot pixel is not clipping).
    public static func lost(red: [Float], green: [Float], blue: [Float]) -> Double {
        let n = min(red.count, green.count, blue.count)
        guard n > 0 else { return 0 }
        let planes = [red, green, blue]
        var cuts: [Float?] = [nil, nil, nil]
        for (i, p) in planes.enumerated() {
            guard let m = p.prefix(n).max(), m > 0, p.prefix(n).lazy.filter({ $0 >= 0.995 * m }).count * 2000 >= n else { continue }
            cuts[i] = 0.995 * m
        }
        var lost = 0
        for j in 0..<n where (0..<3).contains(where: { i in cuts[i].map { planes[i][j] >= $0 } ?? false }) { lost += 1 }
        return Double(lost) / Double(n)
    }

    /// `lost` of a decoded linear image, read back to the CPU.
    public static func lost(of image: LinearImage) -> Double {
        let t = image.texture, n = t.width * t.height
        guard n > 0, t.pixelFormat == .rgba16Float else { return 0 }
        var px = [Float16](repeating: 0, count: n * 4)
        px.withUnsafeMutableBytes { t.getBytes($0.baseAddress!, bytesPerRow: t.width * 8, from: MTLRegionMake2D(0, 0, t.width, t.height), mipmapLevel: 0) }
        func plane(_ c: Int) -> [Float] { (0..<n).map { px[$0 * 4 + c].isNaN ? 0 : Float(px[$0 * 4 + c]) } }
        return lost(red: plane(0), green: plane(1), blue: plane(2))
    }

    /// The stop at which the share of the histogram at or above it equals `lost`, walking down from the top bin: the lower edge
    /// of the bin where the running share first reaches `lost`. Nil when `lost` is under 0.1 % or the histogram holds less than `lost`; clamped to 1...4 stops.
    public static func limit(bins: [Double], lowestStop: Double, binWidth: Double, lost: Double) -> Double? {
        guard lost >= 0.001 else { return nil }
        var share = 0.0
        for i in bins.indices.reversed() {
            share += bins[i]
            // the tolerance covers shares that came from Float bins
            if share >= lost - 1e-6 { return min(4, max(1, lowestStop + Double(i) * binWidth)) }
        }
        return nil   // the histogram holds less than `lost` in all (an empty meter, say): it says nothing
    }
}
