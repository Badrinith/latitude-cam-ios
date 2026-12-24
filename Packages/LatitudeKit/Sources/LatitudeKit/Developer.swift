import CoreGraphics
import CoreImage
import Foundation
import Metal
import MetalPerformanceShaders

/// Which layer of a negative to develop: a RAW one, or the camera's own HEIF or JPEG.
public enum Source: String, Codable, Sendable { case sensorRAW, proRAW, processed }

extension Source {
    /// The best layer a negative has: its sensor RAW, else its ProRAW, else the camera's processed picture.
    public static func best(for n: Negative) -> Source {
        n.layers.contains(.sensorRAW) ? .sensorRAW : n.layers.contains(.proRAW) ? .proRAW : .processed
    }

    /// The layer the frame was set to develop from when it is still there, else the best one.
    public static func chosen(for n: Negative) -> Source {
        if let s = n.source, n.layers.contains(s.layer) { return s }
        return best(for: n)
    }

    /// The store's layer this source is read from.
    public var layer: Layer {
        switch self { case .sensorRAW: .sensorRAW; case .proRAW: .proRAW; case .processed: .processed }
    }
}

/// A negative decoded once, for the editor: each change of recipe re-runs only the render graph on `image`.
public struct OpenNegative: @unchecked Sendable {     // LinearImage's texture is never written after creation
    public let image: LinearImage
    public let asShot: WhitePoint
    public let seed: UInt32
    /// The day the date stamp prints: the negative's `shotAt`. Nil prints none.
    public var stamp: StampDate? = nil
    /// The camera profile applied in the decode; nil when none matched (a processed file never has one).
    public var profile: CameraProfile? = nil
}

