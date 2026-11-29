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

    public init(stockID: String, strength: Double, grain: Double, grainSize: Double) {
        self.stockID = stockID; self.strength = strength; self.grain = grain; self.grainSize = grainSize
    }
}

public struct Recipe: Codable, Equatable, Sendable {
    public var version: Int                 // LatitudeKit.recipeFormatVersion when written here
    public var film: FilmSetting
    public var exposure: Double             // stops, -3...3
    public var unknown: [String: JSONValue] // tools this version does not know, kept verbatim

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
        guard case .number(let v)? = rest.removeValue(forKey: "version"), v == v.rounded() else { throw RecipeError.notARecipe }
        let version = Int(v)
        do {
            guard let filmJSON = rest.removeValue(forKey: "film"),
                  case .number(let exposure)? = rest.removeValue(forKey: "exposure") else { throw RecipeError.notARecipe }
            self.init(version: version,
                      film: try JSONDecoder().decode(FilmSetting.self, from: JSONEncoder().encode(filmJSON)),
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
