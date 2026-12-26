import simd

public enum FilmFamily: String, CaseIterable, Sendable {
    case negative = "Colour negative", cinema = "Cinema", slide = "Slide", blackAndWhite = "Black & white", instant = "Instant", lut = "LUTs", own = "Your LUTs"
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
    /// How each `MixerBand`, in order, moves by itself: degrees round the OKLCH circle, chroma and lightness as fractions. Empty is none.
    /// It gives a hue its own colour and depth, which gains and a saturation cannot: olive greens, dense skies, skin left true.
    public let hues: [SIMD3<Double>]
    public let shoulder: Double          // white point in multiples of mid grey; larger keeps more highlight
    public let model: FilmModel?         // nil unless a passed, valid model of the real film ships for this stock
    public let lut: LUT?                 // on the finished picture, after the film's own curve

    init(id: String, name: String, contrast: Double, shoulder: Double, gains: SIMD3<Double>,
         family: FilmFamily = .negative, character: String = "", saturation: Double = 1,
         shadowTint: SIMD3<Double> = .zero, highlightTint: SIMD3<Double> = .zero, fade: Double = 0,
         mono: SIMD3<Double>? = nil, grain: Double = 0.18, halation: Double = 0, hues: [SIMD3<Double>] = [], model: FilmModel? = nil, lut: LUT? = nil) {
        self.id = id; self.name = name; self.family = family; self.character = character
        self.gains = gains; self.contrast = contrast; self.saturation = saturation
        self.shadowTint = shadowTint; self.highlightTint = highlightTint; self.fade = fade
        self.mono = mono; self.grain = grain; self.halation = halation; self.hues = hues; self.shoulder = shoulder; self.model = model; self.lut = lut
    }

    /// One row in the mockup's order; grain and halation as the mockup gives them, 0...100.
    private init(_ name: String, _ family: FilmFamily, _ gains: SIMD3<Double>, _ contrast: Double, _ saturation: Double,
                 _ shadowTint: SIMD3<Double>, _ highlightTint: SIMD3<Double>, _ fade: Double, _ mono: SIMD3<Double>?,
                 _ grain: Double, _ halation: Double, _ character: String, shoulder: Double = 8, _ hues: [SIMD3<Double>] = []) {
        self.init(id: name.lowercased().replacingOccurrences(of: " ", with: "-"), name: name, contrast: contrast, shoulder: shoulder,
                  gains: gains, family: family, character: character, saturation: saturation, shadowTint: shadowTint,
                  highlightTint: highlightTint, fade: fade, mono: mono, grain: grain / 100, halation: halation / 100, hues: hues)
    }