extension OpenNegative {
    /// A copy at most `longEdge` on its long side, filtered down (Lanczos) on `commandBuffer`, so small pictures drawn from it do
    /// not alias as a far-off sample of the full picture would. Itself when it is no larger. The full size, white and seed stay.
    public func scaled(toLongEdge longEdge: Int, gpu: GPU, on commandBuffer: MTLCommandBuffer) throws -> OpenNegative {
        let w = image.width, h = image.height, k = Double(longEdge) / Double(max(w, h))
        guard k < 1 else { return self }
        let small = try gpu.texture(width: max(1, Int((Double(w) * k).rounded())), height: max(1, Int((Double(h) * k).rounded())))
        MPSImageLanczosScale(device: gpu.device).encode(commandBuffer: commandBuffer, sourceTexture: image.texture, destinationTexture: small)
        return OpenNegative(image: LinearImage(texture: small, fullSize: image.fullSize), asShot: asShot, seed: seed, stamp: stamp, profile: profile)
    }
}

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

    /// For the screen: the long edge is at most `longEdge` points times the screen's scale. The picture is cropped (plan 6C's
    /// builder's call 1): a crop is decoded larger, so the cropped picture's long edge is `longEdge`, up to the full size.
    /// `mattes`: the frame's Subject and Depth mattes (`MatteMaker`); `.none` reads them as empty.
    public func preview(_ id: UUID, recipe: Recipe? = nil, source: Source = .sensorRAW, longEdge: Int, mattes: MaskMattes = .none) async throws -> MTLTexture {
        guard longEdge > 0 else { throw RawError.outOfBounds }    // before the store is touched
        let recipe = if let recipe { recipe } else { try await store.negative(id).recipe }
        var edge = longEdge
        if !recipe.crop.clamped().isNeutral {
            let full = try await fullSize(id, source: source, lensCorrection: recipe.optics.lensCorrection, cropped: false, recipe: .neutral)
            let out = CropGeometry(crop: recipe.crop, fullSize: full).outputSize, long = Double(max(full.width, full.height))
            edge = max(1, Int(min(long, (Double(longEdge) * long / Double(max(out.width, out.height))).rounded())))
        }
        let open = try await open(id, source: source, longEdge: edge, lensCorrection: recipe.optics.lensCorrection)
        return try render(open, recipe: recipe, mattes: mattes)
    }

    /// Decodes the negative once at the given long edge, with the white the camera measured, for many renders.
    public func open(_ id: UUID, source: Source, longEdge: Int, lensCorrection: Bool = true) async throws -> OpenNegative {
        guard longEdge > 0 else { throw RawError.outOfBounds }    // the decoder would read <= 0 as full size
        let url = try await store.url(for: source.layer, of: id)
        let negative = try await store.negative(id), stamp = StampDate(negative.shotAt)
        let options = RawDecoder.Options(longEdge: longEdge, lensCorrection: lensCorrection, kind: source, light: negative.light ?? 0)
        // Core Image leaves ~27 MB per RAW until an autorelease pool drains, and async tasks never drain one.
        return try autoreleasepool {
            if let image = try decoder.processed(url) {
                return OpenNegative(image: try decoder.decode(image, options), asShot: .d65, seed: Self.seed(for: id), stamp: stamp)
            }
            let f = try decoder.open(url, options)
            return OpenNegative(image: try decoder.decode(f, options), asShot: decoder.asShot(f), seed: Self.seed(for: id), stamp: stamp,
                                profile: decoder.profile(for: f, kind: source))
        }
    }

    /// Longest edge the Detail pre-pass runs on whole (the editor's cap); a larger picture is rendered in tiles of `tileEdge`,
    /// since the pre-pass holds about 15 textures the size of the picture.
    static let wholeFrameEdge = 2048
    static let tileEdge = Exporter.tileEdge

    /// The whole opened picture through the render graph, cropped, at the scale it was opened.
    public func render(_ open: OpenNegative, recipe: Recipe, grain: Bool = true, mattes: MaskMattes = .none,
                       display: Display = .sdr) throws -> MTLTexture {
        let g = CropGeometry(crop: recipe.crop, fullSize: open.image.fullSize)
        if SpatialPass.needed(recipe), max(open.image.width, open.image.height) > Self.wholeFrameEdge {
            return try graph.renderInTiles(open.image, recipe: recipe, asShot: open.asShot, grain: grain, seed: open.seed, tile: Self.tileEdge, display: display, geometry: g,
                                           stamp: open.stamp, mattes: mattes)
        }
        return try graph.render(open.image, recipe: recipe, asShot: open.asShot, display: display, grain: grain, seed: open.seed, geometry: g, stamp: open.stamp, mattes: mattes)
    }

    /// As `render`, encoded into `target` (any size) on the caller's command buffer; the caller commits and presents.
    /// `crop: false` is the editor's canvas: turned, flipped, straightened and in perspective, but the whole box, not the crop.
    /// The effects and the vignette then sit on the crop window, so the canvas shows them where the export has them.
    /// `showMask`: the mask, by id, the canvas tints red where it selects; never saved or exported.
    public func encode(_ open: OpenNegative, recipe: Recipe, into target: MTLTexture, on commandBuffer: MTLCommandBuffer, crop: Bool = true,
                       showMask: UUID? = nil, mattes: MaskMattes = .none, display: Display = .sdr) throws {
        let g = CropGeometry(crop: recipe.crop, fullSize: open.image.fullSize), box = g.uncropped()
        let r = g.crop.rect, size = box.outputSize      // the crop as rendered: clamped and kept inside the source
        let window = CGRect(x: r.minX * size.width, y: r.minY * size.height, width: r.width * size.width, height: r.height * size.height)
        try graph.encode(open.image.texture, fullSize: open.image.fullSize, recipe: recipe, asShot: open.asShot, display: display,
                         into: target, on: commandBuffer, seed: open.seed, geometry: crop ? g : box,
                         stamp: open.stamp, picture: crop ? nil : window,
                         showMask: showMask.flatMap { id in recipe.masks.firstIndex { $0.id == id } }, mattes: mattes)
    }

    /// The grain seed for a negative: it depends only on the id (FNV-1a of its bytes), so a photograph keeps its grain
    /// in every session, build and launch, and two photographs do not share one grain field.
    static func seed(for id: UUID) -> UInt32 {
        withUnsafeBytes(of: id.uuid) { $0.reduce(2_166_136_261 as UInt32) { ($0 ^ UInt32($1)) &* 16_777_619 } }
    }

    /// One tile of the output picture. `region` is in output pixels (after the crop), origin top-left.
    /// For many tiles of one picture, `session` opens the file once instead.
    public func tile(_ id: UUID, recipe: Recipe? = nil, source: Source = .sensorRAW, region: CGRect, display: Display = .sdr) async throws -> MTLTexture {
        _ = try RawDecoder.pixelAligned(region)        // a bad region fails before the store or the file is touched
        return try await session(id, recipe: recipe, source: source, display: display).tile(region)
    }

    /// Opens a negative once for many tiles: the layer's file and the recipe (the given one, else the saved one) are resolved
    /// here, once, and the RAW file is opened once. With `checkWholeFrame` it first renders the whole frame small and throws
    /// `RawError.unreadable` for a blank one: only a whole frame can tell a corrupt file from an honestly black tile.
    /// `mattes`: the frame's Subject and Depth mattes, read by every tile.
    func session(_ id: UUID, recipe: Recipe? = nil, source: Source = .sensorRAW, checkWholeFrame: Bool = false,
                 mattes: MaskMattes = .none, display: Display = .sdr) async throws -> DevelopSession {
        let (url, recipe) = try await file(id, recipe, source)
        let negative = try await store.negative(id), stamp = StampDate(negative.shotAt)
        return try autoreleasepool {
            if let image = try decoder.processed(url) {
                if checkWholeFrame { _ = try decoder.decode(image, .init(longEdge: 256)) }
                return DevelopSession(image: image, recipe: recipe, asShot: .d65, seed: Self.seed(for: id), stamp: stamp, mattes: mattes, display: display, decoder: decoder, graph: graph)
            }
            let f = try decoder.open(url, .init(lensCorrection: recipe.optics.lensCorrection, light: negative.light ?? 0))
            if checkWholeFrame { _ = try decoder.decode(f, .init(longEdge: 256, kind: source)) }
            return DevelopSession(image: try decoder.upright(f, kind: source), recipe: recipe, asShot: decoder.asShot(f), seed: Self.seed(for: id),
                                  stamp: stamp, mattes: mattes, display: display, decoder: decoder, graph: graph)
        }
    }

    /// The size of the picture that is rendered and exported, in pixels, without decoding it: the upright source under the
    /// saved recipe's crop (`CropGeometry.outputSize`). Uncropped, the whole turned and straightened box the editor shows.
    /// Pass the recipe's lens-correction flag so the size is the one that is rendered and exported.
    public func fullSize(_ id: UUID, source: Source = .sensorRAW, lensCorrection: Bool = true, cropped: Bool = true) async throws -> CGSize {
        try await fullSize(id, source: source, lensCorrection: lensCorrection, cropped: cropped, recipe: nil)
    }

    /// As above, with the recipe given (nil: the saved one). `.neutral` gives the upright source itself.
    private func fullSize(_ id: UUID, source: Source, lensCorrection: Bool, cropped: Bool, recipe: Recipe?) async throws -> CGSize {
        let (url, recipe) = try await file(id, recipe, source)
        let full = try decoder.fullSize(url, .init(lensCorrection: lensCorrection, kind: source))
        let g = CropGeometry(crop: recipe.crop, fullSize: full)
        return SpatialPass.cropping(g) == nil ? full : cropped ? g.outputSize : g.uncropped().outputSize
    }

    /// The layer's file and the recipe to use (the given one, else the negative's saved one).
    private func file(_ id: UUID, _ recipe: Recipe?, _ source: Source) async throws -> (URL, Recipe) {
        let url = try await store.url(for: source.layer, of: id)     // throws layerMissing, also for a layer never saved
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
    private let asShot: WhitePoint          // from the same filter, so export gets the editor's white balance
    private let seed: UInt32
    private let stamp: StampDate?
    private let mattes: MaskMattes
    private let display: Display
    private let decoder: RawDecoder
    private let graph: RenderGraph
    private let geometry: CropGeometry?     // nil for a neutral crop

    fileprivate init(image: CIImage, recipe: Recipe, asShot: WhitePoint, seed: UInt32, stamp: StampDate?, mattes: MaskMattes, display: Display, decoder: RawDecoder, graph: RenderGraph) {
        self.display = display; self.image = image; self.recipe = recipe; self.asShot = asShot; self.seed = seed; self.stamp = stamp; self.mattes = mattes; self.decoder = decoder; self.graph = graph
        geometry = SpatialPass.cropping(CropGeometry(crop: recipe.crop, fullSize: image.extent.size))
    }

    /// The upright size of the full picture, in pixels.
    var fullSize: CGSize { image.extent.size }
    /// The size of the cropped picture, which the tiles cover: `fullSize` for a neutral crop.
    var outputSize: CGSize { geometry?.outputSize ?? fullSize }

    /// One region of the cropped picture at full size, in its pixels with the origin top-left.
    /// Detail looks at neighbours, so the region is decoded with a halo of context, rendered, and cropped back.
    func tile(_ region: CGRect) throws -> MTLTexture {
        let pad = CGFloat(SpatialPass.halo(recipe, fullSize: outputSize))
        let outer = region.insetBy(dx: -pad, dy: -pad).intersection(CGRect(origin: .zero, size: outputSize))
        guard !outer.isEmpty else { throw RawError.outOfBounds }
        // The outer rect as `frame` puts the tile's grain where it falls in the whole picture.
        // A cropped or distorted picture reads from beyond `outer`, so that is what gets decoded; `frame` is still `outer`, which sets the output.
        let source = SpatialPass.sourceRect(for: outer, recipe: recipe, fullSize: fullSize, geometry: geometry)
        let rendered = try autoreleasepool {
            try graph.render(decoder.decode(image, region: source), recipe: recipe, asShot: asShot, display: display, frame: outer, seed: seed, sourceFrame: source,
                             geometry: geometry, stamp: stamp, mattes: mattes,
                             patches: { rect in      // a spot's source may lie outside the decoded region
                                 let r = rect.integral.intersection(CGRect(origin: .zero, size: fullSize))
                                 return (try decoder.decode(image, region: r).texture, r.origin)
                             })
        }
        guard pad > 0 else { return rendered }
        return try graph.crop(rendered, to: MTLRegionMake2D(Int(region.minX - outer.minX), Int(region.minY - outer.minY), Int(region.width), Int(region.height)))
    }
}
