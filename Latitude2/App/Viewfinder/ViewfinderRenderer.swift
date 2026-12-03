import CoreVideo
import QuartzCore
import Foundation
import LatitudeKit
import Metal
import os
import Synchronization

/// Turns frames into pictures. Owns the lineariser, the render graph and the meter. Not tied to a view, so it can be tested.
/// Each frame also copies its centre seventh into a small texture the loupe develops later, so the loupe never races the next frame.
// @unchecked: the texture cache is thread-safe; `linear` is touched only while holding `busy`; `centre` only by a frame that claimed
// it (holding `busy` while `loupeBusy` is clear) or by the loupe (holding `loupeBusy` while `busy` is clear); the rest is in `state`.
final class ViewfinderRenderer: @unchecked Sendable {
    private struct State {
        var recipe = Recipe.neutral
        var busy = false
        var loupeBusy = false
        var centre: (fullSize: CGSize, crop: CGRect)?   // where the last finished frame's centre copy sits in it; nil before one
        var drawn = 0, dropped = 0
        var milliseconds = 0.0
        var wallTime = false             // the last time was measured on the CPU, because the GPU reported none
        var reading = MeterReading.empty
        var lastStats = 0.0, lastError = 0.0, lastAspect = 0.0   // when each kind of log line was last written
    }

    private enum DrawError: Error { case textureCache(CVReturn), noCommandBuffer }

    private let gpu: GPU
    private let lineariser: FrameLineariser
    private let graph: RenderGraph
    private let meter: Meter
    private let cache: CVMetalTextureCache
    private let state = Mutex(State())
    private var linear: MTLTexture?        // the frame's size, reused until the size changes; owned by whoever set `busy`
    private var centre: MTLTexture?        // the last frame's centre, a seventh of its width and height, for the loupe
    private let meterQueue = DispatchQueue(label: "Latitude2.viewfinder.meter", qos: .userInitiated)
    private let log = Logger(subsystem: "com.latitude.cam.two", category: "viewfinder")

    init(gpu: GPU) throws {
        var cache: CVMetalTextureCache?
        guard CVMetalTextureCacheCreate(nil, nil, gpu.device, nil, &cache) == kCVReturnSuccess, let cache else { throw RenderGraphError.couldNotStart }
        self.gpu = gpu
        self.cache = cache
        lineariser = try FrameLineariser(gpu: gpu)
        graph = try RenderGraph(gpu: gpu)
        meter = Meter(gpu: gpu)
    }

    /// The look applied live; Recipe.neutral to start.
    var recipe: Recipe {
        get { state.withLock { $0.recipe } }
        set { state.withLock { $0.recipe = newValue } }
    }

    /// The newest finished meter reading. Updated every fourth frame drawn, shortly after that frame presents. Never waits.
    var reading: MeterReading { state.withLock { $0.reading } }

    /// True while a frame is being drawn or metered; a caller may skip work for a frame that would be dropped.
    var isBusy: Bool { state.withLock { $0.busy } }

    var framesDrawn: Int { state.withLock { $0.drawn } }
    var framesDropped: Int { state.withLock { $0.dropped } }
    /// Counts a frame the caller skipped without calling `draw` because the renderer was busy.
    func noteDropped() { state.withLock { $0.dropped += 1 } }
    /// GPU time of the last finished frame (wall time from commit if the GPU reports none, as the simulator may).
    var lastFrameMilliseconds: Double { state.withLock { $0.milliseconds } }

