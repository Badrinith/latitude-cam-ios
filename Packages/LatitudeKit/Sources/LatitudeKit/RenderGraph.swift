import Foundation
import Metal
import CoreGraphics

public enum Display: Sendable { case sdr }             // HDR is phase 8

public enum RenderGraphError: Error { case shaderMissing }

/// Must match DevelopParams in Develop.metal.
private struct DevelopParams {
    var gains: SIMD4<Float>
    var origin: SIMD2<Float>
    var step: SIMD2<Float>
    var exposure: Float
    var contrast: Float
    var white: Float
    var grainAmount: Float
    var grainFrequency: Float
    var fullWidth: Float
}

/// Turns a linear picture and a recipe into display pixels, in one compute pass.
public struct RenderGraph: Sendable {
    private let gpu: GPU
    private let pipeline: MTLComputePipelineState

    /// Compiles Develop.metal once.
    public init(gpu: GPU) throws {
        guard let url = Bundle.module.url(forResource: "Develop", withExtension: "metal", subdirectory: "Shaders") else { throw RenderGraphError.shaderMissing }
        let options = MTLCompileOptions()
        options.mathMode = .safe                         // the tests hold mid grey to a few thousandths
        let library = try gpu.device.makeLibrary(source: try String(contentsOf: url, encoding: .utf8), options: options)
        guard let function = library.makeFunction(name: "develop") else { throw RenderGraphError.shaderMissing }
        self.gpu = gpu
        self.pipeline = try gpu.device.makeComputePipelineState(function: function)
    }

    /// `frame` says where this image sits in the full frame, so a tile gets the same grain as the whole.
    public func render(_ image: LinearImage, recipe: Recipe, display: Display = .sdr,
                       frame: CGRect? = nil, grain: Bool = true) throws -> MTLTexture {
        let film = recipe.film, stock = FilmStock.stock(id: film.stockID)
        let frame = frame ?? CGRect(origin: .zero, size: image.fullSize)
        let gains = (1 - film.strength) + stock.gains * film.strength
        var params = DevelopParams(
            gains: SIMD4(SIMD3<Float>(gains), 1),
            origin: SIMD2(Float(frame.minX), Float(frame.minY)),
            step: SIMD2(Float(frame.width) / Float(image.width), Float(frame.height) / Float(image.height)),
            exposure: Float(pow(2, recipe.exposure)),
            contrast: Float(1 + (stock.contrast - 1) * film.strength),
            white: Float(stock.shoulder * 0.18),
            grainAmount: grain ? Float(film.grain * 0.08) : 0,
            grainFrequency: Float(48 + 400 * (1 - film.grainSize)),
            fullWidth: Float(image.fullSize.width))

        let output = try gpu.texture(width: image.width, height: image.height)
        guard let cb = gpu.queue.makeCommandBuffer(), let encoder = cb.makeComputeCommandEncoder() else { throw GPUError.noMetal }
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(image.texture, index: 0)
        encoder.setTexture(output, index: 1)
        encoder.setBytes(&params, length: MemoryLayout<DevelopParams>.stride, index: 0)
        let group = MTLSize(width: 16, height: 16, depth: 1)
        encoder.dispatchThreads(MTLSize(width: image.width, height: image.height, depth: 1), threadsPerThreadgroup: group)
        encoder.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        if let error = cb.error { throw error }
        return output
    }
}
