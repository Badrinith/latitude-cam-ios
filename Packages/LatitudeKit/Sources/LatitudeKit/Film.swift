import simd

public enum FilmFamily: String, CaseIterable, Sendable {
    case negative = "Colour negative", cinema = "Cinema", slide = "Slide", blackAndWhite = "Black & white", instant = "Instant"
}

/// A film look, in the style of a kind of film: a tone curve around mid grey, a highlight shoulder, a colour balance,
/// saturation, shadow and highlight tints, a fade and, for black and white, a mono tint.
public struct FilmStock: Sendable, Equatable, Identifiable {
    public let id: String, name: String, family: FilmFamily, character: String
    public let gains: SIMD3<Double>      // colour balance, 1,1,1 = neutral; for black and white, its colour sensitivity
    public let contrast: Double          // slope at mid grey, 1 = neutral
    public let saturation: Double        // around luminance, 1 = neutral
    public let shadowTint: SIMD3<Double>, highlightTint: SIMD3<Double>
    public let fade: Double              // 0...1
    public let mono: SIMD3<Double>?      // nil for colour; black and white mixes to luminance times this
    public let grain: Double, halation: Double   // 0...1; halation is stored, not yet drawn
    /// Dye crosstalk on linear Display P3 before the balance, rows summing to 1 so greys never move; nil is none.
    /// It turns one hue without the others, which gains and a saturation cannot: olive greens, cyan skies, skin kept off orange.
    public let mix: simd_float3x3?
    public let shoulder: Double          // white point in multiples of mid grey; larger keeps more highlight
    public let model: FilmModel?         // nil unless a passed, valid model of the real film ships for this stock

    init(id: String, name: String, contrast: Double, shoulder: Double, gains: SIMD3<Double>,
         family: FilmFamily = .negative, character: String = "", saturation: Double = 1,
         shadowTint: SIMD3<Double> = .zero, highlightTint: SIMD3<Double> = .zero, fade: Double = 0,
         mono: SIMD3<Double>? = nil, grain: Double = 0.18, halation: Double = 0, mix: simd_float3x3? = nil, model: FilmModel? = nil) {
        self.id = id; self.name = name; self.family = family; self.character = character
        self.gains = gains; self.contrast = contrast; self.saturation = saturation
        self.shadowTint = shadowTint; self.highlightTint = highlightTint; self.fade = fade
        self.mono = mono; self.grain = grain; self.halation = halation; self.mix = mix; self.shoulder = shoulder; self.model = model
    }

    /// One row in the mockup's order; grain and halation as the mockup gives them, 0...100.
    private init(_ name: String, _ family: FilmFamily, _ gains: SIMD3<Double>, _ contrast: Double, _ saturation: Double,
                 _ shadowTint: SIMD3<Double>, _ highlightTint: SIMD3<Double>, _ fade: Double, _ mono: SIMD3<Double>?,
                 _ grain: Double, _ halation: Double, _ character: String, mix: [SIMD3<Float>]? = nil) {
        self.init(id: name.lowercased().replacingOccurrences(of: " ", with: "-"), name: name, contrast: contrast, shoulder: 8,
                  gains: gains, family: family, character: character, saturation: saturation, shadowTint: shadowTint,
                  highlightTint: highlightTint, fade: fade, mono: mono, grain: grain / 100, halation: halation / 100, mix: mix.map { simd_float3x3(rows: $0) })
    }

