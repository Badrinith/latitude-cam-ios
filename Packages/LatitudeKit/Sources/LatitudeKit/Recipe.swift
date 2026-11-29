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
    /// Film fields this version does not know, kept verbatim; a key named like a known field is dropped on write (known wins).
    public var unknown: [String: JSONValue]

    public init(stockID: String, strength: Double, grain: Double, grainSize: Double, unknown: [String: JSONValue] = [:]) {
        self.stockID = stockID; self.strength = strength; self.grain = grain; self.grainSize = grainSize; self.unknown = unknown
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
        self.init(stockID: id, strength: strength, grain: grain, grainSize: grainSize, unknown: rest)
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
    }
}

public struct Recipe: Codable, Equatable, Sendable {
    public var version: Int                 // LatitudeKit.recipeFormatVersion when written here
    public var film: FilmSetting
    public var exposure: Double             // stops, -3...3
    /// Tools this version does not know, kept verbatim; a key named version, film or exposure is dropped on write (known wins).
    public var unknown: [String: JSONValue]

    public init(version: Int, film: FilmSetting, exposure: Double, unknown: [String: JSONValue] = [:]) {
        self.version = version; self.film = film; self.exposure = exposure; self.unknown = unknown
    }

    public static let neutral = Recipe(
        version: LatitudeKit.recipeFormatVersion,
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
            self.init(version: version,
                      film: film,
                      exposure: exposure, unknown: rest)
        } catch {
            // A known field is missing or mistyped: say so as "future" only when the file is newer than this build.
            throw version > LatitudeKit.recipeFormatVersion ? RecipeError.fromTheFuture(version: version) : RecipeError.notARecipe
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        for (k, v) in unknown { try c.encode(v, forKey: Key(k)) }
        try c.encode(version, forKey: Key("version"))
        try c.encode(film, forKey: Key("film"))
        try c.encode(exposure, forKey: Key("exposure"))
    }
}
