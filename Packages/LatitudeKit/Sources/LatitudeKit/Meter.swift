import Metal

public struct MeterReading: Sendable, Equatable {
    public static let lowestStop = -8.0, highestStop = 6.0, binsPerStop = 4
    /// 56 quarter-stop bins from lowestStop upward, each centred on its stop; each is the share of the frame, summing to 1.
    public let bins: [Float]
    /// Share of the frame at or above the sensor's limit.
    public let lost: Double
    /// Mean linear RGB of the central square (1/6 of the short edge); nil when there was no frame.
    public let centre: SIMD3<Double>?
    public static let empty = MeterReading(bins: [Float](repeating: 0, count: 56), lost: 0, centre: nil)
    public init(bins: [Float], lost: Double, centre: SIMD3<Double>?) { self.bins = bins; self.lost = lost; self.centre = centre }
}

public enum MeterZone: Sendable, Equatable { case crushed, deepShadow, shadow, midGrey, light, oneOver, nearLimit, lost }

public struct Meter: Sendable {
    private let gpu: GPU
    public init(gpu: GPU) { self.gpu = gpu }

    /// `linear`: linear light in the working space, mid grey at 0.18. `limit`: stops above mid grey where the sensor clips.
    /// Samples at most 64 x 64 points, so it is cheap enough for every few frames. The texture must be finished (not mid-render).
    public func read(_ linear: MTLTexture, limit: Double = 3.3) -> MeterReading {
        let w = linear.width, h = linear.height
        let nx = min(64, w), ny = min(64, h)
        guard nx > 0, ny > 0, linear.pixelFormat == .rgba16Float else { return .empty }
        let binCount = MeterReading.empty.bins.count
        var counts = [Int](repeating: 0, count: binCount)
        var counted = 0, lost = 0
        // One row read per sampled row, not one read per pixel: 64 reads instead of 4,096, the same samples.
        var row = [Float16](repeating: 0, count: w * 4)
        for j in 0..<ny {
            let y = (2 * j + 1) * h / (2 * ny)
            row.withUnsafeMutableBytes { linear.getBytes($0.baseAddress!, bytesPerRow: w * 8, from: MTLRegionMake2D(0, y, w, 1), mipmapLevel: 0) }
            for i in 0..<nx {
                let x = (2 * i + 1) * w / (2 * nx)
                let b = 0.2126 * Double(row[x * 4]) + 0.7152 * Double(row[x * 4 + 1]) + 0.0722 * Double(row[x * 4 + 2])
                if b.isNaN { continue }
                counted += 1
                guard b > 0 else { counts[0] += 1; continue }
                let stop = log2(b / 0.18)         // +infinity stays +infinity, so it lands in the last bin and counts as lost
                let bin = ((stop - MeterReading.lowestStop) * Double(MeterReading.binsPerStop)).rounded()
                counts[bin.isNaN ? 0 : Int(min(max(bin, 0), Double(binCount - 1)))] += 1
                if stop >= limit { lost += 1 }
            }
        }
        guard counted > 0 else { return .empty }
        return MeterReading(bins: counts.map { Float($0) / Float(counted) }, lost: Double(lost) / Double(counted), centre: centreMean(linear))
    }

    /// Samples the central square on an even grid of at most 32 x 32 points.
    private func centreMean(_ t: MTLTexture) -> SIMD3<Double>? {
        let side = max(1, min(t.width, t.height) / 6), x0 = (t.width - side) / 2, y0 = (t.height - side) / 2, n = min(32, side)
        var row = [Float16](repeating: 0, count: side * 4), sum = SIMD3<Double>(), counted = 0.0
        for j in 0..<n {
            let y = y0 + (2 * j + 1) * side / (2 * n)
            row.withUnsafeMutableBytes { t.getBytes($0.baseAddress!, bytesPerRow: side * 8, from: MTLRegionMake2D(x0, y, side, 1), mipmapLevel: 0) }
            for i in 0..<n {
            let x = (2 * i + 1) * side / (2 * n)
            let v = SIMD3(Double(row[x * 4]), Double(row[x * 4 + 1]), Double(row[x * 4 + 2]))
            if v.x.isFinite, v.y.isFinite, v.z.isFinite { sum += v; counted += 1 }
            }
        }
        return counted > 0 ? sum / counted : nil
    }

    public static func zone(stop: Double, limit: Double = 3.3) -> MeterZone {
        if stop >= limit { return .lost }
        switch stop {
        case ..<(-5): return .crushed
        case ..<(-3): return .deepShadow
        case ..<(-0.45): return .shadow
        case ..<0.45: return .midGrey
        case ..<1: return .light
        case ..<2.3: return .oneOver
        default: return .nearLimit
        }
    }
}
