import Foundation

public indirect enum JSONValue: Codable, Equatable, Sendable {
    case null, bool(Bool), number(Double), string(String), array([JSONValue]), object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }
}

public enum RecipeError: Error, Equatable { case notARecipe, fromTheFuture(version: Int) }

public struct FilmSetting: Codable, Equatable, Sendable {
    public var stockID: String      // "neutral-200"
    public var strength: Double     // 0...1
    public var grain: Double        // 0...1
    public var grainSize: Double    // 0...1
    // Format 3. A missing key reads as 0.
    public var fade = 0.0           // 0...1, added to the stock's own fade
    public var push = 0.0           // -2...2 stops, in thirds
    // Format 11. A missing key reads as 0, and 0 is not written.
    public var roughness = 0.0      // 0...1, how broken up the grain is
    /// Film fields this version does not know, kept verbatim; a key named like a known field is dropped on write (known wins).
    public var unknown: [String: JSONValue]

    public init(stockID: String, strength: Double, grain: Double, grainSize: Double, fade: Double = 0, push: Double = 0, roughness: Double = 0,
                unknown: [String: JSONValue] = [:]) {
        self.stockID = stockID; self.strength = strength; self.grain = grain; self.grainSize = grainSize
        self.fade = fade; self.push = push; self.roughness = roughness; self.unknown = unknown
    }

    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ s: String) { stringValue = s }
        init?(stringValue: String) { self.init(stringValue) }
        init?(intValue: Int) { nil }
    }

    /// Lifts the known keys out of an already-decoded JSON object; nil when one is missing or mistyped.
    fileprivate init?(json: JSONValue) {
        guard case .object(var rest) = json,
              case .string(let id)? = rest.removeValue(forKey: "stockID"),
              case .number(let strength)? = rest.removeValue(forKey: "strength"),
              case .number(let grain)? = rest.removeValue(forKey: "grain"),
              case .number(let grainSize)? = rest.removeValue(forKey: "grainSize") else { return nil }
        func optional(_ key: String) -> Double? {
            switch rest.removeValue(forKey: key) {
            case nil: return 0
            case .number(let v)?: return v
            default: return nil
            }
        }
        guard let fade = optional("fade"), let push = optional("push"), let roughness = optional("roughness") else { return nil }
        self.init(stockID: id, strength: strength, grain: grain, grainSize: grainSize, fade: fade, push: push, roughness: roughness, unknown: rest)
    }

    public init(from decoder: Decoder) throws {
        let json = JSONValue.object(try decoder.singleValueContainer().decode([String: JSONValue].self))
        guard let film = FilmSetting(json: json) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "bad film"))
        }
        self = film
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        for (k, v) in unknown { try c.encode(v, forKey: Key(k)) }
        try c.encode(stockID, forKey: Key("stockID"))
        try c.encode(strength, forKey: Key("strength"))
        try c.encode(grain, forKey: Key("grain"))
        try c.encode(grainSize, forKey: Key("grainSize"))
        try c.encode(fade, forKey: Key("fade"))
        try c.encode(push, forKey: Key("push"))
        if roughness != 0 { try c.encode(roughness, forKey: Key("roughness")) }
    }
}

/// The five-point curves of a recipe: y-values at fixed x 0, 1/4, 1/2, 3/4, 1.
public struct ToneCurves: Codable, Equatable, Sendable {
    public static let identity: [Double] = [0, 0.25, 0.5, 0.75, 1]
    public static let neutral = ToneCurves(all: identity, red: identity, green: identity, blue: identity)

    public var all: [Double], red: [Double], green: [Double], blue: [Double]
    /// Curve fields this version does not know, kept verbatim; a key named like a known channel is dropped on write (known wins).
    public var unknown: [String: JSONValue]

    public init(all: [Double], red: [Double], green: [Double], blue: [Double], unknown: [String: JSONValue] = [:]) {
        self.all = all; self.red = red; self.green = green; self.blue = blue; self.unknown = unknown
    }

    public var isIdentity: Bool {
        [all, red, green, blue].allSatisfy { $0 == Self.identity }
    }

    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ s: String) { stringValue = s }
        init?(stringValue: String) { self.init(stringValue) }
        init?(intValue: Int) { nil }
    }

    /// Lifts the known channels out of an already-decoded JSON object; nil when one is missing, mistyped or not five numbers.
    init?(json: JSONValue) {
        guard case .object(var rest) = json else { return nil }
        func channel(_ name: String) -> [Double]? {
            guard case .array(let a)? = rest.removeValue(forKey: name), a.count == 5 else { return nil }
            var out: [Double] = []
            for case .number(let v) in a { out.append(v) }
            return out.count == 5 ? out : nil
        }
        guard let all = channel("all"), let red = channel("red"), let green = channel("green"), let blue = channel("blue") else { return nil }
        self.init(all: all, red: red, green: green, blue: blue, unknown: rest)
    }

    public init(from decoder: Decoder) throws {
        let json = JSONValue.object(try decoder.singleValueContainer().decode([String: JSONValue].self))
        guard let curves = ToneCurves(json: json) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "bad curve"))
        }
        self = curves
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        for (k, v) in unknown { try c.encode(v, forKey: Key(k)) }
        try c.encode(all, forKey: Key("all"))
        try c.encode(red, forKey: Key("red"))
        try c.encode(green, forKey: Key("green"))
        try c.encode(blue, forKey: Key("blue"))
    }
}

