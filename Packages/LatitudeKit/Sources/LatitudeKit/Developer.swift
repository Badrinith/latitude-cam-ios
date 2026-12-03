import CoreGraphics
import CoreImage
import Foundation
import Metal

/// Which layer of a negative to develop: a RAW one, or the camera's own HEIF or JPEG.
public enum Source: Sendable { case sensorRAW, proRAW, processed }

/// Takes a stored negative through the decoder and the render graph: the whole frame for the screen, or one tile at full size.
public struct Developer: Sendable {
    private let store: NegativeStore
    private let decoder: RawDecoder
    private let graph: RenderGraph

    public init(gpu: GPU, store: NegativeStore) throws {
        self.store = store
        decoder = RawDecoder(gpu: gpu)
        graph = try RenderGraph(gpu: gpu)
    }

    /// For the screen: the long edge is at most `longEdge` points times the screen's scale.
    public func preview(_ id: UUID, recipe: Recipe? = nil, source: Source = .sensorRAW, longEdge: Int) async throws -> MTLTexture {
        guard longEdge > 0 else { throw RawError.outOfBounds }    // the decoder would read <= 0 as full size
        let (url, recipe) = try await file(id, recipe, source)
        // Core Image leaves ~27 MB per RAW until an autorelease pool drains, and async tasks never drain one.
        return try autoreleasepool { try graph.render(decoder.decode(url, .init(longEdge: longEdge)), recipe: recipe, seed: Self.seed(for: id)) }
    }

    /// The grain seed for a negative: it depends only on the id (FNV-1a of its bytes), so a photograph keeps its grain
    /// in every session, build and launch, and two photographs do not share one grain field.
    static func seed(for id: UUID) -> UInt32 {
        withUnsafeBytes(of: id.uuid) { $0.reduce(2_166_136_261 as UInt32) { ($0 ^ UInt32($1)) &* 16_777_619 } }
    }

    /// One tile of the full-size picture. `region` is in full-size pixels, origin top-left.
    /// For many tiles of one picture, `session` opens the file once instead.
    public func tile(_ id: UUID, recipe: Recipe? = nil, source: Source = .sensorRAW, region: CGRect) async throws -> MTLTexture {
        _ = try RawDecoder.pixelAligned(region)        // a bad region fails before the store or the file is touched
        return try await session(id, recipe: recipe, source: source).tile(region)
    }

    /// Opens a negative once for many tiles: the layer's file and the recipe (the given one, else the saved one) are resolved
    /// here, once, and the RAW file is opened once. With `checkWholeFrame` it first renders the whole frame small and throws
    /// `RawError.unreadable` for a blank one: only a whole frame can tell a corrupt file from an honestly black tile.
    func session(_ id: UUID, recipe: Recipe? = nil, source: Source = .sensorRAW, checkWholeFrame: Bool = false) async throws -> DevelopSession {
        let (url, recipe) = try await file(id, recipe, source)
        return try autoreleasepool {
            if let image = try decoder.processed(url) {
                if checkWholeFrame { _ = try decoder.decode(image, .init(longEdge: 256)) }
                return DevelopSession(image: image, recipe: recipe, seed: Self.seed(for: id), decoder: decoder, graph: graph)
            }
            let f = try decoder.open(url)
            if checkWholeFrame { _ = try decoder.decode(f, .init(longEdge: 256)) }
            return DevelopSession(image: try decoder.upright(f), recipe: recipe, seed: Self.seed(for: id), decoder: decoder, graph: graph)
        }
    }

    /// The upright size of the full picture, in pixels, without decoding it.
    public func fullSize(_ id: UUID, source: Source = .sensorRAW) async throws -> CGSize {
        try decoder.fullSize(try await store.url(for: layer(source), of: id))
    }

    private func layer(_ source: Source) -> Layer {
        switch source {
        case .sensorRAW: .sensorRAW
        case .proRAW: .proRAW
        case .processed: .processed
        }
    }

    /// The layer's file and the recipe to use (the given one, else the negative's saved one).
    private func file(_ id: UUID, _ recipe: Recipe?, _ source: Source) async throws -> (URL, Recipe) {
        let url = try await store.url(for: layer(source), of: id)     // throws layerMissing, also for a layer never saved
        if let recipe { return (url, recipe) }
        return (url, try await store.negative(id).recipe)
    }
}

/// One negative opened for many renders, by `Developer.session`: every region uses the same file and recipe.
/// It holds the file's upright CIImage, which is a recipe for pixels, not pixels, so no full-size picture stays in memory.
/// Not Sendable, since CIImage is not: it lives and dies inside the one task that opened it.
struct DevelopSession {
    private let image: CIImage
    private let recipe: Recipe
    private let seed: UInt32
    private let decoder: RawDecoder
    private let graph: RenderGraph

    fileprivate init(image: CIImage, recipe: Recipe, seed: UInt32, decoder: RawDecoder, graph: RenderGraph) {
        self.image = image; self.recipe = recipe; self.seed = seed; self.decoder = decoder; self.graph = graph
    }

    /// The upright size of the full picture, in pixels.
    var fullSize: CGSize { image.extent.size }

    /// One region at full size, in full-size pixels with the origin top-left.
    func tile(_ region: CGRect) throws -> MTLTexture {
        // The region as `frame` puts the tile's grain where it falls in the whole picture.
        try autoreleasepool { try graph.render(decoder.decode(image, region: region), recipe: recipe, frame: region, seed: seed) }
    }
}
