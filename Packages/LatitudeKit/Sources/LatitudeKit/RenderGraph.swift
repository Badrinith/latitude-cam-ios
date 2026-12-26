import Foundation
import Metal
import CoreGraphics
import simd

/// `.hdr` is the SDR picture with its gain `g` (HDRGain) in alpha; the colour is the same bit for bit.
/// `.screen` is the same picture in linear light times `g`, alpha 1, for an HDR layer; the Exporter never uses it.
public enum Display: Sendable { case sdr, hdr, screen }

/// Why a render could not happen: the shader is not in the bundle, or the GPU would not start the work.
public enum RenderGraphError: Error { case shaderMissing, couldNotStart }

/// Must match DevelopParams in Develop.metal.
private struct DevelopParams {
    var whiteBalance: simd_float3x3
    var gains: SIMD4<Float>
    var origin: SIMD2<Float>
    var step: SIMD2<Float>
    var exposure: Float
    var contrast: Float
    var white: Float
    var grainAmount: Float
    var grainFrequency: Float
    var longEdge: Float
    var seed: UInt32
    var toneContrast: Float
    var highlights: Float
    var shadows: Float
    var blacks: Float
    var saturation: Float
    var vibrance: Float
    var curveOn: UInt32
    var filmSaturation: Float
    var fade: Float
    var pivot: Float
    var mono: SIMD4<Float>
    var shadowTint: SIMD4<Float>
    var highlightTint: SIMD4<Float>
    var toLMS: simd_float3x3, toLab: simd_float3x3, fromLab: simd_float3x3, fromLMS: simd_float3x3
    var mixerOn: UInt32
    var gradeOn: UInt32
    var gradeBalance: Float
    var gradeShadows: SIMD4<Float>
    var gradeMidtones: SIMD4<Float>
    var gradeHighlights: SIMD4<Float>
    var fullSize: SIMD2<Float>
    var vignette: Float
    var vignetteMid: Float
    var picture: SIMD4<Float>
    var leak: Float
    var dust: Float
    var border: UInt32
    var stamp: SIMD4<Int32>
    var toSource = matrix_identity_float3x3
    var sourceSize = SIMD2<Float>.zero
    var maskCount: UInt32 = 0
    var showMask: Int32 = -1
    var hdrStops: Float = 0       // stops of HDR headroom; 0 is SDR
    var screen: UInt32 = 0        // 1: write decoded linear light times the gain, alpha 1
    var modelOn: UInt32 = 0       // 1: the stock's film model replaces stage 4b's gains, power curve and film saturation
    var modelStrength: Float = 0
    var S = matrix_identity_float3x3, C = matrix_identity_float3x3   // sensitivity and dye
    var gamma: Float = 1          // the green curve's slope at mid grey
    var huesOn: UInt32 = 0        // 1: the stock's own hues move
    var brightness: Float = 0     // the mid tones, -1...1
    var grainRoughness: Float = 0
    var lutStrength: Float = 0    // 0 skips the film's LUT
}

/// The tone tools a mask can move. Must match LocalTone in Develop.metal, whose size is padded to 96.
private struct LocalTone {
    var whiteBalance: simd_float3x3
    var exposure, white, toneContrast, highlights, shadows, blacks, saturation, vibrance: Float
    var curveOn: UInt32
    var brightness: Float
    private var pad: (UInt32, UInt32) = (0, 0)

    init(_ p: DevelopParams) {
        whiteBalance = p.whiteBalance; exposure = p.exposure; white = p.white; toneContrast = p.toneContrast
        highlights = p.highlights; shadows = p.shadows; blacks = p.blacks; saturation = p.saturation; vibrance = p.vibrance
        curveOn = p.curveOn; brightness = p.brightness
    }
}