public struct Recipe: Codable, Equatable, Sendable {
    public var version: Int                 // RecipeFormat.version when written here
    public var film: FilmSetting
    public var exposure: Double             // stops, -3...3
    // Format 2. Each -1...1; a missing key reads as the default.
    public var contrast = 0.0, highlights = 0.0, shadows = 0.0, whites = 0.0, blacks = 0.0
    public var temperature: Double? = nil   // Kelvin; nil = as shot
    public var tint = 0.0, vibrance = 0.0, saturation = 0.0
    public var curve = ToneCurves.neutral
    // Format 4. A missing key reads as neutral.
    public var mixer = Mixer.neutral
    public var grade = Grade.neutral
    // Format 5. A missing key reads as neutral.
    public var detail = Detail.neutral
    public var optics = Optics()
    // Format 6. A missing key reads as neutral.
    public var crop = Crop()
    // Format 7. A missing key reads as neutral.
    public var effects = Effects()
    // Format 8. A missing key reads as none.
    public var masks: [Mask] = []
    // Format 10. A missing key reads as none.
    public var spots: [RetouchSpot] = []
    // Format 11. A missing key reads as 0, and 0 is not written.
    public var brightness = 0.0     // -1...1, the mid tones alone
    public var mono = 0.0           // 0...1, black and white
    /// Tools this version does not know, kept verbatim; a key named like a known field is dropped on write (known wins).
    public var unknown: [String: JSONValue]

    public init(version: Int, film: FilmSetting, exposure: Double, unknown: [String: JSONValue] = [:]) {
        self.version = version; self.film = film; self.exposure = exposure; self.unknown = unknown
    }

    private static let numberKeys = ["contrast", "highlights", "shadows", "whites", "blacks", "tint", "vibrance", "saturation", "brightness", "mono"]

    public static let neutral = Recipe(
        version: RecipeFormat.version,
        film: FilmSetting(stockID: "neutral-200", strength: 1, grain: 0.18, grainSize: 0.4),
        exposure: 0)