    /// The 24 stocks before any model is attached.
    static let base: [FilmStock] = [
        FilmStock("Neutral 200", .negative, [1, 1, 1], 1, 1, [0, 0, 0], [0, 0, 0], 0, nil, 18, 0, "Film-Prograph's own clean base"),
        FilmStock("Petal 160", .negative, [1.13, 1.1, 1.07], 0.9, 0.93, [0, 0.002, 0.004], [0.02, 0.005, -0.005], 0.04, nil, 10, 0, "Soft contrast, gentle and a little warm", shoulder: 14,
                  [[3, 0.17, 0.06], [0, 0.15, 0.13], [-1, 0.06, 0.04], [-3, -0.01, 0.04], [-3, 0, 0.06], [-6, 0.08, 0.06], [-4, 0.11, 0.01], [-1, 0.12, 0.01]]),
        FilmStock("Blush 400", .negative, [1.12, 1.05, 0.95], 1, 1.04, [-0.004, 0.002, 0.006], [0.035, 0.018, -0.03], 0.03, nil, 22, 0, "Warm pastel colour with open shadows", shoulder: 12,
                  [[-1, 0.02, 0], [0, 0.01, 0.08], [-3, -0.06, 0.02], [-1, -0.19, 0.03], [0, -0.1, 0.05], [-8, -0.05, 0.05], [-8, -0.04, 0.01], [-4, -0.01, 0]]),
        FilmStock("Harvest 200", .negative, [1.09, 1.03, 0.89], 1.05, 1.06, [0.008, 0.003, -0.004], [0.04, 0.025, -0.03], 0.04, nil, 24, 0, "Golden and saturated, like sunny snapshots", shoulder: 9,
                  [[-2, -0.05, -0.01], [0, -0.07, 0.02], [-2, 0.06, 0.01], [-1, -0.22, 0], [7, -0.16, 0.01], [-3, 0.03, -0.02], [-9, 0.06, 0.01], [-10, -0.05, 0]]),
        FilmStock("Ember 400", .negative, [1.08, 1.01, 0.94], 1.1, 1.12, [0.002, 0, 0.003], [0.015, 0.003, -0.01], 0, nil, 32, 0, "Punchy, warm colour with bold grain",
                  [[-1, -0.04, -0.05], [2, -0.08, -0.01], [1, -0.01, -0.01], [1, -0.14, -0.04], [1, -0.03, -0.02], [-4, 0.03, -0.04], [-6, -0.04, -0.02], [-5, -0.09, -0.03]]),
        FilmStock("Fern 400", .negative, [0.98, 1.03, 0.97], 1.08, 1.12, [-0.01, 0.008, 0.003], [0.01, 0.015, 0], 0.01, nil, 26, 0, "Leans green, with cool shadows",
                  [[0, -0.03, -0.05], [-5, -0.13, 0], [-7, -0.2, -0.09], [6, -0.27, -0.1], [3, -0.19, -0.07], [2, -0.19, -0.1], [0, -0.19, -0.07], [-3, -0.2, -0.05]]),
        FilmStock("Seaglass 400", .negative, [1.04, 1.12, 1.11], 0.88, 0.94, [-0.012, 0.01, 0.012], [0, 0.012, 0.012], 0.08, nil, 20, 0, "Airy pastels with cyan-green shadows", shoulder: 14,
                  [[0, 0.24, 0.12], [-5, 0.18, 0.16], [-3, -0.07, 0.08], [7, -0.08, 0.07], [-2, 0.04, 0.08], [-4, -0.02, 0.08], [1, -0.03, 0.08], [5, 0.06, 0.1]]),
        FilmStock("Prism 100", .negative, [0.99, 1, 1.02], 1.15, 1.22, [-0.004, 0, 0.004], [0, 0, 0], 0, nil, 8, 0, "Very fine grain, saturated and crisp",
                  [[-2, 0.02, -0.07], [1, -0.05, -0.03], [-1, -0.05, 0], [1, -0.16, -0.05], [-3, 0.03, -0.06], [-2, -0.09, -0.08], [1, -0.11, -0.04], [2, -0.13, -0.03]]),
        FilmStock("Fjord 100", .negative, [1, 1, 1], 1.04, 1, [0, 0, 0], [0, 0, 0], 0, nil, 6, 0, "Calm, true colour with a long, soft highlight", shoulder: 12,
                  [[0, 0.01, 0.01], [0, -0.01, 0.03], [0, -0.02, 0], [0, -0.04, 0], [0, -0.01, 0], [0, 0.02, -0.02], [0, 0.03, 0], [0, -0.01, 0]]),
        FilmStock("Marquee 250", .cinema, [1.07, 1.05, 0.99], 0.92, 0.88, [-0.014, 0.004, 0.008], [0.045, 0.025, -0.035], 0.06, nil, 20, 0, "A motion-picture look with a soft roll-off", shoulder: 12,
                  [[2, 0.21, -0.1], [0, 0.18, 0.01], [-3, 0.08, -0.04], [-2, -0.13, -0.14], [1, 0.06, -0.1], [-6, 0.11, -0.16], [-5, 0.06, -0.11], [-3, 0.04, -0.07]]),
        FilmStock("Neon 500", .cinema, [0.89, 1, 1.13], 1.04, 1.1, [-0.02, 0.01, 0.014], [0.05, 0.01, -0.015], 0.05, nil, 34, 60, "Night-city cine stock: cool, with a red glow round lights", shoulder: 12,
                  [[2, 0.35, 0.03], [-3, 0.17, 0.06], [-6, -0.17, 0.02], [4, -0.18, -0.08], [-3, 0.08, -0.02], [-4, -0.09, -0.05], [7, -0.18, -0.05], [11, 0.08, 0.03]]),
        FilmStock("Canyon 50", .slide, [0.98, 0.97, 0.98], 1.25, 1.28, [0, 0, 0.002], [0, 0, 0], 0, nil, 6, 0, "Deep saturation and contrast, for landscapes", shoulder: 6,
                  [[-1, -0.08, -0.07], [3, -0.07, -0.04], [0, 0.02, -0.01], [3, -0.06, -0.1], [2, 0.18, -0.1], [5, -0.1, -0.1], [3, -0.15, -0.06], [0, -0.15, -0.05]]),
        FilmStock("Atlas 100", .slide, [1, 1, 1.01], 1.12, 1.04, [0, 0, 0.001], [0, 0, 0], 0, nil, 8, 0, "A neutral, accurate slide", shoulder: 7.5,
                  [[1, -0.05, -0.03], [3, -0.01, -0.01], [0, 0.07, -0.05], [3, -0.18, -0.09], [-1, -0.09, -0.03], [0, -0.13, -0.03], [1, -0.11, 0], [0, -0.1, 0]]),
        FilmStock("Glacier 100", .slide, [0.96, 1, 1.08], 1.1, 1.1, [-0.004, 0, 0.004], [-0.005, 0.005, 0.01], 0, nil, 8, 0, "Clean and cool, with crisp blues",
                  [[3, 0.03, -0.02], [1, -0.01, 0], [-3, 0, 0], [-1, -0.06, -0.05], [-3, 0.06, -0.07], [3, -0.07, -0.09], [5, -0.11, -0.04], [6, -0.1, -0.02]]),
        FilmStock("Crimson 64", .slide, [0.98, 0.93, 0.87], 1.22, 1.04, [0, 0, 0.002], [0.02, 0.012, -0.015], 0, nil, 10, 0, "Rich reds and deep, dense shadows", shoulder: 7,
                  [[-4, -0.09, -0.14], [2, -0.19, -0.04], [0, -0.04, -0.01], [-2, -0.33, -0.11], [2, -0.15, -0.08], [-4, -0.13, -0.15], [-6, -0.16, -0.1], [-9, -0.2, -0.05]]),
        FilmStock("Courier 200", .slide, [1, 0.99, 0.98], 1.14, 0.8, [0, 0.001, 0.003], [0.006, 0.003, -0.004], 0, nil, 18, 0, "Muted and firm, for streets and stories", shoulder: 11,
                  [[3, -0.12, -0.12], [4, -0.08, -0.03], [-2, -0.05, -0.08], [-4, -0.18, -0.11], [-3, -0.08, -0.08], [-8, -0.2, -0.1], [-3, -0.19, -0.06], [-1, -0.19, -0.06]]),
        FilmStock("Boulevard 160", .slide, [1.01, 0.99, 0.97], 1.15, 1.1, [0, 0, 0.002], [0.008, 0.002, -0.006], 0, nil, 14, 0, "Dense, glowing colour with crisp contrast", shoulder: 6,
                  [[2, -0.06, -0.06], [2, -0.12, -0.02], [4, -0.07, 0], [1, -0.11, -0.04], [6, 0.05, -0.06], [0, -0.04, -0.07], [-1, -0.07, -0.05], [-2, -0.09, -0.03]]),
        FilmStock("Grit 400", .blackAndWhite, [1.365, 0.927, 0.585], 1.22, 0, [0, 0, 0], [0, 0, 0], 0, [1, 1, 1], 40, 0, "Gritty, contrasty reportage", shoulder: 7),
        FilmStock("Slate 400", .blackAndWhite, [1.18, 0.81, 2.14], 1.02, 0, [0, 0, 0], [0, 0, 0], 0.05, [1, 1, 1], 32, 0, "Flexible mid-contrast with long greys", shoulder: 11),
        FilmStock("Silk 100", .blackAndWhite, [1.05, 0.896, 1.77], 1.1, 0, [0, 0, 0], [0, 0, 0], 0, [1, 1, 1], 8, 0, "Very fine grain and smooth tones", shoulder: 9),
        FilmStock("Onyx 100", .blackAndWhite, [2.035, 0.740, 0.278], 1.16, 0, [0, 0, 0], [0, 0, 0], 0, [0.98, 1, 1.02], 10, 0, "Deep blacks and crisp detail", shoulder: 7),
        FilmStock("Umber 100", .blackAndWhite, [1, 1, 1], 1.04, 0, [0, 0, 0], [0, 0, 0], 0.06, [1.14, 0.98, 0.8], 14, 0, "A warm-toned print", shoulder: 10),
        FilmStock("Snap 640", .instant, [1.0, 1.04, 1.03], 0.9, 0.86, [0.006, 0.016, 0.024], [0.03, 0.03, 0], 0.2, nil, 16, 0, "Faded and soft, a little cyan",
                  [[2, 0.12, 0.02], [-2, 0.12, 0.06], [-2, -0.01, 0], [2, -0.08, 0], [0, 0.06, 0], [-5, -0.01, 0], [-1, -0.09, 0], [2, -0.05, 0.01]]),
        FilmStock("Snap Cream", .instant, [1.09, 1.03, 0.94], 0.92, 0.9, [0.025, 0.012, 0], [0.04, 0.03, -0.02], 0.2, nil, 16, 0, "Faded, with a cream cast",
                  [[1, 0.04, 0], [1, 0.05, 0.03], [0, 0.04, 0.03], [0, -0.06, 0], [1, -0.03, 0.02], [-4, 0, 0.01], [-5, -0.03, 0.01], [-3, -0.01, 0.01]]),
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
                         grain: grain, halation: halation, hues: hues, model: m, lut: lut)
    }

    /// The highlight shoulder at a film strength: Neutral's own at 0.
    func shoulder(at strength: Double) -> Double { 8 + (shoulder - 8) * strength }

    /// The bands the develop shader reads: centre and turn in radians, then the chroma and lightness shifts, by `strength`.
    func bands(strength: Double) -> [SIMD4<Float>] {
        zip(MixerBand.allCases, hues).map { band, h in
            SIMD4(Float(band.hue * .pi / 180), Float(h.x * .pi / 180 * strength), Float(h.y * strength), Float(h.z * strength))
        }
    }

    /// A linear Display P3 colour with this film's own hues, at full strength: the CPU copy of the shader's step.
    public func turned(_ rgb: SIMD3<Float>) -> SIMD3<Float> {
        let bands = bands(strength: 1), lab = OKLab.lab(rgb), chroma = hypot(lab.y, lab.z)
        guard !bands.isEmpty, chroma > 0 else { return rgb }
        func smooth(_ x: Float) -> Float { let t = min(max(x, 0), 1); return t * t * (3 - 2 * t) }
        var h = atan2(lab.z, lab.y)
        let round = 2 * Float.pi, at = h < bands[0].x ? h + round : h
        let i = bands.lastIndex { $0.x <= at } ?? 0
        let lo = bands[i], hi = bands[(i + 1) % bands.count], end = i == bands.count - 1 ? hi.x + round : hi.x
        let shift = (lo + (hi - lo) * smooth((at - lo.x) / (end - lo.x)))
        h += shift.y
        let c = chroma * (1 + shift.z)
        return simd_max(OKLab.p3(SIMD3(lab.x * (1 + shift.w * smooth(chroma / 0.18)), c * cos(h), c * sin(h))), .zero)
    }

    public static let neutral200 = all[0]

    /// Unknown ids give neutral200, so a recipe from a newer build, or with a LUT this phone does not have, still renders.
    public static func stock(id: String) -> FilmStock {
        all.first { $0.id == id } ?? luts.first { $0.id == id } ?? brought(id) ?? neutral200
    }
}

extension FilmSetting {
    /// The setting a freshly picked stock starts at: full strength and the stock's own grain.
    public static func picking(_ stock: FilmStock) -> FilmSetting {
        FilmSetting(stockID: stock.id, strength: 1, grain: stock.grain, grainSize: 0.4, fade: 0, push: 0)
    }
}