/// Must match MaskParams in Develop.metal. `kind`: 0 brightness, 1 colour, 2 brush, 3 subject, 4 depth, 5 gradient, 6 oval. `hue` and `range` in radians.
private struct MaskParams {
    var tone: LocalTone
    var kind, invert, apply: UInt32
    var amount, low, high, feather, hue, range: Float
    var shape: SIMD4<Float>
}

/// Turns a linear picture and a recipe into display pixels, in one compute pass.
public struct RenderGraph: Sendable {
    private let gpu: GPU
    private let pipeline: MTLComputePipelineState
    private let spatialPass: SpatialPass
    private let maskRaster: MaskRaster
    private let retouchPass: RetouchPass
    /// A 1 x 1 texture of zeros, bound where no brush is. Made once: the viewfinder encodes several times a frame.
    nonisolated(unsafe) private let empty: MTLTexture     // MTLTexture is not Sendable; this one is never written after init

    /// The same for a film without a LUT.
    nonisolated(unsafe) private let noLUT: MTLTexture

    /// Compiles Develop.metal once.
    public init(gpu: GPU) throws {
        guard let url = Bundle.module.url(forResource: "Develop", withExtension: "metal", subdirectory: "Shaders") else { throw RenderGraphError.shaderMissing }
        let options = MTLCompileOptions()
        options.mathMode = .safe                         // the tests hold mid grey to a few thousandths
        let library = try gpu.device.makeLibrary(source: try String(contentsOf: url, encoding: .utf8), options: options)
        guard let function = library.makeFunction(name: "develop") else { throw RenderGraphError.shaderMissing }
        self.gpu = gpu
        self.pipeline = try gpu.device.makeComputePipelineState(function: function)
        self.spatialPass = try SpatialPass(gpu: gpu)
        self.maskRaster = try MaskRaster(gpu: gpu)
        self.retouchPass = try RetouchPass(gpu: gpu)
        self.empty = try Self.zeroTexture(gpu)
        guard let none = LUT.texture(Cube(size: 1, values: [.zero]), gpu) else { throw GPUError.outOfMemory }
        self.noLUT = none
    }

    /// `frame` says where this image sits in the full frame, so a tile gets the same grain as the whole.
    /// `seed` picks the grain field: give every render of one photograph the same seed.
    /// `asShot` is the white the camera measured; the recipe's temperature and tint move away from it.
    /// `geometry` crops, turns and straightens the picture: `frame` is then in its output pixels, and the result is the output's.
    /// Nil, or a neutral crop, renders as before crops existed.
    public func render(_ image: LinearImage, recipe: Recipe, asShot: WhitePoint = .d65, display: Display = .sdr,
                       frame: CGRect? = nil, grain: Bool = true, seed: UInt32 = 0, spatial: Bool = true, sourceFrame: CGRect? = nil,
                       geometry: CropGeometry? = nil, stamp: StampDate? = nil, picture: CGRect? = nil, showMask: Int? = nil, mattes: MaskMattes = .none,
                       patches: PatchReader? = nil) throws -> MTLTexture {
        try render(image, recipe: recipe, stock: FilmStock.stock(id: recipe.film.stockID), asShot: asShot, display: display,
                   frame: frame, grain: grain, seed: seed, spatial: spatial, sourceFrame: sourceFrame, geometry: geometry,
                   stamp: stamp, picture: picture, showMask: showMask, mattes: mattes, patches: patches)
    }

