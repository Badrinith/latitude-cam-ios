/// A film look: a tone curve around mid grey, a highlight shoulder and a colour balance.
public struct FilmStock: Sendable, Equatable {
    public let id: String, name: String
    public let contrast: Double          // slope at mid grey, 1 = neutral
    public let shoulder: Double          // white point in multiples of mid grey; larger keeps more highlight
    public let gains: SIMD3<Double>      // colour balance, 1,1,1 = neutral

    public static let neutral200 = FilmStock(id: "neutral-200", name: "Neutral 200", contrast: 1, shoulder: 16.7, gains: SIMD3(1, 1, 1))

    /// Unknown ids give neutral200, so a recipe from a newer build still renders.
    public static func stock(id: String) -> FilmStock {
        [neutral200].first { $0.id == id } ?? neutral200
    }
}
