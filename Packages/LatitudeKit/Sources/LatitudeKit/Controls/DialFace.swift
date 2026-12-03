import Foundation

/// One tick on the dial's rim.
public struct DialTick: Sendable, Equatable {
    public let angle: Double        // radians, screen convention (y down), where the tick sits on the ring
    public let isWhole: Bool
    public let label: String?       // numerals only on whole stops, and hidden near the index
    public let fade: Double         // 0...1 opacity multiplier toward the ends of the visible arc
    public let isSelected: Bool
}

/// Where the dial's ticks and numerals go. Geometry only.
public enum DialFace {
    public static let teeth = 128                                   // knurl teeth around the full circle

    /// Degrees either side of the index: 78 half, 40 quarter.
    public static func visibleSpan(_ shape: DialShape) -> Double { shape == .half ? 78 : 40 }

    /// The ticks to draw for a ladder whose rim is turned by `rotation` degrees (DialModel.rotation), about an index at `index` radians.
    /// `turn` (DialModel.turn) settles an exact half-step tie toward the stop the finger is heading for, where DialModel will come to rest;
    /// the rotation alone cannot tell, since half a step past one stop is half a step short of the next.
    public static func ticks(ladder: Ladder, rotation: Double, index: Double, shape: DialShape, turn: Double = 0) -> [DialTick] {
        guard rotation.isFinite, index.isFinite else { return [] }
        let span = visibleSpan(shape)
        let offsets = ladder.stops.indices.map { Double($0) * ladder.degreesPerStop + rotation }   // degrees from the index
        func rank(_ i: Int) -> (Double, Int) { (abs(offsets[i]), offsets[i] * turn > 0 ? 0 : 1) }
        guard let selected = offsets.indices.min(by: { rank($0) < rank($1) }) else { return [] }
        return ladder.stops.indices.compactMap { i in
            let o = offsets[i], stop = ladder.stops[i]
            guard abs(o) <= span else { return nil }
            // The selected value is drawn at the index, so whole-stop numerals within 14 degrees of it give way; the automatic stop always shows.
            let shown = i == selected || i == ladder.autoIndex || (stop.isWhole && abs(o) > 14)
            return DialTick(angle: index + o * .pi / 180, isWhole: stop.isWhole, label: shown ? stop.label : nil,
                            fade: 1 - pow(abs(o) / span, 3), isSelected: i == selected)
        }
    }
}