    /// The 21 stocks before any model is attached.
    static let base: [FilmStock] = [
        FilmStock("Neutral 200", .negative, [1, 1, 1], 1, 1, [0, 0, 0], [0, 0, 0], 0, nil, 18, 0, "Film-Prograph's own clean base"),
        FilmStock("Petal 160", .negative, [1.13, 1.1, 1.07], 0.9, 0.93, [0, 0.002, 0.004], [0.02, 0.005, -0.005], 0.04, nil, 10, 0, "Soft contrast, gentle and a little warm", mix: [[1, 0, 0], [0, 0.95, 0.05], [0, 0.03, 0.97]]),
        FilmStock("Blush 400", .negative, [1.12, 1.05, 0.95], 1, 1.04, [-0.004, 0.002, 0.006], [0.035, 0.018, -0.03], 0.03, nil, 22, 0, "Warm pastel colour with open shadows", mix: [[0.95, 0.08, -0.03], [-0.03, 0.96, 0.07], [0, 0.12, 0.88]]),
        FilmStock("Harvest 200", .negative, [1.09, 1.03, 0.89], 1.05, 1.06, [0.008, 0.003, -0.004], [0.04, 0.025, -0.03], 0.04, nil, 24, 0, "Golden and saturated, like sunny snapshots", mix: [[0.98, 0.04, -0.02], [0, 0.98, 0.02], [0, 0.04, 0.96]]),
        FilmStock("Ember 400", .negative, [1.08, 1.01, 0.94], 1.1, 1.12, [0.002, 0, 0.003], [0.015, 0.003, -0.01], 0, nil, 32, 0, "Punchy, warm colour with bold grain", mix: [[1.03, -0.03, 0], [-0.01, 0.98, 0.03], [0.02, -0.02, 1]]),
        FilmStock("Fern 400", .negative, [0.98, 1.03, 0.97], 1.08, 1.12, [-0.01, 0.008, 0.003], [0.01, 0.015, 0], 0.01, nil, 26, 0, "Leans green, with cool shadows", mix: [[1.08, -0.08, 0], [-0.04, 1.04, 0], [0, 0.14, 0.86]]),
        FilmStock("Seaglass 400", .negative, [1.04, 1.12, 1.11], 0.88, 0.94, [-0.012, 0.01, 0.012], [0, 0.012, 0.012], 0.08, nil, 20, 0, "Airy pastels with cyan-green shadows", mix: [[1.05, -0.05, 0], [0, 0.94, 0.06], [0, 0.16, 0.84]]),
        FilmStock("Prism 100", .negative, [0.99, 1, 1.02], 1.15, 1.22, [-0.004, 0, 0.004], [0, 0, 0], 0, nil, 8, 0, "Very fine grain, saturated and crisp", mix: [[1.1, -0.1, 0], [-0.04, 0.96, 0.08], [0, 0, 1]]),
        FilmStock("Marquee 250", .cinema, [1.07, 1.05, 0.99], 0.92, 0.88, [-0.014, 0.004, 0.008], [0.045, 0.025, -0.035], 0.06, nil, 20, 0, "A motion-picture look with a soft roll-off", mix: [[0.96, 0.04, 0], [0, 0.97, 0.03], [0, 0.14, 0.86]]),
        FilmStock("Neon 500", .cinema, [0.89, 1, 1.13], 1.04, 1.1, [-0.02, 0.01, 0.014], [0.05, 0.01, -0.015], 0.05, nil, 34, 60, "Night-city cine stock: cool, with a red glow round lights", mix: [[1.1, -0.1, 0], [0, 0.92, 0.08], [0, 0.14, 0.86]]),
        FilmStock("Canyon 50", .slide, [0.98, 0.97, 0.98], 1.25, 1.28, [0, 0, 0.002], [0, 0, 0], 0, nil, 6, 0, "Deep saturation and contrast, for landscapes", mix: [[1.03, -0.03, 0], [-0.05, 1.07, -0.02], [0.03, -0.07, 1.04]]),
        FilmStock("Atlas 100", .slide, [1, 1, 1.01], 1.12, 1.04, [0, 0, 0.001], [0, 0, 0], 0, nil, 8, 0, "A neutral, accurate slide"),
        FilmStock("Glacier 100", .slide, [0.96, 1, 1.08], 1.1, 1.1, [-0.004, 0, 0.004], [-0.005, 0.005, 0.01], 0, nil, 8, 0, "Clean and cool, with crisp blues", mix: [[1.02, -0.02, 0], [0, 0.98, 0.02], [0, -0.06, 1.06]]),
        FilmStock("Crimson 64", .slide, [0.98, 0.93, 0.87], 1.22, 1.04, [0, 0, 0.002], [0.02, 0.012, -0.015], 0, nil, 10, 0, "Rich reds and deep, dense shadows", mix: [[1.02, 0.02, -0.04], [-0.05, 0.99, 0.06], [0, 0.08, 0.92]]),
        FilmStock("Grit 400", .blackAndWhite, [1.365, 0.927, 0.585], 1.22, 0, [0, 0, 0], [0, 0, 0], 0, [1, 1, 1], 40, 0, "Gritty, contrasty reportage"),
        FilmStock("Slate 400", .blackAndWhite, [1, 1, 1], 1.02, 0, [0, 0, 0], [0, 0, 0], 0.05, [1, 1, 1], 32, 0, "Flexible mid-contrast with long greys"),
        FilmStock("Silk 100", .blackAndWhite, [0.498, 0.996, 2.489], 1.1, 0, [0, 0, 0], [0, 0, 0], 0, [1, 1, 1], 8, 0, "Very fine grain and smooth tones"),
        FilmStock("Onyx 100", .blackAndWhite, [2.035, 0.740, 0.278], 1.16, 0, [0, 0, 0], [0, 0, 0], 0, [0.98, 1, 1.02], 10, 0, "Deep blacks and crisp detail"),
        FilmStock("Umber 100", .blackAndWhite, [1, 1, 1], 1.04, 0, [0, 0, 0], [0, 0, 0], 0.06, [1.14, 0.98, 0.8], 14, 0, "A warm-toned print"),
        FilmStock("Snap 640", .instant, [1.0, 1.04, 1.03], 0.9, 0.86, [0.006, 0.016, 0.024], [0.03, 0.03, 0], 0.2, nil, 16, 0, "Faded and soft, a little cyan", mix: [[0.94, 0.06, 0], [0, 0.94, 0.06], [0, 0.1, 0.9]]),
        FilmStock("Snap Cream", .instant, [1.09, 1.03, 0.94], 0.92, 0.9, [0.025, 0.012, 0], [0.04, 0.03, -0.02], 0.2, nil, 16, 0, "Faded, with a cream cast", mix: [[0.95, 0.05, 0], [0, 0.98, 0.02], [0, 0.06, 0.94]]),
    ]

