import CoreImage
import Foundation
import LatitudeKit
import Metal
import Observation
import os
import QuartzCore
import simd
import Vision

/// The editor's live picture. The negative is decoded once by `open`; each `show` re-runs only the render graph, into the
/// attached layer's next drawable (or, with no layer, an offscreen texture of the decode's scale and the canvas's shape). One render at a time:
/// while one is on the GPU only the newest recipe shown waits, so a fast drag never queues behind itself.
@MainActor @Observable final class EditorRenderer {
    enum State: Equatable { case opening, ready(asShot: WhitePoint), failed }

    private(set) var state = State.opening
    /// Test hooks: renders started, and the recipe of the last one the GPU finished.
    private(set) var renders = 0
    private(set) var lastDrawn: Recipe?

    @ObservationIgnored private let developer: Developer
    @ObservationIgnored private let gpu: GPU
    @ObservationIgnored private var negative: OpenNegative?
    @ObservationIgnored private var layer: CAMetalLayer?
    /// Test hook: the picture drawn with no layer attached.
    @ObservationIgnored private(set) var offscreen: MTLTexture?
    /// A recipe and the mask tinted over it (never saved or exported).
    private struct Shown { var recipe: Recipe; var mask: UUID? }
    @ObservationIgnored private var waiting: Shown?        // shown, not yet started
    @ObservationIgnored private var current: Shown?        // the newest shown: what the picture must end on
    @ObservationIgnored private var inFlight = false
    @ObservationIgnored private var retryPending = false
    @ObservationIgnored private var retries = 0            // since the last render started; bounded so a dead layer stops trying
    @ObservationIgnored private var generation = 0         // bumped by each open; a stale decode or render writes nothing
    @ObservationIgnored private var opened = false
    @ObservationIgnored private var source: (id: UUID, source: Source, longEdge: Int, lens: Bool)?   // the last open, for a reopen
    /// Test hooks: the lens-correction flag of each open started, and the reopen a change of that flag started.
    @ObservationIgnored private(set) var opens: [Bool] = []
    /// Test hook: run once the thumbnails are on the GPU and done, before they are checked against a newer open.
    @ObservationIgnored var thumbnailsRendered: (() async -> Void)?
    /// The upright full size after a lens-correction reopen (it can change with the flag), so the screen can follow it.
    private(set) var reopenedSize: CGSize?
    /// The open negative's upright full size, in pixels (kept through a reopen until the new one is open). The crop's geometry
    /// and the canvas's shape follow from it.
    private(set) var fullSize: CGSize?
    @ObservationIgnored private(set) var sizeRequests: [Bool] = []   // test hook: the flag of each size asked for after a reopen
    @ObservationIgnored private(set) var reopening: Task<Void, Never>?
    private static let retryLimit = 60                     // × 16 ms: about a second
    @ObservationIgnored private var idlers: [CheckedContinuation<Void, Never>] = []
    @ObservationIgnored private var loggedSpotTime = false  // the 40-spot render time is logged once per session (builder's call 12)
    @ObservationIgnored private let log = Logger(subsystem: "com.latitude.cam.two", category: "editor")

    enum Subject: Equatable { case notAsked, finding, ready, none }
    /// The subject matte: not asked for (no Subject mask yet), being found, found, or none found.
    private(set) var subject = Subject.notAsked
    /// The frame has a depth matte.
    private(set) var hasDepth = false
    /// The frame's mattes, made once per editor session by `findMattes` and read by every render.
    @ObservationIgnored private(set) var mattes = MaskMattes.none
    @ObservationIgnored private var lumaTask: (generation: Int, task: Task<LumaImage?, Never>)?
    @ObservationIgnored private var depthFor: UUID?            // the frame the mattes belong to
    @ObservationIgnored private var subjectFor: UUID?          // set while its subject is found, and after

    /// Draws for an HDR layer (Display.screen) rather than SDR; a change redraws the picture.
    @ObservationIgnored var hdr = false { didSet { if hdr != oldValue { redraw() } } }

    init(developer: Developer, gpu: GPU) {
        self.developer = developer
        self.gpu = gpu
    }

    /// Decodes the negative; a recipe shown before this finishes is drawn when it does. A later open wins: this one's late
    /// result is dropped. Opening another negative forgets the last one's recipes; the first open keeps a recipe shown before it.
    func open(_ id: UUID, source: Source, longEdge: Int, lensCorrection: Bool = true) async {
        await open(id, source: source, longEdge: longEdge, lensCorrection: lensCorrection, keepingRecipes: false)
    }

