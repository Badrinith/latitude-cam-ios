import CoreGraphics
import Foundation
import Metal

/// Which RAW layer of a negative to develop.
public enum Source: Sendable { case sensorRAW, proRAW }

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
        return try graph.render(decoder.decode(url, .init(longEdge: longEdge)), recipe: recipe)
    }

    /// One tile of the full-size picture. `region` is in full-size pixels, origin top-left.
    public func tile(_ id: UUID, recipe: Recipe? = nil, source: Source = .sensorRAW, region: CGRect) async throws -> MTLTexture {
        let (url, recipe) = try await file(id, recipe, source)
        // The region as `frame` puts the tile's grain where it falls in the whole picture.
        return try graph.render(decoder.decode(url, region: region), recipe: recipe, frame: region)
    }

    /// The upright size of the full picture, in pixels, without decoding it.
    public func fullSize(_ id: UUID, source: Source = .sensorRAW) async throws -> CGSize {
        try decoder.fullSize(try await store.url(for: layer(source), of: id))
    }

    private func layer(_ source: Source) -> Layer {
        switch source {
        case .sensorRAW: .sensorRAW
        case .proRAW: .proRAW
        }
    }

    /// The layer's file and the recipe to use (the given one, else the negative's saved one).
    private func file(_ id: UUID, _ recipe: Recipe?, _ source: Source) async throws -> (URL, Recipe) {
        let url = try await store.url(for: layer(source), of: id)     // throws layerMissing, also for a layer never saved
        if let recipe { return (url, recipe) }
        return (url, try await store.negative(id).recipe)
    }
}