    public static let all: [FilmStock] = base.map { $0.attaching(FilmModels.shipped) }

    /// The stock shows the real film's name only when its model passed and the owner cleared it; `id` never changes.
    public var isModelled: Bool { model.map { $0.passed && $0.cleared } ?? false }

    /// This stock with the model for its id from `models`, if any; the lookup is injectable for tests.
    /// A passed and cleared model also gives the stock the real film's name and "Modelled on <name>".
    public func attaching(_ models: [FilmModel]) -> FilmStock {
        guard let m = models.first(where: { $0.stockID == id }) else { return self }
        let real = m.passed && m.cleared
        return FilmStock(id: id, name: real ? m.realName : name, contrast: contrast, shoulder: shoulder, gains: gains, family: family,
                         character: real ? "Modelled on \(m.realName)" : character, saturation: saturation, shadowTint: shadowTint, highlightTint: highlightTint, fade: fade, mono: mono,
                         grain: grain, halation: halation, mix: mix, model: m)
    }

    public static let neutral200 = all[0]

    /// Unknown ids give neutral200, so a recipe from a newer build still renders.
    public static func stock(id: String) -> FilmStock {
        all.first { $0.id == id } ?? neutral200
    }
}

extension FilmSetting {
    /// The setting a freshly picked stock starts at: full strength and the stock's own grain.
    public static func picking(_ stock: FilmStock) -> FilmSetting {
        FilmSetting(stockID: stock.id, strength: 1, grain: stock.grain, grainSize: 0.4, fade: 0, push: 0)
    }
}