    public func encoded() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return try e.encode(self)
    }

    public init(data: Data) throws {
        do { self = try JSONDecoder().decode(Recipe.self, from: data) }
        catch let e as RecipeError { throw e }
        catch { throw RecipeError.notARecipe }
    }

    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ s: String) { stringValue = s }
        init?(stringValue: String) { self.init(stringValue) }
        init?(intValue: Int) { nil }
    }

    public init(from decoder: Decoder) throws {
        var rest = try decoder.singleValueContainer().decode([String: JSONValue].self)
        guard case .number(let v)? = rest.removeValue(forKey: "version"), let version = Int(exactly: v) else { throw RecipeError.notARecipe }
        do {
            guard let filmJSON = rest.removeValue(forKey: "film"),
                  let film = FilmSetting(json: filmJSON),
                  case .number(let exposure)? = rest.removeValue(forKey: "exposure") else { throw RecipeError.notARecipe }
            var numbers: [String: Double] = [:]
            for k in Self.numberKeys {
                switch rest.removeValue(forKey: k) {
                case nil: numbers[k] = 0
                case .number(let v)?: numbers[k] = v
                default: throw RecipeError.notARecipe
                }
            }
            var temperature: Double?
            switch rest.removeValue(forKey: "temperature") {
            case nil: break
            case .number(let v)?: temperature = v
            default: throw RecipeError.notARecipe
            }
            var curve = ToneCurves.neutral
            if let curveJSON = rest.removeValue(forKey: "curve") {
                guard let c = ToneCurves(json: curveJSON) else { throw RecipeError.notARecipe }
                curve = c
            }
            var mixer = Mixer.neutral
            if let mixerJSON = rest.removeValue(forKey: "mixer") {
                guard let m = Mixer(json: mixerJSON) else { throw RecipeError.notARecipe }
                mixer = m
            }
            var grade = Grade.neutral
            if let gradeJSON = rest.removeValue(forKey: "grade") {
                guard let g = Grade(json: gradeJSON) else { throw RecipeError.notARecipe }
                grade = g
            }
            var detail = Detail.neutral
            if let detailJSON = rest.removeValue(forKey: "detail") {
                guard let d = Detail(json: detailJSON) else { throw RecipeError.notARecipe }
                detail = d
            }
            var optics = Optics()
            if let opticsJSON = rest.removeValue(forKey: "optics") {
                guard let o = Optics(json: opticsJSON) else { throw RecipeError.notARecipe }
                optics = o
            }
            var crop = Crop()
            if let cropJSON = rest.removeValue(forKey: "crop") {
                guard let c = Crop(json: cropJSON) else { throw RecipeError.notARecipe }
                crop = c
            }
            var effects = Effects()
            if let effectsJSON = rest.removeValue(forKey: "effects") {
                guard let e = Effects(json: effectsJSON) else { throw RecipeError.notARecipe }
                effects = e
            }
            var masks: [Mask] = []
            switch rest.removeValue(forKey: "masks") {
            case nil: break
            case .array(let a)?:
                var ids = Set<UUID>()      // the editor finds a mask by its id: two with one id are not a recipe
                for m in a {
                    guard let mask = Mask(json: m), ids.insert(mask.id).inserted else { throw RecipeError.notARecipe }
                    masks.append(mask)
                }
            default: throw RecipeError.notARecipe
            }
            var spots: [RetouchSpot] = []
            switch rest.removeValue(forKey: "spots") {
            case nil: break
            case .array(let a)?:
                for s in a {
                    guard let spot = RetouchSpot(json: s) else { throw RecipeError.notARecipe }
                    spots.append(spot)
                }
            default: throw RecipeError.notARecipe
            }
            self.init(version: version, film: film, exposure: exposure, unknown: rest)
            contrast = numbers["contrast"]!; highlights = numbers["highlights"]!; shadows = numbers["shadows"]!
            whites = numbers["whites"]!; blacks = numbers["blacks"]!; tint = numbers["tint"]!
            vibrance = numbers["vibrance"]!; saturation = numbers["saturation"]!
            brightness = numbers["brightness"]!; mono = numbers["mono"]!
            self.temperature = temperature; self.curve = curve; self.mixer = mixer; self.grade = grade
            self.detail = detail; self.optics = optics; self.crop = crop; self.effects = effects
            self.masks = masks; self.spots = spots
        } catch {
            // A known field is missing or mistyped: say so as "future" only when the file is newer than this build.
            throw version > RecipeFormat.version ? RecipeError.fromTheFuture(version: version) : RecipeError.notARecipe
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        for (k, v) in unknown { try c.encode(v, forKey: Key(k)) }
        try c.encode(max(version, RecipeFormat.version), forKey: Key("version"))  // an older recipe is written as the current format; a newer one keeps its number
        try c.encode(film, forKey: Key("film"))
        try c.encode(exposure, forKey: Key("exposure"))
        try c.encode(contrast, forKey: Key("contrast"))
        try c.encode(highlights, forKey: Key("highlights"))
        try c.encode(shadows, forKey: Key("shadows"))
        try c.encode(whites, forKey: Key("whites"))
        try c.encode(blacks, forKey: Key("blacks"))
        try c.encodeIfPresent(temperature, forKey: Key("temperature"))
        try c.encode(tint, forKey: Key("tint"))
        try c.encode(vibrance, forKey: Key("vibrance"))
        try c.encode(saturation, forKey: Key("saturation"))
        try c.encode(curve, forKey: Key("curve"))
        try c.encode(mixer, forKey: Key("mixer"))
        try c.encode(grade, forKey: Key("grade"))
        try c.encode(detail, forKey: Key("detail"))
        try c.encode(optics, forKey: Key("optics"))
        try c.encode(crop, forKey: Key("crop"))
        try c.encode(effects, forKey: Key("effects"))
        try c.encode(masks, forKey: Key("masks"))
        if !spots.isEmpty { try c.encode(spots, forKey: Key("spots")) }
        if brightness != 0 { try c.encode(brightness, forKey: Key("brightness")) }
        if mono != 0 { try c.encode(mono, forKey: Key("mono")) }
    }

    /// Whether the picture needs anything format 11 added. One that does not is byte for byte what format 10 wrote, bar the version.
    public var usesFormat11: Bool {
        brightness != 0 || mono != 0 || film.roughness != 0 || detail.blur != 0 || effects.halation != 0 || effects.border == .film
            || [grade.shadows, grade.midtones, grade.highlights].contains { $0.brightness != 0 }
            || masks.contains { !$0.isNeutral && ($0.kind == .linear || $0.kind == .radial || $0.local.brightness != 0) }
            || spots.contains { $0.opacity != 1 }
    }
}