    private func open(_ id: UUID, source: Source, longEdge: Int, lensCorrection: Bool, keepingRecipes: Bool) async {
        generation += 1
        let mine = generation
        if opened && !keepingRecipes { waiting = nil; current = nil }
        if keepingRecipes { waiting = current }
        opened = true
        self.source = (id, source, longEdge, lensCorrection)
        opens.append(lensCorrection)
        state = .opening
        negative = nil
        lumaTask = nil
        offscreen = nil
        lastDrawn = nil
        let result: Result<OpenNegative, Error>
        do { result = .success(try await developer.open(id, source: source, longEdge: longEdge, lensCorrection: lensCorrection)) } catch { result = .failure(error) }
        if keepingRecipes {
            sizeRequests.append(lensCorrection)
            let size = try? await developer.fullSize(id, source: source, lensCorrection: lensCorrection, cropped: false)
            if mine == generation, let size, size.width > 0, size.height > 0 { reopenedSize = size }
        }
        guard mine == generation else { return }
        switch result {
        case .success(let o):
            negative = o
            fullSize = o.image.fullSize
            state = .ready(asShot: o.asShot)
        case .failure(let error):
            log.error("editor could not open the negative: \(error, privacy: .public)")
            state = .failed
        }
        drawNext()
    }

    /// The layer to draw into from now on. Called again when its size changes: the last picture is drawn again at the new size.
    func attach(_ layer: CAMetalLayer) {
        self.layer = layer
        waiting = waiting ?? current
        retries = 0
        drawNext()
    }

    /// Drops the layer (its view is going away), unless another view's layer has replaced it already; later pictures go
    /// offscreen until a layer is attached.
    func detach(_ layer: CAMetalLayer) { if self.layer === layer { self.layer = nil } }

    /// Latest wins: replaces any recipe still waiting. `mask`: the mask, by id, tinted red where it selects.
    /// A change of `optics.lensCorrection` reopens the negative, as the decode is where it is applied; the recipes shown carry over.
    func show(_ recipe: Recipe, mask: UUID? = nil) {
        waiting = Shown(recipe: recipe, mask: mask)
        current = waiting
        retries = 0
        if var s = source, s.lens != recipe.optics.lensCorrection {
            s.lens = recipe.optics.lensCorrection; source = s     // at once: a second change before the task runs must not reopen twice
            reopening = Task { await open(s.id, source: s.source, longEdge: s.longEdge, lensCorrection: recipe.optics.lensCorrection, keepingRecipes: true) }
            return
        }
        drawNext()
    }

    /// Makes the frame's mattes, each once per session, off the main actor, redrawing the picture as each arrives (nothing waits
    /// for them). Depth always (a file read; `hasDepth` drives the panel). The subject (a decode and Vision) only once `recipe`
    /// has a Subject mask: call again when one appears. Cancelled before it finishes, the subject is left to be asked for again.
    func findMattes(for negative: Negative, recipe: Recipe, with maker: MatteMaker) async {
        if depthFor != negative.id {
            depthFor = negative.id; subjectFor = nil
            mattes = .none; hasDepth = false; subject = .notAsked
            let depth = await maker.mattes(for: negative, recipe: Self.reading(.depth)).depth
            guard depthFor == negative.id else { return }
            mattes.depth = depth; hasDepth = depth != nil
            redraw()
        }
        guard recipe.masks.contains(where: { $0.kind == .subject }), subjectFor != negative.id else { return }
        subjectFor = negative.id
        subject = .finding
        let found = await maker.mattes(for: negative, recipe: Self.reading(.subject)).subject
        guard depthFor == negative.id, subjectFor == negative.id else { return }
        if Task.isCancelled { subjectFor = nil; subject = .notAsked; return }
        mattes.subject = found; subject = found == nil ? .none : .ready
        redraw()
    }

    /// The open negative as log-luminance for the retouch finders: made once per frame, off the main actor, and nil if the GPU read failed
    /// (a failure is not kept, so the next ask tries again).
    func luma() async -> LumaImage? {
        guard let negative else { return nil }
        let mine = generation
        if let t = lumaTask, t.generation == mine { return await t.task.value }
        let gpu = gpu
        let task = Task.detached(priority: .userInitiated) { try? LumaImage.make(from: negative, gpu: gpu) }
        lumaTask = (mine, task)
        let image = await task.value
        if image == nil, lumaTask?.generation == mine { lumaTask = nil }
        return mine == generation ? image : nil
    }

    /// A recipe whose only mask reads `kind`'s matte: asks the matte maker for that one.
    private static func reading(_ kind: MaskKind) -> Recipe { var r = Recipe.neutral; r.masks = [Mask(kind: kind)]; return r }

    /// Draws the newest recipe again, as a new matte changes it.
    private func redraw() {
        waiting = waiting ?? current
        drawNext()
    }