    /// As above, with the stock given directly instead of found by the recipe's stock id (tests use stocks not in the list).
    func render(_ image: LinearImage, recipe: Recipe, stock: FilmStock, asShot: WhitePoint = .d65, display: Display = .sdr,
                frame: CGRect? = nil, grain: Bool = true, seed: UInt32 = 0, spatial: Bool = true, sourceFrame: CGRect? = nil,
                geometry: CropGeometry? = nil, stamp: StampDate? = nil, picture: CGRect? = nil, showMask: Int? = nil, mattes: MaskMattes = .none,
                patches: PatchReader? = nil) throws -> MTLTexture {
        let g = spatial ? SpatialPass.cropping(geometry) : nil
        let whole = CGRect(origin: .zero, size: image.fullSize), shown = frame ?? CGRect(origin: .zero, size: g?.outputSize ?? image.fullSize)
        let (w, h) = spatial && SpatialPass.needed(recipe, geometry: g)
            ? SpatialPass.outputSize(source: image.texture, sourceFrame: sourceFrame ?? (g == nil ? shown : whole), frame: shown) : (image.width, image.height)
        let output = try gpu.texture(width: w, height: h)
        guard let cb = gpu.developQueue.makeCommandBuffer() else { throw RenderGraphError.couldNotStart }
        try encode(image.texture, fullSize: image.fullSize, recipe: recipe, stock: stock, asShot: asShot, display: display, into: output, on: cb, frame: frame, grain: grain, seed: seed,
                   spatial: spatial, sourceFrame: sourceFrame, geometry: g, stamp: stamp, picture: picture, showMask: showMask, mattes: mattes, patches: patches)
        cb.commit()
        cb.waitUntilCompleted()
        if let error = cb.error { throw error }
        return output
    }

    /// Encodes one develop pass onto `commandBuffer` and returns at once. The caller commits and, for a screen, presents.
    /// `source`: linear rgba16Float in the working space. `target`: any texture the device can write from a compute
    /// kernel, any size; the source is sampled smoothly when the sizes differ.
    /// `fullSize` and `frame` place the picture in the full frame for grain, as in `render`.
    /// `spatial: false` skips the Detail pre-pass (the viewfinder never runs it), and with it the crop; `sourceFrame` is where
    /// `source` sits, `frame` when nil (the whole source with a crop).
    /// `geometry`: as in `render`. `fullSize` stays the source's; `frame`, grain, vignette and the blurs follow the output.
    /// `stamp`: the day the date stamp prints, when the recipe turns it on. `picture`: where the effects and the vignette sit, in
    /// the same pixels as `frame`; nil is the whole output. The editor passes the crop window.
    public func encode(_ source: MTLTexture, fullSize: CGSize, recipe: Recipe, asShot: WhitePoint = .d65, display: Display = .sdr, into target: MTLTexture,
                       on commandBuffer: MTLCommandBuffer, frame: CGRect? = nil, grain: Bool = true, seed: UInt32 = 0,
                       spatial: Bool = true, sourceFrame: CGRect? = nil, geometry: CropGeometry? = nil,
                       stamp: StampDate? = nil, picture: CGRect? = nil, showMask: Int? = nil, mattes: MaskMattes = .none,
                       patches: PatchReader? = nil) throws {
        try encode(source, fullSize: fullSize, recipe: recipe, stock: FilmStock.stock(id: recipe.film.stockID), asShot: asShot,
                   display: display, into: target, on: commandBuffer, frame: frame, grain: grain, seed: seed, spatial: spatial, sourceFrame: sourceFrame,
                   geometry: geometry, stamp: stamp, picture: picture, showMask: showMask, mattes: mattes, patches: patches)
    }

