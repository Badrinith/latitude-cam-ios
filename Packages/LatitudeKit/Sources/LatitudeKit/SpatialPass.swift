import CoreGraphics
import Foundation
import Metal
import Synchronization
import simd

/// The Detail tools, run on the linear picture before `develop`: they need neighbouring pixels, which `develop` does not read.
/// Sharpen, texture, clarity, dehaze and the two noise tools all work on blurs of the picture and bring it back to the same size.
struct SpatialPass: Sendable {
    private let gpu: GPU
    private let pack, ratio, bilateral, blurPass, boxPass, apply, warp, fringe, labL, bright, glow, defocus, lens: MTLComputePipelineState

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
        pack = try make("spatialPack"); ratio = try make("spatialRatio"); bilateral = try make("spatialBilateral"); blurPass = try make("spatialBlur"); boxPass = try make("spatialBox"); apply = try make("spatialApply")
        warp = try make("spatialWarp"); fringe = try make("spatialFringe"); labL = try make("spatialLabL")
        bright = try make("spatialBright"); glow = try make("spatialGlow")
        defocus = try make("spatialDefocus"); lens = try make("spatialLens")
    }

    /// Test hook: the largest long edge the pass has run on since the last reset (the pass's textures are all this size or smaller).
    static let largestEdge = Mutex(0)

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

    /// The optics the pre-pass acts on, clamped: a negative fringe is nothing, and the recipe decodes any number.
    private static func optics(_ o: Optics) -> (fringe: Float, distortion: Double) {
        (Float(min(max(o.fringe, 0), 1)), min(max(o.distortion, -1), 1))
    }

    /// The glow's blur, in output pixels: fixed, so the glow amount never sizes a texture or the halo.
    static func glowSigma(edge: Double) -> Double { 0.015 * edge }

    /// How strongly the recipe halates, 0...1, its stock's and its own together: light that went through the film, off its back and into the red layer.
    static func halation(_ r: Recipe) -> Float {
        let s = r.film.strength.isFinite ? min(max(r.film.strength, 0), 1) : 0
        return Float(min(FilmStock.stock(id: r.film.stockID).halation * s + r.effects.clamped().halation, 1))
    }
    /// The halation's blur, in output pixels: tighter than the glow's, a ring round a light and not a haze.
    static func halationSigma(edge: Double) -> Double { 0.006 * edge }

    /// The lens blur's widest disc, in output pixels, and how much its light is softened first (so 64 reads fill it).
    static func lensRadius(_ r: Recipe, edge: Double) -> Double { 0.02 * edge * (r.detail.blur.isFinite ? min(max(r.detail.blur, 0), 1) : 0) }
    private static func lensSoftness(_ radius: Double) -> Double { radius / 8 }

    /// Whether the pre-pass runs: for Detail, fringe, distortion or glow, or for a crop that is not neutral (nil is none),
    /// or for a rendered mask with Detail, whose variant has a pre-pass of its own.
    static func needed(_ r: Recipe, geometry: CropGeometry? = nil) -> Bool {
        let o = optics(r.optics)
        return !Params(r.detail).isNeutral || o.fringe > 0 || o.distortion != 0 || r.effects.clamped().glow > 0 || halation(r) > 0 || r.detail.blur > 0 || cropping(geometry) != nil
            || !detailMasks(r).isEmpty
    }

    /// The rendered masks (clamped) that move Detail: each one's variant develops from its own pre-pass.
    static func detailMasks(_ r: Recipe) -> [Mask] {
        r.renderedMasks.map(\.mask).filter(\.local.hasDetail)
    }

    /// The geometry when it changes the picture; nil for none or a neutral crop, which take the path they took before crops.
    static func cropping(_ g: CropGeometry?) -> CropGeometry? {
        g.flatMap { $0.crop.isNeutral ? nil : $0 }
    }

    /// Output pixels of context a tile needs on every side so it matches the whole frame: three sigmas of the widest blur, which is the reach of the blur kernel, and 4.
    /// (The bilateral reaches 2 full-size pixels at most when exporting.) Fringe removal sits before the Detail steps and reaches 3 sigma of 2, and 1 more for the gradient.
    /// Glow blurs the Detail result, so its reach adds to theirs: 3 of its sigma, whatever its amount.
    /// `fullSize` is the output's size (the crop's, when there is one): the blurs run after the warp, on output pixels. The warp
    /// itself needs no halo, since each output pixel reads the source directly.
    /// A mask with Detail pre-passes the base plus its deltas, so the halo is the largest of the base's and those.
    static func halo(_ r: Recipe, fullSize: CGSize) -> Int {
        let masks = detailMasks(r)
        if !masks.isEmpty {
            var base = r; base.masks = []
            return masks.map { halo(r.applying($0), fullSize: fullSize) }.reduce(halo(base, fullSize: fullSize), max)
        }
        guard needed(r) else { return 0 }
        let edge = Double(max(fullSize.width, fullSize.height)), s = Params(r.detail).sigmas(edge: edge)
        return Int(ceil(3 * max(s.s, s.t, s.c, s.n))) + 4 + (optics(r.optics).fringe > 0 ? 7 : 0)
            + (r.effects.clamped().glow > 0 ? Int(ceil(3 * glowSigma(edge: edge))) : 0)
            + (r.detail.blur > 0 ? Int(ceil(lensRadius(r, edge: edge) + 3 * lensSoftness(lensRadius(r, edge: edge)))) + 2 : 0)
            + (halation(r) > 0 ? Int(ceil(3 * halationSigma(edge: edge))) : 0)
    }

    /// Where the warp reads for the output pixel at full-frame position `p` (pixel centres at .5), in full-frame pixels.
    /// Must match spatialWarp in Spatial.metal.
    static func warp(_ p: SIMD2<Double>, fullSize: CGSize, distortion: Double) -> SIMD2<Double> {
        let c = SIMD2(Double(fullSize.width), Double(fullSize.height)) / 2, r = 0.5 * (4 * (c * c).sum()).squareRoot()
        let u = (p - c) / r, kd = -0.15 * min(max(distortion, -1), 1)
        return c + r * u / (1 + max(kd, 0)) * (1 + kd * (u * u).sum())
    }

    /// The full-size region whose pixels the warp reads for `outer`, with a margin for the bilinear read. `outer` itself with no
    /// distortion and no crop. With a crop, `outer` is in output pixels: the crop's footprint in whole source pixels, then the
    /// distortion's footprint of that, since the warp reads q = radial(H(p)).
    static func sourceRect(for outer: CGRect, recipe: Recipe, fullSize: CGSize, geometry: CropGeometry? = nil) -> CGRect {
        let d = optics(recipe.optics).distortion
        var outer = outer
        if let g = cropping(geometry) { outer = g.sourceRect(forOutput: outer).integral.intersection(CGRect(origin: .zero, size: fullSize)) }
        guard d != 0 else { return outer }
        var lo = SIMD2(Double.infinity, Double.infinity), hi = -lo
        func add(_ x: Double, _ y: Double) {
            let q = warp(SIMD2(x, y), fullSize: fullSize, distortion: d)
            lo = pointwiseMin(lo, q); hi = pointwiseMax(hi, q)
        }
        // The warp is radial and smooth, so the footprint's extremes lie on the perimeter: every 8 px, and the far corner.
        for x in stride(from: outer.minX, to: outer.maxX, by: 8) + [outer.maxX] { add(x, outer.minY); add(x, outer.maxY) }
        for y in stride(from: outer.minY, to: outer.maxY, by: 8) + [outer.maxY] { add(outer.minX, y); add(outer.maxX, y) }
        return CGRect(x: floor(lo.x - 4), y: floor(lo.y - 4), width: ceil(hi.x + 4) - floor(lo.x - 4), height: ceil(hi.y + 4) - floor(lo.y - 4))
            .intersection(CGRect(origin: .zero, size: fullSize))
    }

    /// The size of the picture the pass writes: `frame` at the scale `source` has over `sourceFrame`.
    static func outputSize(source: MTLTexture, sourceFrame: CGRect, frame: CGRect) -> (width: Int, height: Int) {
        if sourceFrame == frame { return (source.width, source.height) }
        return (max(1, Int((frame.width * Double(source.width) / sourceFrame.width).rounded())),
                max(1, Int((frame.height * Double(source.height) / sourceFrame.height).rounded())))
    }

    /// Must match WarpParams in Spatial.metal.
    private struct WarpParams {
        var homography = matrix_identity_float3x3
        var fullSize, outOrigin, outStep, srcOrigin, srcScale: SIMD2<Float>
        var distortion: Float
        var project: UInt32 = 0
    }
    /// Must match LensParams in Spatial.metal.
    private struct LensParams {
        var toSource: simd_float3x3
        var outOrigin, outStep, sourceSize: SIMD2<Float>
        var radius, focus: Float
    }
    /// Must match FringeParams in Spatial.metal.
    private struct FringeParams {
        var toLMS = OKLab.fromLinearP3, toLab = OKLab.toLab, fromLab = OKLab.fromLab, fromLMS = OKLab.fromLMS
        var fringe, sigma: Float
    }

    /// Writes the picture into `target`, which is `frame` at the scale of `source`. `sourceFrame` is where `source` sits in the full
    /// frame: it is the frame itself, or a larger region when distortion reads from outside it (see `sourceRect`). Order: warp,
    /// fringe removal, the Detail steps, lens blur (with `depth`, the frame's matte), halation, then glow. Every intermediate texture lives as long as the command buffer.
    /// With a crop (`geometry`), `frame` is in output pixels and `sourceFrame` in source pixels; the blurs measure the output.
    /// `edge`: the long edge the blurs are sized against, in output pixels; nil is the output's. The editor passes its crop window's.
    func encode(_ source: MTLTexture, sourceFrame: CGRect, into target: MTLTexture, frame: CGRect, fullSize: CGSize,
                recipe: Recipe, geometry: CropGeometry? = nil, edge: Double? = nil, depth: MTLTexture? = nil, scratch pool: Scratch? = nil, on cb: MTLCommandBuffer) throws {
        let p = Params(recipe.detail), o = Self.optics(recipe.optics), amount = Float(recipe.effects.clamped().glow), red = Self.halation(recipe), (w, h) = Self.outputSize(source: source, sourceFrame: sourceFrame, frame: frame)
        let g = Self.cropping(geometry), out = g?.outputSize ?? fullSize
        let k = Double(w) / Double(frame.width), edge = edge ?? Double(max(out.width, out.height))
        let full = p.sigmas(edge: edge)
        func sigma(_ fullSizeSigma: Double) -> Float { Float(max(fullSizeSigma * k, 0.5)) }
        Self.largestEdge.withLock { $0 = max($0, w, h) }
        let grid = MTLSize(width: w, height: h, depth: 1)
        func run(_ pipeline: MTLComputePipelineState, _ textures: [MTLTexture], _ setup: (MTLComputeCommandEncoder) -> Void = { _ in }) throws {
            try self.run(pipeline, textures, grid: grid, on: cb, setup)
        }
        let disc = depth == nil ? 0 : Self.lensRadius(recipe, edge: edge), last = amount == 0 && red == 0 && disc == 0
        let pool = pool ?? Scratch(gpu: gpu)
        pool.rewind()
        func texture() throws -> MTLTexture { try pool.take(w, h) }
        let scratch = try texture()
        func blur(_ input: MTLTexture, _ s: Float) throws -> MTLTexture {
            try self.blur(input, sigma: s, scratch: scratch, into: texture(), on: cb)
        }

        // Whichever step is last writes straight into `target`: a warp or fringe pass must change nothing but what it is for.
        var source = source
        if o.distortion != 0 || sourceFrame != frame || g != nil {
            var wp = WarpParams(fullSize: SIMD2(Float(fullSize.width), Float(fullSize.height)), outOrigin: SIMD2(Float(frame.minX), Float(frame.minY)),
                                outStep: SIMD2(Float(frame.width) / Float(w), Float(frame.height) / Float(h)),
                                srcOrigin: SIMD2(Float(sourceFrame.minX), Float(sourceFrame.minY)),
                                srcScale: SIMD2(Float(source.width) / Float(sourceFrame.width), Float(source.height) / Float(sourceFrame.height)),
                                distortion: Float(o.distortion))
            if let g { wp.homography = g.homography; wp.project = 1 }
            let warped = o.fringe == 0 && p.isNeutral && last ? target : try texture()
            try run(warp, [source, warped]) { $0.setBytes(&wp, length: MemoryLayout<WarpParams>.stride, index: 0) }
            source = warped
        }
        if o.fringe > 0 {
            var fp = FringeParams(fringe: o.fringe, sigma: sigma(2))
            let lightness = try texture()
            try run(labL, [source, lightness]) { $0.setBytes(&fp, length: MemoryLayout<FringeParams>.stride, index: 0) }
            let gf = try blur(lightness, sigma(2))
            let fixed = p.isNeutral && last ? target : try texture()
            try run(fringe, [source, gf, fixed]) { $0.setBytes(&fp, length: MemoryLayout<FringeParams>.stride, index: 0) }
            source = fixed
        }
        if !p.isNeutral {
            let detailed = last ? target : try texture()
            let packed = try texture()
            try run(pack, [source, packed])
            var smooth = Bilateral(texture: packed)
            if p.noise > 0 {
                let radius = Int32(min(max(ceil(2 * k), 1), 6))
                var range = 0.15 + 0.35 * p.noise
                let out = try texture()
                var r = radius
                try run(bilateral, [packed, out]) { $0.setBytes(&r, length: 4, index: 0); $0.setBytes(&range, length: 4, index: 1) }
                smooth = Bilateral(texture: out)
            }
            let gs = p.needsGs ? try blur(packed, sigma(full.s)) : packed
            let gt = p.needsGt ? try blur(packed, sigma(full.t)) : packed
            let gc = p.needsGc ? try blur(packed, sigma(full.c)) : packed
            var gn = packed
            if p.colourNoise > 0 {
                let r = try texture()
                try run(ratio, [source, r])
                gn = try blur(r, sigma(full.n))
            }
            var params = p
            try run(apply, [source, packed, smooth.texture, gs, gt, gc, gn, detailed]) { $0.setBytes(&params, length: MemoryLayout<Params>.stride, index: 0) }
            source = detailed
        }
        if let depth, disc > 0 {
            var lp = LensParams(toSource: g?.homography ?? matrix_identity_float3x3, outOrigin: SIMD2(Float(frame.minX), Float(frame.minY)),
                                outStep: SIMD2(Float(frame.width) / Float(w), Float(frame.height) / Float(h)),
                                sourceSize: SIMD2(Float(fullSize.width), Float(fullSize.height)),
                                radius: Float(disc * k), focus: Float(min(max(recipe.detail.focus.isFinite ? recipe.detail.focus : 1, 0), 1)))
            let weighted = try texture()
            try run(defocus, [source, depth, weighted]) { $0.setBytes(&lp, length: MemoryLayout<LensParams>.stride, index: 0) }
            let soft = try blur(weighted, sigma(Self.lensSoftness(disc)))
            let blurred = amount == 0 && red == 0 ? target : try texture()
            try run(lens, [source, weighted, soft, blurred]) { $0.setBytes(&lp, length: MemoryLayout<LensParams>.stride, index: 0) }
            source = blurred
        }
        guard amount > 0 || red > 0 else { return }

        // Both key on brightness after exposure and push, as develop will apply them; the blurs are the output's, never the amount's.
        var gain = Float(exp2(min(max(recipe.exposure.isFinite ? recipe.exposure : 0, -8), 8) + min(max(recipe.film.push.isFinite ? recipe.film.push : 0, -2), 2)))
        func spread(_ from: MTLTexture, sigma s: Double, tint: SIMD3<Float>, into to: MTLTexture) throws {
            var tint = tint
            let lit = try texture()
            try run(bright, [from, lit]) { $0.setBytes(&gain, length: 4, index: 0) }
            let blurred = try blur(lit, sigma(s))
            try run(glow, [from, blurred, to]) { $0.setBytes(&tint, length: MemoryLayout<SIMD3<Float>>.stride, index: 0) }
        }
        if red > 0 {
            let ringed = amount == 0 ? target : try texture()
            try spread(source, sigma: Self.halationSigma(edge: edge), tint: SIMD3(1, 0.22, 0.05) * (red * 0.6), into: ringed)
            source = ringed
        }
        if amount > 0 { try spread(source, sigma: Self.glowSigma(edge: edge), tint: SIMD3(repeating: amount * 0.6), into: target) }
    }

    private struct Bilateral { let texture: MTLTexture }

    /// Working textures that one render's pre-passes share. Each pass takes them in the same order from the start, so a later
    /// pass reuses an earlier one's instead of making its own: the passes run one after another on one command buffer, and its
    /// hazard tracking orders the reuse. A pass never reads a working texture after it ends, since its result is in `target`.
    final class Scratch {
        private let gpu: GPU
        private var made: [MTLTexture] = [], next = 0
        init(gpu: GPU) { self.gpu = gpu }

        func take(_ w: Int, _ h: Int) throws -> MTLTexture {
            defer { next += 1 }
            if next < made.count, made[next].width == w, made[next].height == h { return made[next] }
            let t = try gpu.texture(width: w, height: h)
            if next < made.count { made[next] = t } else { made.append(t) }
            return t
        }

        func rewind() { next = 0 }
    }

    private func run(_ pipeline: MTLComputePipelineState, _ textures: [MTLTexture], grid: MTLSize, on cb: MTLCommandBuffer,
                     _ setup: (MTLComputeCommandEncoder) -> Void) throws {
        guard let e = cb.makeComputeCommandEncoder() else { throw RenderGraphError.couldNotStart }
        e.setComputePipelineState(pipeline)
        for (i, t) in textures.enumerated() { e.setTexture(t, index: i) }
        setup(e)
        e.dispatchThreads(grid, threadsPerThreadgroup: MTLSize(width: min(grid.height > 1 ? 16 : 64, grid.width), height: grid.height > 1 ? 16 : 1, depth: 1))
        e.endEncoding()
    }

    /// A Gaussian blur of `input` into `out`, or a new texture, edges clamped. `scratch` is the same size and is overwritten.
    func blur(_ input: MTLTexture, sigma: Float, scratch: MTLTexture, into out: MTLTexture? = nil, on cb: MTLCommandBuffer) throws -> MTLTexture {
        let w = input.width, h = input.height, out = try out ?? gpu.texture(width: w, height: h)
        let both = [SIMD2<Int32>(1, 0), SIMD2<Int32>(0, 1)]
        switch BlurPlan(sigma: sigma) {
        case .taps(let radius):
            let taps = BlurPlan.pairs(sigma: sigma, radius: radius)
            guard let buffer = gpu.device.makeBuffer(bytes: taps, length: taps.count * MemoryLayout<SIMD2<Float>>.stride, options: .storageModeShared) else { throw GPUError.outOfMemory }
            var count = Int32(taps.count)
            for (from, to, axis) in [(input, scratch, both[0]), (scratch, out, both[1])] {
                var axis = axis
                try run(blurPass, [from, to], grid: MTLSize(width: w, height: h, depth: 1), on: cb) {
                    $0.setBuffer(buffer, offset: 0, index: 0); $0.setBytes(&count, length: 4, index: 1); $0.setBytes(&axis, length: 8, index: 2)
                }
            }
        case .boxes(let radius):
            // Six passes ping-pong between `scratch` and `out`, three per axis, and end in `out`.
            var from = input, r = Int32(radius)
            for (i, axis) in (both.flatMap { [$0, $0, $0] }).enumerated() {
                let to = i % 2 == 0 ? scratch : out
                var axis = axis
                let lines = axis.x != 0 ? h : w
                try run(boxPass, [from, to], grid: MTLSize(width: lines, height: 1, depth: 1), on: cb) {
                    $0.setBytes(&r, length: 4, index: 0); $0.setBytes(&axis, length: 8, index: 1)
                }
                from = to
            }
        }
        return out
    }
}