    /// Small pictures of the open negative, one per recipe, all in one command buffer: no second decode. The negative is filtered
    /// down once to twice their size first, so fine detail does not alias. All nil before the negative is open, or when another
    /// frame is opened before they finish.
    func thumbnails(_ recipes: [Recipe], longEdge: Int) async -> [CGImage?] {
        let none = [CGImage?](repeating: nil, count: recipes.count)
        guard let opened = negative, longEdge > 0, let cb = gpu.developQueue.makeCommandBuffer(),
              let negative = try? opened.scaled(toLongEdge: longEdge * 2, gpu: gpu, on: cb) else { return none }
        let mine = generation
        let targets = recipes.map { r -> MTLTexture? in
            let size = Self.canvasSize(r.crop, fullSize: negative.image.fullSize, longEdge: longEdge)
            guard let t = try? gpu.texture(width: size.width, height: size.height),
                  (try? developer.encode(negative, recipe: r, into: t, on: cb, crop: false, mattes: mattes)) != nil else { return nil }
            return t
        }
        let ok = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            cb.addCompletedHandler { @Sendable cb in c.resume(returning: cb.status == .completed) }
            cb.commit()
        }
        await thumbnailsRendered?()
        guard ok, mine == generation else { return none }
        return targets.map { $0.flatMap(Self.cgImage) }
    }

    // The texture already holds display-encoded P3, so Core Image must not convert or re-encode it (as FrameImages).
    private static let displayP3 = CGColorSpace(name: CGColorSpace.displayP3)!
    private static let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])

    private static func cgImage(_ texture: MTLTexture) -> CGImage? {
        guard let ci = CIImage(mtlTexture: texture, options: [.colorSpace: displayP3]) else { return nil }
        let upright = ci.oriented(.downMirrored)    // texture rows run top first, Core Image's run bottom first
        return context.createCGImage(upright, from: upright.extent, format: .RGBA8, colorSpace: displayP3)
    }

    // MARK: Worked out from the picture

    /// The temperature and tint that turn the colour at `p` (normalised to the upright source) grey; nil for black, or before the negative is open.
    func white(at p: SIMD2<Double>) async -> (kelvin: Double, tint: Double)? {
        guard let negative, let rgb = await colour(at: p) else { return nil }
        let shot = negative.asShot
        return await Task.detached { PictureHelp.white(rgb, asShot: shot) }.value
    }

    /// The hue at `p` in OKLCH degrees, with `recipe`'s white balance; nil where the picture is near grey.
    func hue(at p: SIMD2<Double>, _ recipe: Recipe) async -> Double? {
        guard let negative, let rgb = await colour(at: p) else { return nil }
        let c = OKLab.lch(WhiteBalance.matrix(asShot: negative.asShot, temperature: recipe.temperature, tint: recipe.tint) * SIMD3<Float>(rgb))
        return c.y.isFinite && c.y > 0.03 * max(c.x, 0.05) ? Double(c.z) : nil
    }

    private func colour(at p: SIMD2<Double>) async -> SIMD3<Double>? {
        guard let negative else { return nil }
        let gpu = gpu
        return await Task.detached(priority: .userInitiated) { try? negative.colour(at: p, gpu: gpu) }.value
    }

    /// The depth at `p`, 0 the farthest and 1 the nearest; nil for a photo without depth.
    func depth(at p: SIMD2<Double>) -> Double? {
        guard let t = mattes.depth, t.pixelFormat == .r16Float, (0...1).contains(p.x), (0...1).contains(p.y) else { return nil }
        var v: Float16 = 0
        t.getBytes(&v, bytesPerRow: 2, from: MTLRegionMake2D(min(t.width - 1, Int(p.x * Double(t.width))), min(t.height - 1, Int(p.y * Double(t.height))), 1, 1), mipmapLevel: 0)
        return Double(v)
    }

    /// The straighten that levels `recipe`'s picture, in degrees; nil when no horizon is seen.
    func level(_ recipe: Recipe) async -> Double? {
        var r = recipe; r.crop.straighten = 0; r.masks = []; r.film.grain = 0
        guard let image = await thumbnails([r], longEdge: 1024).first ?? nil else { return nil }
        return await Task.detached(priority: .userInitiated) { Self.level(image) }.value
    }

    nonisolated static func level(_ image: CGImage) -> Double? {
        let ask = VNDetectHorizonRequest()
        try? VNImageRequestHandler(cgImage: image).perform([ask])
        guard let a = ask.results?.first?.angle else { return nil }
        let d = -Double(a) * 180 / .pi          // Vision's angle is the horizon's own tilt; the crop turns it back
        return abs(d) <= 45 ? (d * 10).rounded() / 10 : nil
    }

    // MARK: The film's wash

    /// The layer over the canvas that holds the last picture while the new one spreads under it.
    @ObservationIgnored weak var washLayer: CAMetalLayer?

    /// Draws `recipe` once into the wash layer; false when it could not, and the change is then made at once.
    func hold(_ recipe: Recipe) async -> Bool {
        guard let negative, let layer = washLayer, layer.drawableSize.width > 0, let drawable = layer.nextDrawable(),
              let cb = gpu.developQueue.makeCommandBuffer(),
              (try? developer.encode(negative, recipe: recipe, into: drawable.texture, on: cb, crop: false, mattes: mattes, display: hdr ? .screen : .sdr)) != nil else { return false }
        cb.present(drawable)
        return await withCheckedContinuation { c in
            cb.addCompletedHandler { @Sendable cb in c.resume(returning: cb.status == .completed) }
            cb.commit()
        }
    }

    /// Returns once no render is on the GPU and none can start now.
    func idle() async {
        guard inFlight || retryPending else { return }
        await withCheckedContinuation { idlers.append($0) }
    }

    /// The canvas's shape in pixels, `longEdge` on its long side: the whole transformed box, so an odd turn is not stretched.
    static func canvasSize(_ crop: Crop, fullSize: CGSize, longEdge: Int) -> (width: Int, height: Int) {
        let s = CropGeometry(crop: crop, fullSize: fullSize).uncropped().outputSize, k = Double(longEdge) / Double(max(s.width, s.height))
        return (max(1, Int((Double(s.width) * k).rounded())), max(1, Int((Double(s.height) * k).rounded())))
    }

    private func drawNext() {
        guard !inFlight, !retryPending else { return }
        guard let negative, let shown = waiting else { return settle() }
        guard let target = nextTarget(for: negative, recipe: shown.recipe) else { return retryLater() }
        guard let cb = gpu.developQueue.makeCommandBuffer() else { return settle() }
        do {
            try developer.encode(negative, recipe: shown.recipe, into: target.texture, on: cb, crop: false, showMask: shown.mask, mattes: mattes,
                                 display: hdr ? .screen : .sdr)
        } catch {
            log.error("editor could not draw: \(error, privacy: .public)")
            waiting = nil
            return settle()
        }
        if let drawable = target.drawable { cb.present(drawable) }
        waiting = nil
        inFlight = true
        renders += 1
        let mine = generation
        let spots = shown.recipe.spots.count, timed = spots >= 40 && !loggedSpotTime
        let began = ContinuousClock.now
        cb.addCompletedHandler { @Sendable [weak self] cb in
            let ok = cb.status == .completed
            let took = began.duration(to: .now)
            Task { @MainActor in
                if timed, ok, self?.loggedSpotTime == false { self?.loggedSpotTime = true; self?.log.info("editor drew \(spots, privacy: .public) spots in \(took.formatted(.units(allowed: [.milliseconds], fractionalPart: .show(length: 1))), privacy: .public)") }
                self?.finished(shown, ok: ok, generation: mine)
            }
        }
        cb.commit()
    }

    private func finished(_ shown: Shown, ok: Bool, generation: Int) {
        inFlight = false
        if ok {
            retries = 0
            if generation == self.generation { lastDrawn = shown.recipe }
        } else {
            log.error("editor GPU work failed")
            // Try again, unless something newer waits or the failures go on.
            if generation == self.generation, waiting == nil, retries < Self.retryLimit { retries += 1; waiting = shown }
        }
        drawNext()
    }

    /// No drawable now (zero size, or none free): try again on a later main-actor turn, a bounded number of times.
    private func retryLater() {
        guard layer != nil, retries < Self.retryLimit else { return settle() }
        retries += 1
        retryPending = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(16))
            self?.retryPending = false
            self?.drawNext()
        }
    }

    /// The layer's next drawable, or the offscreen texture with no layer. Nil for a zero-size layer: draw nothing and wait.
    private func nextTarget(for negative: OpenNegative, recipe: Recipe) -> (texture: MTLTexture, drawable: CAMetalDrawable?)? {
        if let layer {
            guard layer.drawableSize.width > 0, layer.drawableSize.height > 0, let drawable = layer.nextDrawable() else { return nil }
            return (drawable.texture, drawable)
        }
        let size = Self.canvasSize(recipe.crop, fullSize: negative.image.fullSize, longEdge: max(negative.image.width, negative.image.height))
        if offscreen?.width != size.width || offscreen?.height != size.height { offscreen = try? gpu.texture(width: size.width, height: size.height) }
        return offscreen.map { ($0, nil) }
    }

    private func settle() {
        let waking = idlers
        idlers = []
        waking.forEach { $0.resume() }
    }
}
