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
    public let shoulder: Double          // white point in multiples of mid grey; larger keeps more highlight
    public let model: FilmModel?         // nil unless a passed, valid model of the real film ships for this stock

    init(id: String, name: String, contrast: Double, shoulder: Double, gains: SIMD3<Double>,
         family: FilmFamily = .negative, character: String = "", saturation: Double = 1,
         shadowTint: SIMD3<Double> = .zero, highlightTint: SIMD3<Double> = .zero, fade: Double = 0,
         mono: SIMD3<Double>? = nil, grain: Double = 0.18, halation: Double = 0, model: FilmModel? = nil) {
        self.id = id; self.name = name; self.family = family; self.character = character
        self.gains = gains; self.contrast = contrast; self.saturation = saturation
        self.shadowTint = shadowTint; self.highlightTint = highlightTint; self.fade = fade
        self.mono = mono; self.grain = grain; self.halation = halation; self.shoulder = shoulder; self.model = model
    }

    /// One row in the mockup's order; grain and halation as the mockup gives them, 0...100.
    private init(_ name: String, _ family: FilmFamily, _ gains: SIMD3<Double>, _ contrast: Double, _ saturation: Double,
                 _ shadowTint: SIMD3<Double>, _ highlightTint: SIMD3<Double>, _ fade: Double, _ mono: SIMD3<Double>?,
                 _ grain: Double, _ halation: Double, _ character: String) {
        self.init(id: name.lowercased().replacingOccurrences(of: " ", with: "-"), name: name, contrast: contrast, shoulder: 8,
                  gains: gains, family: family, character: character, saturation: saturation, shadowTint: shadowTint,
                  highlightTint: highlightTint, fade: fade, mono: mono, grain: grain / 100, halation: halation / 100)
    }

    /// The 21 stocks before any model is attached.
    static let base: [FilmStock] = [
        FilmStock("Neutral 200", .negative, [1, 1, 1], 1, 1, [0, 0, 0], [0, 0, 0], 0, nil, 18, 10, "Film-Prograph's own clean base"),
        FilmStock("Petal 160", .negative, [1.03, 1, 0.95], 0.9, 0.9, [0, 0.005, 0.01], [0.03, 0.01, -0.01], 0.06, nil, 12, 12, "Soft contrast, gentle and a little warm"),
        FilmStock("Blush 400", .negative, [1.05, 1, 0.93], 0.94, 0.95, [-0.005, 0.005, 0.015], [0.04, 0.02, -0.02], 0.05, nil, 22, 18, "Warm pastel colour with open shadows"),
        FilmStock("Harvest 200", .negative, [1.1, 1.02, 0.85], 1.05, 1.12, [0.02, 0.01, -0.02], [0.05, 0.03, -0.04], 0.05, nil, 24, 20, "Golden and saturated, like sunny snapshots"),
        FilmStock("Ember 400", .negative, [1.09, 1, 0.92], 1.1, 1.2, [0.01, 0, 0.01], [0.03, 0.01, -0.02], 0, nil, 32, 16, "Punchy, warm colour with bold grain"),
        FilmStock("Fern 400", .negative, [0.97, 1.04, 0.98], 1.04, 1.05, [-0.01, 0.015, 0.01], [0.01, 0.02, 0], 0.02, nil, 26, 14, "Leans green, with cool shadows"),
        FilmStock("Seaglass 400", .negative, [0.96, 1.02, 1.03], 0.9, 0.88, [-0.02, 0.02, 0.03], [0, 0.02, 0.02], 0.14, nil, 20, 10, "Airy pastels with cyan-green shadows"),
        FilmStock("Prism 100", .negative, [1.01, 1, 1.01], 1.2, 1.35, [0, 0, 0.01], [0.01, 0, 0], 0, nil, 8, 6, "Very fine grain, saturated and crisp"),
        FilmStock("Marquee 250", .cinema, [1.02, 1, 0.97], 0.92, 0.96, [-0.01, 0.01, 0.03], [0.03, 0.02, -0.01], 0.08, nil, 20, 30, "A motion-picture look with a soft roll-off"),
        FilmStock("Neon 500", .cinema, [0.86, 0.97, 1.22], 0.95, 1, [-0.02, 0.01, 0.05], [0.02, 0.02, 0.02], 0.08, nil, 34, 60, "Night-city cine stock: cool, with a red glow round lights"),
        FilmStock("Canyon 50", .slide, [1.03, 1.01, 0.98], 1.3, 1.5, [0, 0, 0.02], [0, 0, 0], 0, nil, 6, 4, "Deep saturation and contrast, for landscapes"),
        FilmStock("Atlas 100", .slide, [1, 1, 1.01], 1.16, 1.12, [0, 0, 0.01], [0, 0, 0], 0, nil, 8, 4, "A neutral, accurate slide"),
        FilmStock("Glacier 100", .slide, [0.97, 1, 1.06], 1.18, 1.15, [-0.01, 0, 0.03], [0, 0.01, 0.02], 0, nil, 8, 4, "Clean and cool, with crisp blues"),
        FilmStock("Crimson 64", .slide, [1.08, 0.99, 0.94], 1.26, 1.3, [0.01, 0, 0.01], [0.03, 0.01, -0.02], 0, nil, 10, 8, "Rich reds and deep, dense shadows"),
        FilmStock("Grit 400", .blackAndWhite, [1.365, 0.927, 0.585], 1.22, 0, [0, 0, 0], [0, 0, 0], 0, [1, 1, 1], 40, 10, "Gritty, contrasty reportage"),
        FilmStock("Slate 400", .blackAndWhite, [1, 1, 1], 1.02, 0, [0, 0, 0], [0, 0, 0], 0.05, [1, 1, 1], 32, 8, "Flexible mid-contrast with long greys"),
        FilmStock("Silk 100", .blackAndWhite, [0.498, 0.996, 2.489], 1.1, 0, [0, 0, 0], [0, 0, 0], 0, [1, 1, 1], 8, 4, "Very fine grain and smooth tones"),
        FilmStock("Onyx 100", .blackAndWhite, [2.035, 0.740, 0.278], 1.16, 0, [0, 0, 0], [0, 0, 0], 0, [0.98, 1, 1.02], 10, 4, "Deep blacks and crisp detail"),
        FilmStock("Umber 100", .blackAndWhite, [1, 1, 1], 1, 0, [0, 0, 0], [0, 0, 0], 0.1, [1.12, 1, 0.8], 14, 6, "A warm-toned print"),
        FilmStock("Snap 640", .instant, [0.98, 1.02, 1.04], 0.86, 0.82, [0.02, 0.04, 0.06], [0.04, 0.04, 0], 0.3, nil, 16, 14, "Faded and soft, a little cyan"),
        FilmStock("Snap Cream", .instant, [1.08, 1, 0.9], 0.88, 0.9, [0.05, 0.03, 0], [0.05, 0.04, -0.02], 0.26, nil, 16, 14, "Faded, with a cream cast"),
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
                         grain: grain, halation: halation, model: m)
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