    /// Draws `frame` into `target` (the drawable's texture, or any texture in a test) and calls `present` once the GPU has
    /// finished successfully; if the GPU work fails, `present` is not called and the error is logged.
    /// Returns false, having done nothing, if the last frame is still being drawn (or the work could not be set up).
    /// `target` must have the frame's aspect ratio: the render graph stretches to fill it. A frame turned the other way from
    /// the target (as during a rotation) is dropped instead, so the last good picture stays up.
    @discardableResult func draw(_ frame: CameraFrame, into target: MTLTexture, present: @escaping @Sendable () -> Void) -> Bool {
        let width = CVPixelBufferGetWidth(frame.buffer), height = CVPixelBufferGetHeight(frame.buffer)
        guard (width > height) == (target.width > target.height) else {
            state.withLock { $0.dropped += 1 }
            logError("viewfinder dropped a frame of the wrong shape: \(width)x\(height) into \(target.width)x\(target.height)")
            return false
        }
        // Claim the renderer, and the linear intermediate with it, or drop the frame.
        let claim: (recipe: Recipe, metered: Bool, copiesCentre: Bool)? = state.withLock { s in
            guard !s.busy else { s.dropped += 1; return nil }
            s.busy = true
            s.drawn += 1
            // While the loupe reads the centre copy this frame leaves it alone; the loupe shows the frame before.
            if !s.loupeBusy { s.centre = nil }
            return (s.recipe, s.drawn % 4 == 0, !s.loupeBusy)
        }
        guard let claim else { return false }

        #if DEBUG
        let frameAspect = Double(width) / Double(height), targetAspect = Double(target.width) / Double(target.height)
        if abs(targetAspect / frameAspect - 1) > 0.01, due(\.lastAspect) {
            log.fault("viewfinder stretched: frame \(width, privacy: .public)x\(height, privacy: .public) into \(target.width, privacy: .public)x\(target.height, privacy: .public)")
        }
        #endif

        let commandBuffer: MTLCommandBuffer, held: (CVMetalTexture, MTLTexture)
        do {
            if let l = linear, l.width != width || l.height != height { linear = nil }
            let linear = try linear ?? gpu.texture(width: width, height: height)
            self.linear = linear
            var cvTexture: CVMetalTexture?
            let made = CVMetalTextureCacheCreateTextureFromImage(nil, cache, frame.buffer, nil, .bgra8Unorm, width, height, 0, &cvTexture)
            guard made == kCVReturnSuccess, let cvTexture, let source = CVMetalTextureGetTexture(cvTexture) else { throw DrawError.textureCache(made) }
            guard let cb = gpu.queue.makeCommandBuffer() else { throw DrawError.noCommandBuffer }
            try lineariser.encode(source, colour: frame.colour, into: linear, on: cb)
            try graph.encode(linear, fullSize: frame.size, recipe: claim.recipe, into: target, on: cb)
            if claim.copiesCentre { try copyCentre(of: linear, on: cb) }
            commandBuffer = cb
            held = (cvTexture, linear)
        } catch {
            state.withLock { $0.busy = false; $0.drawn -= 1; $0.dropped += 1 }   // could not draw: count it as dropped
            logError("viewfinder could not draw a frame: \(error)")
            return false
        }

        let committed = CACurrentMediaTime()
        let cw = max(1, width / 7), ch = max(1, height / 7), scale = CGSize(width: frame.size.width / CGFloat(width), height: frame.size.height / CGFloat(height))
        let centreFrame = CGRect(x: CGFloat((width - cw) / 2) * scale.width, y: CGFloat((height - ch) / 2) * scale.height,
                                 width: CGFloat(cw) * scale.width, height: CGFloat(ch) * scale.height)
        // The handler holds the frame (its pool buffer) and the cache's texture until the GPU is done; both go when it returns.
        nonisolated(unsafe) let inFlight = (frame, held)   // not Sendable; used only by the one handler below
        commandBuffer.addCompletedHandler { [self] cb in
            withExtendedLifetime(inFlight) {}
            CVMetalTextureCacheFlush(cache, 0)
            guard cb.status == .completed else {
                state.withLock { $0.busy = false }
                logError("viewfinder GPU work failed: \(cb.error.map { "\($0)" } ?? "status \(cb.status.rawValue)")")
                return
            }
            let gpuTime = cb.gpuEndTime - cb.gpuStartTime
            state.withLock {
                $0.wallTime = gpuTime <= 0
                $0.milliseconds = (gpuTime > 0 ? gpuTime : CACurrentMediaTime() - committed) * 1000
                if claim.copiesCentre { $0.centre = (frame.size, centreFrame) }
            }
            // Free before presenting, so a frame drawn as soon as this one shows is not dropped; a metered frame stays busy for the read.
            if !claim.metered { state.withLock { $0.busy = false } }
            present()
            logStats(inFlight.0)
            guard claim.metered else { return }
            nonisolated(unsafe) let linear = inFlight.1.1   // `busy` stays set, so the next frame cannot write it before the read
            meterQueue.async { [self] in
                let reading = meter.read(linear, limit: LiveMeter.limit)
                state.withLock { $0.reading = reading; $0.busy = false }
            }
        }
        commandBuffer.commit()
        return true
    }