    func encode(_ source: MTLTexture, fullSize: CGSize, recipe: Recipe, stock: FilmStock, asShot: WhitePoint = .d65, display: Display = .sdr, into target: MTLTexture,
                on commandBuffer: MTLCommandBuffer, frame: CGRect? = nil, grain: Bool = true, seed: UInt32 = 0,
                spatial: Bool = true, sourceFrame: CGRect? = nil, geometry: CropGeometry? = nil,
                stamp: StampDate? = nil, picture: CGRect? = nil, showMask: Int? = nil, mattes: MaskMattes = .none,
                patches: PatchReader? = nil) throws {
        var recipe = recipe
        if mattes.depth == nil { recipe.detail.blur = 0 }     // lens blur reads the depth
        let g = spatial ? SpatialPass.cropping(geometry) : nil
        let sourceSize = fullSize
        let fullSize = g?.outputSize ?? sourceSize      // from here on, the output's size: grain, vignette and `frame` follow it
        let film = recipe.film
        let strength = min(max(film.strength, 0), 1), grainSize = min(max(film.grainSize, 0), 1)
        let grainAmount = min(max(film.grain, 0), 1)
        let push = min(max(film.push, -2), 2), fade = min(max(stock.fade * strength + film.fade, 0), 1)
        let frame = frame ?? CGRect(origin: .zero, size: fullSize)
        let sourceFrame = sourceFrame ?? (g == nil ? frame : CGRect(origin: .zero, size: sourceSize))
        let gains = (1 - strength) + stock.gains * strength
        let effects = recipe.effects.clamped()
        let border: UInt32 = switch effects.border { case .none: 0; case .black: 1; case .white: 2; case .film: 3 }
        // A picture with no area (or not finite) would divide by zero in the kernel: the whole output instead.
        let whole = CGRect(origin: .zero, size: fullSize)
        let picture = picture.flatMap { $0.width > 0 && $0.height > 0 && $0.width.isFinite && $0.height.isFinite
                                                 && $0.minX.isFinite && $0.minY.isFinite ? $0 : nil } ?? whole
        func tool(_ v: Double) -> Float { Float(min(max(v, -1), 1)) }
        // A wheel is an OKLab a/b offset, amount * 0.06 along its hue, and its brightness in stops of lightness.
        func wheel(_ w: GradeWheel) -> SIMD4<Float> {
            let h = w.hue * .pi / 180, a = min(max(w.amount, 0), 1) * 0.06
            return SIMD4(Float(a * cos(h)), Float(a * sin(h)), 0.5 * tool(w.brightness), 0)
        }
        // Black and white: the stock's own by its strength, or the tool's, whichever is more. The tool's alone has no tint.
        func mono(_ r: Recipe) -> SIMD4<Float> {
            let own = min(max(r.mono.isFinite ? r.mono : 0, 0), 1)
            guard let tint = stock.mono else { return own > 0 ? SIMD4(1, 1, 1, Float(own)) : .zero }
            return SIMD4(SIMD3<Float>(tint), Float(max(strength, own)))
        }
        // The base's parameters, and with a mask's deltas applied, the variant's tone.
        func developParams(_ recipe: Recipe) -> DevelopParams { DevelopParams(
            whiteBalance: WhiteBalance.matrix(asShot: asShot, temperature: recipe.temperature, tint: recipe.tint),
            gains: SIMD4(SIMD3<Float>(gains), 1),
            origin: SIMD2(Float(frame.minX), Float(frame.minY)),
            // Per target pixel, so a scaled preview lands each pixel where it sits in the full frame and shows the same grain field.
            step: SIMD2(Float(frame.width) / Float(target.width), Float(frame.height) / Float(target.height)),
            exposure: Float(pow(2, min(max(recipe.exposure, -8), 8) + push)),
            contrast: Float((1 + (stock.contrast - 1) * strength) * (1 + push * 0.08)),
            // At least 0.6: below that the S-curve's constant k is not positive.
            white: Float(max(stock.shoulder(at: strength) * 0.18 * pow(2, -Double(tool(recipe.whites))), 0.6)),
            grainAmount: grain ? Float(grainAmount * 0.08 * (1 + max(0, push) * 0.3)) : 0,
            grainFrequency: Float(48 + 400 * (1 - grainSize)),
            longEdge: Float(max(fullSize.width, fullSize.height)),
            seed: seed,
            toneContrast: tool(recipe.contrast), highlights: tool(recipe.highlights), shadows: tool(recipe.shadows),
            blacks: tool(recipe.blacks), saturation: tool(recipe.saturation), vibrance: tool(recipe.vibrance), curveOn: recipe.curve.isIdentity ? 0 : 1,
            filmSaturation: Float(1 + (stock.saturation - 1) * strength), fade: Float(fade), pivot: Float(0.18 * pow(2, push)),
            mono: mono(recipe),
            shadowTint: SIMD4(SIMD3<Float>(stock.shadowTint * strength * 0.4), 0),
            highlightTint: SIMD4(SIMD3<Float>(stock.highlightTint * strength * 0.4), 0),
            toLMS: OKLab.fromLinearP3, toLab: OKLab.toLab, fromLab: OKLab.fromLab, fromLMS: OKLab.fromLMS,
            mixerOn: recipe.mixer.isNeutral ? 0 : 1, gradeOn: recipe.grade.isNeutral ? 0 : 1,   // balance alone changes nothing
            gradeBalance: Float(min(max(recipe.grade.balance, -1), 1)),
            gradeShadows: wheel(recipe.grade.shadows), gradeMidtones: wheel(recipe.grade.midtones), gradeHighlights: wheel(recipe.grade.highlights),
            fullSize: SIMD2(Float(fullSize.width), Float(fullSize.height)),
            vignette: tool(recipe.optics.vignette), vignetteMid: Float(min(max(recipe.optics.midpoint, 0), 1)),
            picture: SIMD4(Float(picture.minX), Float(picture.minY), Float(picture.width), Float(picture.height)),
            leak: Float(effects.leak), dust: Float(effects.dust),
            border: border,
            stamp: effects.dateStamp ? stamp.map { SIMD4(Int32($0.day), Int32($0.month), Int32($0.year), 1) } ?? .zero : .zero,
            brightness: tool(recipe.brightness), grainRoughness: Float(min(max(film.roughness.isFinite ? film.roughness : 0, 0), 1))) }
        var params = developParams(recipe)

        // Spots first, on the linear source: everything after sees the retouched picture.
        let raw = try retouchPass.encode(recipe.clamped().spots, source: source, sourceFrame: sourceFrame, fullSize: sourceSize,
                                         patches: patches, on: commandBuffer)
        // The pre-pass writes the frame, at the source's scale; the command buffer keeps that texture alive until it completes.
        // The base's runs only when its own recipe needs one; a mask with Detail gets its own below.
        // One set of working textures for every pre-pass here, so each Detail mask adds only its own result.
        let scratch = SpatialPass.Scratch(gpu: gpu)
        func prePass(_ r: Recipe) throws -> MTLTexture {
            let (w, h) = SpatialPass.outputSize(source: raw, sourceFrame: sourceFrame, frame: frame)
            let detailed = try gpu.texture(width: w, height: h)
            try spatialPass.encode(raw, sourceFrame: sourceFrame, into: detailed, frame: frame, fullSize: sourceSize, recipe: r,
                                   geometry: g, edge: Double(max(picture.width, picture.height)), depth: mattes.depth, scratch: scratch, on: commandBuffer)
            return detailed
        }
        var unmasked = recipe; unmasked.masks = []
        let source = spatial && SpatialPass.needed(unmasked, geometry: g) ? try prePass(recipe) : raw
        // Masks: the rendered ones, and the shown one even when it changes nothing (apply 0), in recipe order, at most 8.
        let shown = showMask.flatMap { $0 >= 0 && $0 < min(recipe.masks.count, Mask.limit) ? $0 : nil }
        var active = recipe.renderedMasks.map { (index: $0.index, mask: $0.mask, apply: true) }
        if let shown, !active.contains(where: { $0.index == shown }) {
            active.append((shown, recipe.masks[shown].clamped(), false))
            active.sort { $0.index < $1.index }
        }
        var masks: [MaskParams] = [], rows: [SIMD4<Float>] = [], brushes: [MTLTexture?] = []
        var variants = [MTLTexture?](repeating: source, count: Mask.limit)
        let baseRows = recipe.curve.isIdentity ? [SIMD4<Float>](repeating: .zero, count: 256) : ToneCurve.combined(recipe.curve)
        for (_, m, apply) in active {
            // A neutral shown mask is never developed, so `applying`, which clamps the base, never touches its tone.
            var tone = LocalTone(apply ? developParams(recipe.applying(m, asShot: asShot)) : params)
            if !m.local.curve.isIdentity {
                tone.curveOn = 1
                rows += ToneCurve.composed(recipe.curve, then: m.local.curve)
            } else { rows += baseRows }
            // Without its matte a Depth mask is plain coverage of the empty texture, so a band from 0 still selects nothing.
            let kind: UInt32 = switch m.kind {
            case .brightness: 0; case .colour: 1; case .brush: 2; case .subject: 3; case .depth: mattes.depth == nil ? 3 : 4
            case .linear: 5; case .radial: 6
            }
            masks.append(MaskParams(tone: tone, kind: kind, invert: m.invert ? 1 : 0, apply: apply ? 1 : 0, amount: Float(m.amount),
                                    low: Float(m.low), high: Float(m.high), feather: Float(m.feather),
                                    hue: Float(m.hue * .pi / 180), range: Float(m.range * .pi / 180), shape: SIMD4<Float>(m.shape)))
            let coverage: MTLTexture? = switch m.kind {     // nil binds the empty texture: a missing matte selects nothing
            case .brush: try maskRaster.encode(m.strokes, fullSize: sourceSize, on: commandBuffer)
            case .subject: mattes.subject
            case .depth: mattes.depth
            case .brightness, .colour, .linear, .radial: nil
            }
            brushes.append(coverage)
            if spatial && apply && m.local.hasDetail { variants[masks.count - 1] = try prePass(recipe.applying(m, asShot: asShot)) }
        }
        params.maskCount = UInt32(masks.count)
        params.hdrStops = display == .sdr ? 0 : HDRGain.headroomStops
        params.screen = display == .screen ? 1 : 0
        params.showMask = Int32(shown.flatMap { s in active.firstIndex { $0.index == s } } ?? -1)
        params.toSource = g?.homography ?? matrix_identity_float3x3
        params.sourceSize = SIMD2(Float(sourceSize.width), Float(sourceSize.height))
        // At strength 0 the model is off, so a modelled stock at 0 is Neutral bit for bit, as every other stock is.
        let model = strength > 0 ? stock.model : nil
        // 768 floats, 3 KB: setBytes below, as the curve. No model is skipped by the shader, so one unread entry is bound.
        // shortcut: the table is rebuilt every encode (microseconds); cache it on the stock if it ever shows in a profile.
        var curves = model?.table() ?? [0]
        if let model {
            func matrix(_ m: [Double]) -> simd_float3x3 {
                let f = m.map(Float.init)
                return simd_float3x3(rows: [SIMD3(f[0], f[1], f[2]), SIMD3(f[3], f[4], f[5]), SIMD3(f[6], f[7], f[8])])
            }
            params.modelOn = 1; params.modelStrength = Float(strength)
            params.S = matrix(model.sensitivity); params.C = matrix(model.dye)
            params.gamma = Float(FilmModel.gamma(curves.map(Double.init)))
        }

        // A model has its own colours. No hues are skipped by the shader, so one unread entry is bound.
        var filmBands = strength > 0 && model == nil ? stock.bands(strength: strength) : []
        if filmBands.isEmpty { filmBands = [.zero] } else { params.huesOn = 1 }

        let lut = strength > 0 ? stock.lut?.texture(gpu) : nil
        if lut != nil { params.lutStrength = Float(strength) }

        guard let encoder = commandBuffer.makeComputeCommandEncoder() else { throw RenderGraphError.couldNotStart }
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(source, index: 0)
        encoder.setTexture(target, index: 1)
        encoder.setBytes(&params, length: MemoryLayout<DevelopParams>.stride, index: 0)
        // 256 entries, 4 KB: setBytes is fine. An identity curve is skipped by the shader, so the viewfinder binds one unread entry.
        var table = recipe.curve.isIdentity ? [SIMD4<Float>.zero] : ToneCurve.combined(recipe.curve)
        encoder.setBytes(&table, length: table.count * MemoryLayout<SIMD4<Float>>.stride, index: 1)
        // Per band: centre in radians, then hue, saturation and brightness shifts. An off mixer is skipped, so one unread entry is bound.
        var bands = recipe.mixer.isNeutral ? [SIMD4<Float>.zero] : MixerBand.allCases.map { b -> SIMD4<Float> in
            let m = recipe.mixer[b]
            return SIMD4(Float(b.hue * .pi / 180), tool(m.hue), tool(m.saturation), tool(m.brightness))
        }
        encoder.setBytes(&bands, length: bands.count * MemoryLayout<SIMD4<Float>>.stride, index: 2)
        encoder.setBytes(&curves, length: curves.count * MemoryLayout<Float>.stride, index: 5)
        encoder.setBytes(&filmBands, length: filmBands.count * MemoryLayout<SIMD4<Float>>.stride, index: 6)
        encoder.setTextures(variants, range: 2..<(2 + Mask.limit))
        if masks.isEmpty {
            // Skipped by the shader, so one unread entry each, as the curve.
            var none = [SIMD4<Float>.zero]
            encoder.setBytes(&none, length: MemoryLayout<SIMD4<Float>>.stride, index: 3)
            encoder.setBytes(&none, length: MemoryLayout<SIMD4<Float>>.stride, index: 4)
        } else {
            encoder.setBytes(&masks, length: masks.count * MemoryLayout<MaskParams>.stride, index: 3)
            // 8 x 4 KB is over setBytes's limit.
            guard let curves = gpu.device.makeBuffer(bytes: rows, length: rows.count * MemoryLayout<SIMD4<Float>>.stride, options: .storageModeShared)
            else { throw GPUError.outOfMemory }
            encoder.setBuffer(curves, offset: 0, index: 4)
        }
        encoder.setTextures((0..<Mask.limit).map { $0 < brushes.count ? brushes[$0] ?? empty : empty }, range: 10..<(10 + Mask.limit))
        encoder.setTexture(lut ?? noLUT, index: 18)
        let group = MTLSize(width: 16, height: 16, depth: 1)
        encoder.dispatchThreads(MTLSize(width: target.width, height: target.height, depth: 1), threadsPerThreadgroup: group)
        encoder.endEncoding()
    }

