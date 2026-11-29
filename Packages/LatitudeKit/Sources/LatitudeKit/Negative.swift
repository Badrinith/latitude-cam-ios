import Foundation

public enum Layer: String, Codable, CaseIterable, Sendable { case sensorRAW, proRAW, depth, gainMap }

/// One captured frame and what was saved for it.
public struct Negative: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let rollID: UUID
    public let shotAt: Date
    public var recipe: Recipe
    /// What was saved, whether or not the file is still there.
    public var layers: Set<Layer>
    /// True when no RAW layer exists: a "processed negative" (spec §7.3).
    public var processed: Bool
    /// nil until written to Photos.
    public var photosAssetID: String?

    public init(id: UUID, rollID: UUID, shotAt: Date, recipe: Recipe, layers: Set<Layer>,
                processed: Bool, photosAssetID: String?) {
        self.id = id; self.rollID = rollID; self.shotAt = shotAt; self.recipe = recipe
        self.layers = layers; self.processed = processed; self.photosAssetID = photosAssetID
    }
}

public enum StoreError: Error, Equatable { case unknownNegative(UUID), layerMissing(Layer), cannotWrite
    case alreadyExists(UUID), mismatchedLayers, lastLayer, damagedRecord(UUID)
}
