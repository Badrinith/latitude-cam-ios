import Foundation

public enum Layer: String, Codable, CaseIterable, Sendable { case sensorRAW, proRAW, depth, gainMap, processed }

/// The white balance a frame was taken with: nil on the record when white was automatic.
public struct CapturedWhite: Codable, Equatable, Sendable {
    public var kelvin: Double
    public var tint: Double
    /// Set from a grey card held on the lens, not from the dial.
    public var greyCard: Bool
    public init(kelvin: Double, tint: Double, greyCard: Bool) { self.kelvin = kelvin; self.tint = tint; self.greyCard = greyCard }
}

/// Where an imported frame came from: the picked asset (nil when the picker gave none) and when it was imported.
public struct ImportedFrom: Codable, Equatable, Sendable {
    public var assetID: String?
    public var at: Date
    public init(assetID: String?, at: Date) { self.assetID = assetID; self.at = at }
}

/// One captured frame and what was saved for it.
///
/// Stored as a versioned record (`schema`) read by hand, so a record from a newer build still loads:
/// only `id`, `rollID` and `shotAt` are required, and fields or layer names this build does not know are kept and written back.
public struct Negative: Codable, Equatable, Identifiable, Sendable {
    /// The record schema this build writes.
    static let currentSchema = 1

    public let id: UUID
    public var rollID: UUID
    public let shotAt: Date
    public var recipe: Recipe
    /// What was saved, whether or not the file is still there.
    public var layers: Set<Layer>
    /// True when no RAW layer exists: a "processed negative" (spec §7.3).
    public var processed: Bool
    /// nil until written to Photos.
    public var photosAssetID: String?
    /// The digest of the recipe the photo in Photos was last developed with; nil when not known (written before this field).
    public var photosRecipeDigest: String?
    /// The manual white the frame was taken with; nil for automatic white and for records written before this field.
    public var white: CapturedWhite?
    /// The share of the RAW's pixels that clipped a channel; nil for a processed negative, and until measured or on older records.
    public var lost: Double?
    /// The mean ΔE 2000 between the viewfinder at the shutter and the developed still; nil until measured, and on older records.
    public var match: Double?
    /// What brings its RAW to the viewfinder's brightness at the shutter; nil when not known, and on older records.
    public var light: Light?
    /// The layer this frame develops from; nil to take the best one, and on older records.
    public var source: Source?
    /// Set for a frame imported from Photos; nil for a camera frame and on older records.
    public var imported: ImportedFrom?
    /// Where it was taken; nil with location off, and on older records.
    public var place: Place?

    /// The schema the record was read with; a newer one is written back as it was, since its unknown parts are kept.
    var schema = Negative.currentSchema
    /// Layer names this build does not know, kept verbatim in their order and written back after the known ones.
    var unknownLayers: [String] = []
    /// Top-level fields this build does not know, kept verbatim; a key named like a known field is dropped on write (known wins).
    var unknown: [String: JSONValue] = [:]

    public init(id: UUID, rollID: UUID, shotAt: Date, recipe: Recipe, layers: Set<Layer>,
                processed: Bool, photosAssetID: String?) {
        self.id = id; self.rollID = rollID; self.shotAt = shotAt; self.recipe = recipe
        self.layers = layers; self.processed = processed; self.photosAssetID = photosAssetID
    }

    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ s: String) { stringValue = s }
        init?(stringValue: String) { self.init(stringValue) }
        init?(intValue: Int) { nil }
    }
    private static let known: Set<String> = ["schema", "id", "rollID", "shotAt", "recipe", "layers", "processed", "photosAssetID", "photosRecipeDigest", "white", "lost", "match", "light", "contrast", "source", "imported", "place"]

    /// A missing optional field takes its default; a present field of the wrong type fails the whole record,
    /// so it is reported damaged rather than silently replaced (and then overwritten on the next save).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        id = try c.decode(UUID.self, forKey: Key("id"))
        rollID = try c.decode(UUID.self, forKey: Key("rollID"))
        shotAt = try c.decode(Date.self, forKey: Key("shotAt"))
        schema = try c.decodeIfPresent(Int.self, forKey: Key("schema")) ?? Self.currentSchema
        recipe = try c.decodeIfPresent(Recipe.self, forKey: Key("recipe")) ?? .neutral
        processed = try c.decodeIfPresent(Bool.self, forKey: Key("processed")) ?? false
        photosAssetID = try c.decodeIfPresent(String.self, forKey: Key("photosAssetID"))
        photosRecipeDigest = try c.decodeIfPresent(String.self, forKey: Key("photosRecipeDigest"))
        white = try c.decodeIfPresent(CapturedWhite.self, forKey: Key("white"))
        lost = try c.decodeIfPresent(Double.self, forKey: Key("lost"))
        match = try c.decodeIfPresent(Double.self, forKey: Key("match"))
        light = try c.decodeIfPresent(Double.self, forKey: Key("light")).map { Light(stops: $0, contrast: try c.decodeIfPresent(Double.self, forKey: Key("contrast")) ?? 1) }
        source = try c.decodeIfPresent(Source.self, forKey: Key("source"))
        imported = try c.decodeIfPresent(ImportedFrom.self, forKey: Key("imported"))
        place = try c.decodeIfPresent(Place.self, forKey: Key("place"))
        let names = try c.decodeIfPresent([String].self, forKey: Key("layers")) ?? []
        layers = Set(names.compactMap(Layer.init(rawValue:)))
        unknownLayers = names.filter { Layer(rawValue: $0) == nil }
        for key in c.allKeys where !Self.known.contains(key.stringValue) {
            unknown[key.stringValue] = try c.decode(JSONValue.self, forKey: key)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        for (k, v) in unknown where !Self.known.contains(k) { try c.encode(v, forKey: Key(k)) }
        try c.encode(schema, forKey: Key("schema"))
        try c.encode(id, forKey: Key("id"))
        try c.encode(rollID, forKey: Key("rollID"))
        try c.encode(shotAt, forKey: Key("shotAt"))
        try c.encode(recipe, forKey: Key("recipe"))
        // Known layers in a fixed order (a Set has none), so an unchanged record writes the same bytes.
        try c.encode(Layer.allCases.filter(layers.contains).map(\.rawValue) + unknownLayers, forKey: Key("layers"))
        try c.encode(processed, forKey: Key("processed"))
        try c.encodeIfPresent(photosAssetID, forKey: Key("photosAssetID"))
        try c.encodeIfPresent(photosRecipeDigest, forKey: Key("photosRecipeDigest"))
        try c.encodeIfPresent(white, forKey: Key("white"))
        try c.encodeIfPresent(lost, forKey: Key("lost"))
        try c.encodeIfPresent(match, forKey: Key("match"))
        try c.encodeIfPresent(light?.stops, forKey: Key("light"))
        try c.encodeIfPresent(light?.contrast, forKey: Key("contrast"))
        try c.encodeIfPresent(source, forKey: Key("source"))
        try c.encodeIfPresent(imported, forKey: Key("imported"))
        try c.encodeIfPresent(place, forKey: Key("place"))
    }
}

public enum StoreError: Error, Equatable { case unknownNegative(UUID), layerMissing(Layer), cannotWrite
    case alreadyExists(UUID), mismatchedLayers, lastLayer, damagedRecord(UUID)
}