/// How a blur of a given sigma (texture pixels) is done. Small sigmas are an exact Gaussian by bilinear tap pairs; above `tapsLimit`
/// the cost of that grows with sigma, so three box passes per axis stand in, at a cost that does not.
enum BlurPlan: Equatable {
    case taps(radius: Int)
    case boxes(radius: Int)
    static let tapsLimit: Float = 8

    init(sigma: Float) {
        if sigma <= Self.tapsLimit { self = .taps(radius: Int(ceil(3 * sigma))); return }
        // Three boxes of odd width w have variance (w^2 - 1) / 4.
        self = .boxes(radius: Int(((4 * sigma * sigma + 1).squareRoot() - 1) / 2 + 0.5))
    }

    /// How far the blur reaches, per axis, in pixels. The tile halo has to cover it.
    var reach: Int {
        switch self { case .taps(let r): r; case .boxes(let r): 3 * r }
    }

    /// Texture reads per pixel for both axes, for a picture whose rows are `rowLength` long.
    func readsPerPixel(rowLength: Int) -> Double {
        switch self {
        case .taps(let r): 2 * Double(1 + 2 * ((r + 1) / 2))
        case .boxes(let r): 2 * 3 * (2 + Double(2 * r + 1) / Double(rowLength))
        }
    }

    /// (offset, weight) for the centre, then one entry per pair of neighbouring one-sided taps, merged into one linear fetch.
    static func pairs(sigma: Float, radius: Int) -> [SIMD2<Float>] {
        let w = (0...radius).map { exp(-Double($0 * $0) / (2 * Double(sigma) * Double(sigma))) }
        let total = w[0] + 2 * w.dropFirst().reduce(0, +)
        var taps = [SIMD2<Float>(0, Float(w[0] / total))]
        var i = 1
        while i <= radius {
            if i + 1 <= radius {
                let sum = w[i] + w[i + 1]
                taps.append(SIMD2(Float((Double(i) * w[i] + Double(i + 1) * w[i + 1]) / sum), Float(sum / total)))
                i += 2
            } else {
                taps.append(SIMD2(Float(i), Float(w[i] / total))); i += 1
            }
        }
        return taps
    }
}
