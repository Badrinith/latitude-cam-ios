/// The white balance that makes a held grey card neutral.
public enum GreyCard {
    /// Device gains that make `centre` (linear RGB of the card, seen under `current` gains) neutral, the smallest being 1.
    /// Nil when the card is too dark, clipped, not grey enough, or the result needs more than `maxGain`.
    public static func gains(current: SIMD3<Double>, centre: SIMD3<Double>, maxGain: Double) -> SIMD3<Double>? {
        guard centre.y >= 0.02, centre.max() < 0.95, centre.x > 0, centre.z > 0 else { return nil }
        let rr = centre.y / centre.x, rb = centre.y / centre.z
        guard (0.25...4).contains(rr), (0.25...4).contains(rb) else { return nil }
        let g = SIMD3(current.x * rr, current.y, current.z * rb)
        let out = g / g.min()
        return out.max() <= maxGain ? out : nil
    }
}