    /// Copies the middle seventh of `linear` (in each direction) into `centre`, made or remade to fit. Only by a frame that claimed it.
    private func copyCentre(of linear: MTLTexture, on cb: MTLCommandBuffer) throws {
        let cw = max(1, linear.width / 7), ch = max(1, linear.height / 7)
        if let c = centre, c.width != cw || c.height != ch { centre = nil }
        let centre = try centre ?? gpu.texture(width: cw, height: ch)
        self.centre = centre
        guard let blit = cb.makeBlitCommandEncoder() else { throw DrawError.noCommandBuffer }
        blit.copy(from: linear, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: (linear.width - cw) / 2, y: (linear.height - ch) / 2, z: 0),
                  sourceSize: MTLSize(width: cw, height: ch, depth: 1), to: centre, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin())
        blit.endEncoding()
    }

    /// Develops the centre of the last finished frame, a seventh of its width and height, into `target` (the loupe's drawable) through
    /// the same render graph and calls `present` once the GPU has finished. Returns false, doing nothing, before any frame has finished,
    /// while the main picture is being drawn or metered, or while the last loupe is still drawing: a loupe frame is skipped, never waited for.
    @discardableResult func drawLoupe(into target: MTLTexture, present: @escaping @Sendable () -> Void) -> Bool {
        let claim: (recipe: Recipe, fullSize: CGSize, crop: CGRect)? = state.withLock { s in
            guard !s.busy, !s.loupeBusy, let c = s.centre else { return nil }
            s.loupeBusy = true
            return (s.recipe, c.fullSize, c.crop)
        }
        guard let claim else { return false }
        let commandBuffer: MTLCommandBuffer, source: MTLTexture
        do {
            guard let centre, let cb = gpu.queue.makeCommandBuffer() else { throw DrawError.noCommandBuffer }
            try graph.encode(centre, fullSize: claim.fullSize, recipe: claim.recipe, into: target, on: cb, frame: claim.crop)
            commandBuffer = cb
            source = centre
        } catch {
            state.withLock { $0.loupeBusy = false }
            logError("viewfinder could not draw the loupe: \(error)")
            return false
        }
        nonisolated(unsafe) let held = source   // not Sendable; kept until the GPU is done with it
        commandBuffer.addCompletedHandler { [self] cb in
            withExtendedLifetime(held) {}
            state.withLock { $0.loupeBusy = false }
            guard cb.status == .completed else {
                return logError("viewfinder loupe GPU work failed: \(cb.error.map { "\($0)" } ?? "status \(cb.status.rawValue)")")
            }
            present()
        }
        commandBuffer.commit()
        return true
    }

    /// True at most once a second for each kind of line.
    private func due(_ last: WritableKeyPath<State, Double>) -> Bool {
        let now = CACurrentMediaTime()
        return state.withLock { s in
            guard now - s[keyPath: last] >= 1 else { return false }
            s[keyPath: last] = now
            return true
        }
    }

    private func logError(_ message: String) {
        if due(\.lastError) { log.error("\(message, privacy: .public)") }
    }

    private func logStats(_ frame: CameraFrame) {
        #if DEBUG
        guard due(\.lastStats) else { return }
        let (drawn, dropped, ms, wall) = state.withLock { ($0.drawn, $0.dropped, $0.milliseconds, $0.wallTime) }
        let picture = "frame \(Int(frame.size.width))x\(Int(frame.size.height)) angle \(frame.rotation.map { "\(Int($0))" } ?? "none")"
        log.notice("viewfinder drawn \(drawn, privacy: .public) dropped \(dropped, privacy: .public) \(wall ? "wall" : "gpu", privacy: .public) \(ms, format: .fixed(precision: 2), privacy: .public) ms \(picture, privacy: .public)")
        // Also to stdout: `devicectl ... launch --console` shows stdout, not the unified log.
        print("viewfinder drawn \(drawn) dropped \(dropped) \(wall ? "wall" : "gpu") \(String(format: "%.2f", ms)) ms \(picture)")
        #endif
    }
}
