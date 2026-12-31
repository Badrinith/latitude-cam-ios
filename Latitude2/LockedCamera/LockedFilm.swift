@preconcurrency import AVFoundation
import LatitudeKit
import Metal
import os
import QuartzCore
import Synchronization

/// The loaded film over the locked phone's live picture, developed as the app's own viewfinder is. Nothing shows until the first frame is
/// drawn: the plain picture stays up beneath, and stays if this phone cannot draw the film.
/// @unchecked: everything mutable is used on `queue` only, but for `busy` and the layer, whose nextDrawable() may be called off the main thread.
final class LockedFilm: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let layer = CAMetalLayer(), output = AVCaptureVideoDataOutput()
    private var recipe: Recipe
    private let onShape: @MainActor @Sendable (CGSize) -> Void
    private let queue = DispatchQueue(label: "com.latitude.cam.two.locked.film", qos: .userInteractive)
    private let busy = Mutex(false)
    private var tools: (gpu: GPU, lineariser: FrameLineariser, graph: RenderGraph, cache: CVMetalTextureCache)?
    private var linear: MTLTexture?, shape = CGSize.zero, failed = false
    private static let log = Logger(subsystem: "com.latitude.cam.two", category: "locked")

    /// `onShape` hears the frames' size, so the layer can be given their shape.
    @MainActor init(_ stock: FilmStock, onShape: @escaping @MainActor @Sendable (CGSize) -> Void) {
        recipe = Self.recipe(stock); self.onShape = onShape
        super.init()
        layer.pixelFormat = .bgra8Unorm; layer.colorspace = CGColorSpace(name: CGColorSpace.displayP3)
        layer.framebufferOnly = false; layer.isOpaque = true; layer.isHidden = true      // a compute kernel writes the drawable
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.setSampleBufferDelegate(self, queue: queue)
    }

    /// Another film, from the next frame on.
    func load(_ stock: FilmStock) { queue.async { [self] in recipe = Self.recipe(stock) } }
    private static func recipe(_ stock: FilmStock) -> Recipe {
        var r = Recipe.neutral
        r.film = .picking(stock); r.film.grain = 0       // as the viewfinder's (CaptureModel.liveRecipe)
        return r
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        if let buffer = CMSampleBufferGetImageBuffer(sample) { show(buffer) }
    }
    func show(_ buffer: CVPixelBuffer) {
        guard !failed else { return }
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer), size = CGSize(width: w, height: h)
        if size != shape { shape = size; linear = nil; Task { @MainActor [onShape] in onShape(size) }; return }
        // A frame turned the other way from the layer, as while the phone turns, is left out; so is one that comes while the last is drawn.
        guard layer.drawableSize.width > 1, (layer.drawableSize.width > layer.drawableSize.height) == (w > h),
              busy.withLock({ was in defer { was = true }; return !was }) else { return }
        do { try draw(buffer, size, p3: CMGetAttachment(buffer, key: kCVImageBufferColorPrimariesKey, attachmentModeOut: nil) as? String == kCVImageBufferColorPrimaries_P3_D65 as String) } catch {
            busy.withLock { $0 = false }
            failed = true
            Self.log.error("the film cannot be drawn on the locked phone: \(error, privacy: .public)")
            Task { @MainActor [layer] in layer.isHidden = true }
        }
    }

    private func draw(_ buffer: CVPixelBuffer, _ size: CGSize, p3: Bool) throws {
        let t = try tools ?? make()
        tools = t
        let linear = try linear ?? t.gpu.texture(width: Int(size.width), height: Int(size.height))
        self.linear = linear
        var held: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, t.cache, buffer, nil, .bgra8Unorm, Int(size.width), Int(size.height), 0, &held)
        guard let held, let source = CVMetalTextureGetTexture(held), let commands = t.gpu.queue.makeCommandBuffer() else { throw RenderGraphError.couldNotStart }
        guard let drawable = layer.nextDrawable() else { busy.withLock { $0 = false }; return }      // off screen: the next frame may show
        try t.lineariser.encode(source, colour: p3 ? .displayP3 : .sRGB, into: linear, on: commands)
        try t.graph.encode(linear, fullSize: size, recipe: recipe, into: drawable.texture, on: commands, spatial: false)
        nonisolated(unsafe) let using = (buffer, held, t.cache, drawable)      // held until the GPU is done with them; used by the one handler
        commands.addCompletedHandler { [self] done in
            CVMetalTextureCacheFlush(using.2, 0)
            busy.withLock { $0 = false }
            guard done.status == .completed else { return }
            using.3.present()
            Task { @MainActor [layer] in if layer.isHidden { layer.isHidden = false } }
        }
        commands.commit()
    }

    private func make() throws -> (gpu: GPU, lineariser: FrameLineariser, graph: RenderGraph, cache: CVMetalTextureCache) {
        let gpu = try GPU.shared()
        var cache: CVMetalTextureCache?
        guard CVMetalTextureCacheCreate(nil, nil, gpu.device, nil, &cache) == kCVReturnSuccess, let cache else { throw RenderGraphError.couldNotStart }
        layer.device = gpu.device
        return (gpu, try FrameLineariser(gpu: gpu), try RenderGraph(gpu: gpu), cache)
    }
}
