import CoreGraphics
import Foundation
import Metal

/// The Detail tools, run on the linear picture before `develop`: they need neighbouring pixels, which `develop` does not read.
/// Sharpen, texture, clarity, dehaze and the two noise tools all work on blurs of the picture and bring it back to the same size.
struct SpatialPass: Sendable {
    private let gpu: GPU
    private let pack, ratio, bilateral, blurPass, apply: MTLComputePipelineState

    init(gpu: GPU) throws {
        guard let url = Bundle.module.url(forResource: "Spatial", withExtension: "metal", subdirectory: "Shaders") else { throw RenderGraphError.shaderMissing }
        let options = MTLCompileOptions()
        options.mathMode = .safe
        let library = try gpu.device.makeLibrary(source: try String(contentsOf: url, encoding: .utf8), options: options)
        func make(_ name: String) throws -> MTLComputePipelineState {
            guard let f = library.makeFunction(name: name) else { throw RenderGraphError.shaderMissing }
            return try gpu.device.makeComputePipelineState(function: f)
        }
        self.gpu = gpu
        pack = try make("spatialPack"); ratio = try make("spatialRatio"); bilateral = try make("spatialBilateral"); blurPass = try make("spatialBlur"); apply = try make("spatialApply")
    }

    /// Must match SpatialParams in Spatial.metal. Clamped here, as the recipe decodes any number.
    private struct Params {
        var sharpen, texture, clarity, dehaze, noise, colourNoise: Float
        init(_ d: Detail) {
            func unit(_ v: Double) -> Float { Float(min(max(v, 0), 1)) }
            func tool(_ v: Double) -> Float { Float(min(max(v, -1), 1)) }
            sharpen = unit(d.sharpen); texture = tool(d.texture); clarity = tool(d.clarity)
            dehaze = tool(d.dehaze); noise = unit(d.noise); colourNoise = unit(d.colourNoise)
        }
        var isNeutral: Bool { sharpen == 0 && texture == 0 && clarity == 0 && dehaze == 0 && noise == 0 && colourNoise == 0 }
        var needsGs: Bool { sharpen != 0 }
        var needsGt: Bool { texture != 0 || clarity != 0 }
        var needsGc: Bool { clarity != 0 || dehaze != 0 }
        /// The blurs' sigmas in full-size pixels, before any floor; 0 where the blur is not run.
        func sigmas(edge: Double) -> (s: Double, t: Double, c: Double, n: Double) {
            (needsGs ? 1 : 0, needsGt ? 0.002 * edge : 0, needsGc ? 0.01 * edge : 0, colourNoise > 0 ? 3 : 0)
        }
    }

    static func needed(_ r: Recipe) -> Bool { !Params(r.detail).isNeutral || r.optics.warps }

    /// Full-size pixels of context a tile needs on every side so it matches the whole frame: three sigmas of the widest blur, which is the reach of the blur kernel, and 4.
    /// (The bilateral reaches 2 full-size pixels at most when exporting.)
    static func halo(_ r: Recipe, fullSize: CGSize) -> Int {
        guard needed(r) else { return 0 }
        let s = Params(r.detail).sigmas(edge: Double(max(fullSize.width, fullSize.height)))
        return Int(ceil(3 * max(s.s, s.t, s.c, s.n))) + 4
    }

    /// Writes the detailed picture into `target`, which is the size of `source`. `sourceFrame` is where `source` sits in the full
    /// frame; for now it must be the frame being rendered. Every intermediate texture lives as long as the command buffer.
    func encode(_ source: MTLTexture, sourceFrame: CGRect, into target: MTLTexture, frame: CGRect, fullSize: CGSize,
                recipe: Recipe, on cb: MTLCommandBuffer) throws {
        precondition(sourceFrame == frame, "a source larger than the frame comes in Task 4")
        let p = Params(recipe.detail), w = source.width, h = source.height
        let k = Double(w) / Double(sourceFrame.width), edge = Double(max(fullSize.width, fullSize.height))
        let full = p.sigmas(edge: edge)
        func sigma(_ fullSizeSigma: Double) -> Float { Float(max(fullSizeSigma * k, 0.5)) }

        func run(_ pipeline: MTLComputePipelineState, _ textures: [MTLTexture], _ setup: (MTLComputeCommandEncoder) -> Void = { _ in }) throws {
            guard let e = cb.makeComputeCommandEncoder() else { throw RenderGraphError.couldNotStart }
            e.setComputePipelineState(pipeline)
            for (i, t) in textures.enumerated() { e.setTexture(t, index: i) }
            setup(e)
            e.dispatchThreads(MTLSize(width: w, height: h, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
            e.endEncoding()
        }
        let scratch = try gpu.texture(width: w, height: h)
        // A separable Gaussian to 3 sigma: the same taps wherever a tile sits, so a tile with its halo matches the whole frame.
        func blur(_ input: MTLTexture, _ s: Float) throws -> MTLTexture {
            let out = try gpu.texture(width: w, height: h)
            var radius = Int32(ceil(3 * s))
            var weights = (0...Int(radius)).map { exp(-Double($0 * $0) / (2 * Double(s) * Double(s))) }
            let total = weights[0] + 2 * weights.dropFirst().reduce(0, +)
            let floats = weights.map { Float($0 / total) }
            weights = []
            guard let buffer = gpu.device.makeBuffer(bytes: floats, length: floats.count * 4, options: .storageModeShared) else { throw GPUError.outOfMemory }
            for (from, to, axis) in [(input, scratch, SIMD2<Int32>(1, 0)), (scratch, out, SIMD2<Int32>(0, 1))] {
                var axis = axis
                try run(blurPass, [from, to]) { $0.setBuffer(buffer, offset: 0, index: 0); $0.setBytes(&radius, length: 4, index: 1); $0.setBytes(&axis, length: 8, index: 2) }
            }
            return out
        }

        let packed = try gpu.texture(width: w, height: h)
        try run(pack, [source, packed])
        var smooth = Bilateral(texture: packed)
        if p.noise > 0 {
            let radius = Int32(min(max(ceil(2 * k), 1), 6))
            var range = 0.15 + 0.35 * p.noise
            let out = try gpu.texture(width: w, height: h)
            var r = radius
            try run(bilateral, [packed, out]) { $0.setBytes(&r, length: 4, index: 0); $0.setBytes(&range, length: 4, index: 1) }
            smooth = Bilateral(texture: out)
        }
        let gs = p.needsGs ? try blur(packed, sigma(full.s)) : packed
        let gt = p.needsGt ? try blur(packed, sigma(full.t)) : packed
        let gc = p.needsGc ? try blur(packed, sigma(full.c)) : packed
        var gn = packed
        if p.colourNoise > 0 {
            let r = try gpu.texture(width: w, height: h)
            try run(ratio, [source, r])
            gn = try blur(r, sigma(full.n))
        }
        var params = p
        try run(apply, [source, packed, smooth.texture, gs, gt, gc, gn, target]) { $0.setBytes(&params, length: MemoryLayout<Params>.stride, index: 0) }
    }

    private struct Bilateral { let texture: MTLTexture }
}