    /// As `render` for a picture decoded smaller than its full size, in square tiles of `tile` pixels, each with a halo of context.
    /// The pre-pass then never works on more than a tile plus its halo, however large the picture is. Each tile is placed in the
    /// full frame (`frame`, `sourceFrame`), so grain and Detail agree with the whole-frame render. With a crop the tiles cover the
    /// output, at the picture's scale, and each decodes the source its pixels read.
    /// `stamp` and `picture` as in `encode`; every tile gets the whole output's `picture`.
    func renderInTiles(_ image: LinearImage, recipe: Recipe, asShot: WhitePoint, grain: Bool, seed: UInt32, tile: Int, display: Display = .sdr,
                       geometry: CropGeometry? = nil, stamp: StampDate? = nil, picture: CGRect? = nil, showMask: Int? = nil, mattes: MaskMattes = .none) throws -> MTLTexture {
        let g = SpatialPass.cropping(geometry), full = image.fullSize, out = g?.outputSize ?? full
        let kx = Double(image.width) / full.width, ky = Double(image.height) / full.height
        // The size the whole-frame render gives; the picture's own without a crop.
        let (w, h) = g == nil ? (image.width, image.height)
            : SpatialPass.outputSize(source: image.texture, sourceFrame: CGRect(origin: .zero, size: full), frame: CGRect(origin: .zero, size: out))
        let halo = Int(ceil(Double(SpatialPass.halo(recipe, fullSize: out)) * max(kx, ky))) + 2
        let sx = out.width / Double(w), sy = out.height / Double(h)
        let bounds = CGRect(x: 0, y: 0, width: w, height: h), pixels = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        func inFull(_ r: CGRect) -> CGRect { CGRect(x: r.minX / kx, y: r.minY / ky, width: r.width / kx, height: r.height / ky) }
        let output = try gpu.texture(width: w, height: h)
        for y in stride(from: 0, to: h, by: tile) { for x in stride(from: 0, to: w, by: tile) {
            try autoreleasepool {
                let region = CGRect(x: x, y: y, width: min(tile, w - x), height: min(tile, h - y))
                let outer = region.insetBy(dx: -Double(halo), dy: -Double(halo)).intersection(bounds)
                // With a crop the whole-frame render's step is the output's size over its rounded pixel size, per axis, which
                // is not quite 1 / kx: the tiles take that step, so they land where the whole frame's pixels do.
                let frame = g == nil ? inFull(outer) : CGRect(x: outer.minX * sx, y: outer.minY * sy, width: outer.width * sx, height: outer.height * sy)
                // A cropped or distorted picture reads from beyond `outer`: decode that, snapped out to whole pixels.
                let wanted = SpatialPass.sourceRect(for: frame, recipe: recipe, fullSize: full, geometry: g)
                let source = g == nil && wanted == frame ? outer : CGRect(x: floor(wanted.minX * kx), y: floor(wanted.minY * ky),
                                                                          width: ceil(wanted.maxX * kx) - floor(wanted.minX * kx),
                                                                          height: ceil(wanted.maxY * ky) - floor(wanted.minY * ky)).intersection(pixels)
                let part = try crop(image.texture, to: MTLRegionMake2D(Int(source.minX), Int(source.minY), Int(source.width), Int(source.height)))
                let rendered = try render(LinearImage(texture: part, fullSize: full), recipe: recipe, asShot: asShot, display: display, frame: frame,
                                          grain: grain, seed: seed, sourceFrame: inFull(source), geometry: g,
                                          stamp: stamp, picture: picture ?? CGRect(origin: .zero, size: out), showMask: showMask, mattes: mattes,
                                          patches: { _ in (image.texture, .zero) })      // a spot's source may lie in another tile
                guard let cb = gpu.developQueue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() else { throw RenderGraphError.couldNotStart }
                blit.copy(from: rendered, sourceSlice: 0, sourceLevel: 0,
                          sourceOrigin: MTLOrigin(x: Int(region.minX - outer.minX), y: Int(region.minY - outer.minY), z: 0),
                          sourceSize: MTLSize(width: Int(region.width), height: Int(region.height), depth: 1),
                          to: output, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: x, y: y, z: 0))
                blit.endEncoding()
                cb.commit()
                cb.waitUntilCompleted()
                if let error = cb.error { throw error }
            }
        } }
        return output
    }

    private static func zeroTexture(_ gpu: GPU) throws -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: 1, height: 1, mipmapped: false)
        d.storageMode = .shared
        guard let t = gpu.device.makeTexture(descriptor: d) else { throw GPUError.outOfMemory }
        var zero: UInt8 = 0
        t.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &zero, bytesPerRow: 1)
        return t
    }

    /// The `region` part of `texture`, as a texture of its own: a tile's halo comes off here.
    func crop(_ texture: MTLTexture, to region: MTLRegion) throws -> MTLTexture {
        let out = try gpu.texture(width: region.size.width, height: region.size.height)
        guard let cb = gpu.developQueue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() else { throw RenderGraphError.couldNotStart }
        blit.copy(from: texture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: region.origin, sourceSize: region.size,
                  to: out, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin())
        blit.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        if let error = cb.error { throw error }
        return out
    }
}
