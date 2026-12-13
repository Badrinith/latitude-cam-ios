import CoreVideo
import QuartzCore
import Foundation
import LatitudeKit
import Metal
import os
import Synchronization

/// Turns frames into pictures. Owns the lineariser, the render graph and the meter. Not tied to a view, so it can be tested.
/// Each frame also copies its centre (`loupeShare` of each side) into a small texture the loupe develops later, so the loupe never
/// races the next frame.
// @unchecked: the texture cache is thread-safe; `linear` is touched only while holding `busy`; `centre` only by a frame that claimed
// it (holding `busy` while `loupeBusy` is clear) or by the loupe (holding `loupeBusy` while `busy` is clear); the rest is in `state`.
final class ViewfinderRenderer: @unchecked Sendable {
    private struct State {
        var recipe = Recipe.neutral
        var zebra = false                // mark the sensor's and the film's limits on screen
        var hdr = false                  // draw for an HDR layer (Display.screen)
        var busy = false
        var loupeBusy = false
        var centre: (fullSize: CGSize, crop: CGRect)?   // where the last finished frame's centre copy sits in it; nil before one
        var centreShown = false          // the loupe has already drawn this centre
        var loupeShare = 1.0 / 25        // the share of each side of the frame the loupe shows
        var drawn = 0, dropped = 0
        var milliseconds = 0.0
        var wallTime = false             // the last time was measured on the CPU, because the GPU reported none
        var reading = MeterReading.empty
        var readingAt = 0.0              // when the frame `reading` was taken from was committed (CACurrentMediaTime); 0 before one
        var lastDrawAt = 0.0             // when the last frame was claimed, to tell a slow frame rate
        var heldMs = 0.0, meterMs = 0.0  // the last frame's claim to release, and the last meter read; for the stats line
        var wanted: [SnapshotRequest] = []   // snapshots the next frame drawn is to make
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
    private var developed: MTLTexture?     // the screen's size, for the zebra to read; owned like `linear`
    private let zebraPass: ZebraPass?      // nil if it could not compile: the picture then shows without stripes
    private var centre: MTLTexture?        // the last frame's centre, `loupeShare` of its width and height, for the loupe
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
        zebraPass = try? ZebraPass(gpu: gpu)
    }

    /// The look applied live; Recipe.neutral to start.
    var recipe: Recipe {
        get { state.withLock { $0.recipe } }
        set { state.withLock { $0.recipe = newValue } }
    }

    /// Red stripes over the clipped highlights, from the next frame on (the spec's Clipping state). Off to start.
    var zebra: Bool {
        get { state.withLock { $0.zebra } }
        set { state.withLock { $0.zebra = newValue } }
    }

    /// Draws for an HDR layer (Display.screen) from the next frame claimed on; off to start. Snapshots and the loupe stay SDR.
    func setHDR(_ on: Bool) { state.withLock { $0.hdr = on } }

    /// The newest finished meter reading. Updated every fourth frame drawn (every frame when frames are slower than ten a second), shortly after that frame presents. Never waits.
    var reading: MeterReading { state.withLock { $0.reading } }

    /// The newest finished reading's centre, with when its frame was committed (CACurrentMediaTime): a caller that needs the picture as it
    /// is now can tell a reading from before. nil before any reading found a centre. Never waits.
    var centreSample: (centre: SIMD3<Double>, at: Double)? {
        state.withLock { s in s.reading.centre.map { ($0, s.readingAt) } }
    }

    /// How long a snapshot waits for a frame: at least half a second, and long enough for the next frame at a slow shutter, where the
    /// camera's frame duration equals the shutter (so 1" draws once a second).
    static func snapshotTimeout(shutter: Double) -> Double { max(0.5, shutter.isFinite ? shutter * 1.5 + 0.1 : 0) }

    /// True while a frame is being drawn or metered; a caller may skip work for a frame that would be dropped.
    var isBusy: Bool { state.withLock { $0.busy } }
    /// True when the loupe could draw now: a finished frame's centre it has not shown, and nothing drawing. Checked before the loupe
    /// takes a drawable, so it never takes one only to give it back; `drawLoupe` checks again under the lock.
    var hasNewCentre: Bool { state.withLock { !$0.busy && !$0.loupeBusy && !$0.centreShown && $0.centre != nil } }

    /// The share of each side of the frame the loupe shows, from the next frame on: the loupe's diameter over 4 × the picture's
    /// shorter side on screen gives 4× magnification. The crop is held to at least 8 pixels and at most the frame.
    var loupeShare: Double {
        get { state.withLock { $0.loupeShare } }
        set { state.withLock { $0.loupeShare = newValue.isFinite ? newValue : 1.0 / 25 } }
    }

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
        let claim: (recipe: Recipe, metered: Bool, copiesCentre: Bool, share: Double, wanted: [SnapshotRequest], zebra: Bool, hdr: Bool)? = state.withLock { s in
            guard !s.busy else { s.dropped += 1; return nil }
            s.busy = true
            s.drawn += 1
            // While the loupe reads the centre copy this frame leaves it alone; the loupe shows the frame before.
            if !s.loupeBusy { s.centre = nil }
            defer { s.wanted = [] }
            // Every fourth frame is metered; when frames come slower than ten a second, every one is, or the reading would be seconds old.
            let now = CACurrentMediaTime(), slow = s.lastDrawAt > 0 && now - s.lastDrawAt > 0.1
            s.lastDrawAt = now
            return (s.recipe, s.drawn % 4 == 0 || slow, !s.loupeBusy, s.loupeShare, s.wanted, s.zebra, s.hdr)
        }
        guard let claim else { return false }

        #if DEBUG
        let frameAspect = Double(width) / Double(height), targetAspect = Double(target.width) / Double(target.height)
        if abs(targetAspect / frameAspect - 1) > 0.01, due(\.lastAspect) {
            log.fault("viewfinder stretched: frame \(width, privacy: .public)x\(height, privacy: .public) into \(target.width, privacy: .public)x\(target.height, privacy: .public)")
        }
        #endif

        // The loupe's crop, in pixels and in the frame's own units: worked out once, for the copy and for the grain.
        let cw = min(width, max(8, Int((Double(width) * claim.share).rounded()))), ch = min(height, max(8, Int((Double(height) * claim.share).rounded())))
        let crop = MTLOrigin(x: (width - cw) / 2, y: (height - ch) / 2, z: 0), cropSize = MTLSize(width: cw, height: ch, depth: 1)
        let sx = frame.size.width / CGFloat(width), sy = frame.size.height / CGFloat(height)
        let centreFrame = CGRect(x: CGFloat(crop.x) * sx, y: CGFloat(crop.y) * sy, width: CGFloat(cw) * sx, height: CGFloat(ch) * sy)

        let commandBuffer: MTLCommandBuffer, held: (CVMetalTexture, MTLTexture)
        var small: [Int: MTLTexture] = [:]
        var own: [ObjectIdentifier: MTLTexture] = [:]     // a snapshot asked for in a recipe of its own
        do {
            if let l = linear, l.width != width || l.height != height { linear = nil }
            let linear = try linear ?? gpu.texture(width: width, height: height)
            self.linear = linear
            var cvTexture: CVMetalTexture?
            let made = CVMetalTextureCacheCreateTextureFromImage(nil, cache, frame.buffer, nil, .bgra8Unorm, width, height, 0, &cvTexture)
            guard made == kCVReturnSuccess, let cvTexture, let source = CVMetalTextureGetTexture(cvTexture) else { throw DrawError.textureCache(made) }
            guard let cb = gpu.queue.makeCommandBuffer() else { throw DrawError.noCommandBuffer }
            try lineariser.encode(source, colour: frame.colour, into: linear, on: cb)
            if claim.zebra, let zebraPass {
                if let d = developed, d.width != target.width || d.height != target.height { developed = nil }
                let developed = try developed ?? gpu.texture(width: target.width, height: target.height)
                self.developed = developed
                try graph.encode(linear, fullSize: frame.size, recipe: claim.recipe, into: developed, on: cb, spatial: false)
                try zebraPass.encode(developed, linear: linear, band: claim.recipe.latitude, sensor: LiveMeter.limit, into: target,
                                     linearLight: claim.hdr, on: cb)
            } else {
                try graph.encode(linear, fullSize: frame.size, recipe: claim.recipe, display: claim.hdr ? .screen : .sdr, into: target, on: cb, spatial: false)
            }
            if claim.copiesCentre { try copyCentre(of: linear, at: crop, size: cropSize, on: cb) }
            // One small render per distinct size asked for this frame in the live recipe, and one for each ask with a recipe of its own.
            for edge in Set(claim.wanted.filter { $0.recipe == nil }.map(\.longEdge)) {
                guard let t = snapshotTarget(for: frame.size, longEdge: edge) else { continue }
                try graph.encode(linear, fullSize: frame.size, recipe: claim.recipe, into: t, on: cb, grain: false, spatial: false)
                small[edge] = t
            }
            for request in claim.wanted {
                guard let recipe = request.recipe, let t = snapshotTarget(for: frame.size, longEdge: request.longEdge) else { continue }
                try graph.encode(linear, fullSize: frame.size, recipe: recipe, into: t, on: cb, grain: false, spatial: false)
                own[ObjectIdentifier(request)] = t
            }
            commandBuffer = cb
            held = (cvTexture, linear)
        } catch {
            claim.wanted.forEach { $0.fulfil(nil) }
            state.withLock { $0.busy = false; $0.drawn -= 1; $0.dropped += 1 }   // could not draw: count it as dropped
            logError("viewfinder could not draw a frame: \(error)")
            return false
        }

        let committed = CACurrentMediaTime()
        // The handler holds the frame (its pool buffer) and the cache's texture until the GPU is done; both go when it returns.
        nonisolated(unsafe) let inFlight = (frame, held)   // not Sendable; used only by the one handler below
        nonisolated(unsafe) let smallTextures = small
        nonisolated(unsafe) let ownTextures = own
        commandBuffer.addCompletedHandler { [self] cb in
            withExtendedLifetime(inFlight) {}
            CVMetalTextureCacheFlush(cache, 0)
            for request in claim.wanted {
                let texture = request.recipe == nil ? smallTextures[request.longEdge] : ownTextures[ObjectIdentifier(request)]
                request.fulfil(cb.status == .completed ? texture.flatMap(Self.picture) : nil)
            }
            guard cb.status == .completed else {
                state.withLock { $0.busy = false }
                logError("viewfinder GPU work failed: \(cb.error.map { "\($0)" } ?? "status \(cb.status.rawValue)")")
                return
            }
            let gpuTime = cb.gpuEndTime - cb.gpuStartTime
            state.withLock {
                $0.wallTime = gpuTime <= 0
                $0.milliseconds = (gpuTime > 0 ? gpuTime : CACurrentMediaTime() - committed) * 1000
                if claim.copiesCentre { $0.centre = (frame.size, centreFrame); $0.centreShown = false }
            }
            // Free before presenting, so a frame drawn as soon as this one shows is not dropped; a metered frame stays busy for the read.
            if !claim.metered { state.withLock { $0.busy = false; $0.heldMs = (CACurrentMediaTime() - committed) * 1000 } }
            present()
            logStats(inFlight.0)
            guard claim.metered else { return }
            nonisolated(unsafe) let linear = inFlight.1.1   // `busy` stays set, so the next frame cannot write it before the read
            meterQueue.async { [self] in
                let start = CACurrentMediaTime()
                let reading = meter.read(linear, limit: LiveMeter.limit)
                let end = CACurrentMediaTime()
                state.withLock {
                    $0.reading = reading; $0.readingAt = committed; $0.busy = false
                    $0.meterMs = (end - start) * 1000; $0.heldMs = (end - committed) * 1000
                }
            }
        }
        commandBuffer.commit()
        return true
    }

    /// Asks for a picture of the next frame drawn, developed with the live recipe into 32 × 24 (24 × 32 for an upright frame), in Display P3
    /// as the viewfinder shows it. Returns at once: the next `draw` adds the small render to its own command buffer, and the request's
    /// `value()` gives the picture, or nil if no frame arrives within `timeout` seconds.
    /// `longEdge` 0 is the 32 × 24 the match figure uses; the quick preview asks for a larger one (kept small, so it is cheap at fire time).
    /// `recipe` develops it in another recipe than the live one (the film sheet's live swatches).
    func requestSnapshot(timeout: Double = 0.5, longEdge: Int = 0, recipe: Recipe? = nil) -> SnapshotRequest {
        let request = SnapshotRequest(longEdge: longEdge, recipe: recipe)
        state.withLock { $0.wanted.append(request) }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { request.fulfil(nil) }
        return request
    }

    private func snapshotTarget(for frame: CGSize, longEdge: Int) -> MTLTexture? {
        let wide = frame.width > frame.height
        let long = longEdge > 0 ? min(longEdge, 512) : 32, short = long * 3 / 4
        let w = wide ? long : short, h = wide ? short : long
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.shaderWrite, .shaderRead]; d.storageMode = .shared
        return gpu.device.makeTexture(descriptor: d)
    }

    /// The bytes of a finished snapshot texture as a picture. The Develop kernel writes Display P3 primaries with the sRGB curve.
    private static func picture(_ t: MTLTexture) -> CGImage? {
        let w = t.width, h = t.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        t.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        guard let space = CGColorSpace(name: CGColorSpace.displayP3), let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// Copies the crop of `linear` into `centre`, made or remade to fit. Only by a frame that claimed it.
    private func copyCentre(of linear: MTLTexture, at origin: MTLOrigin, size: MTLSize, on cb: MTLCommandBuffer) throws {
        if let c = centre, c.width != size.width || c.height != size.height { centre = nil }
        let centre = try centre ?? gpu.texture(width: size.width, height: size.height)
        self.centre = centre
        guard let blit = cb.makeBlitCommandEncoder() else { throw DrawError.noCommandBuffer }
        blit.copy(from: linear, sourceSlice: 0, sourceLevel: 0, sourceOrigin: origin, sourceSize: size, to: centre, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin())
        blit.endEncoding()
    }

    /// Develops the centre of the last finished frame into `target` (the loupe's drawable) through the same render graph and calls
    /// `present` once the GPU has finished. Returns false, doing nothing, before any frame has finished, when no new frame has finished
    /// since the last loupe, while the main picture is being drawn or metered, or while the last loupe is still drawing: a loupe frame
    /// is skipped, never waited for.
    @discardableResult func drawLoupe(into target: MTLTexture, present: @escaping @Sendable () -> Void) -> Bool {
        let claim: (recipe: Recipe, fullSize: CGSize, crop: CGRect)? = state.withLock { s in
            guard !s.busy, !s.loupeBusy, !s.centreShown, let c = s.centre else { return nil }
            s.loupeBusy = true
            s.centreShown = true
            return (s.recipe, c.fullSize, c.crop)
        }
        guard let claim else { return false }
        let commandBuffer: MTLCommandBuffer, source: MTLTexture
        do {
            guard let centre, let cb = gpu.queue.makeCommandBuffer() else { throw DrawError.noCommandBuffer }
            try graph.encode(centre, fullSize: claim.fullSize, recipe: claim.recipe, into: target, on: cb, frame: claim.crop, spatial: false)
            commandBuffer = cb
            source = centre
        } catch {
            state.withLock { $0.loupeBusy = false; $0.centreShown = false }
            logError("viewfinder could not draw the loupe: \(error)")
            return false
        }
        nonisolated(unsafe) let held = source   // not Sendable; kept until the GPU is done with it
        commandBuffer.addCompletedHandler { [self] cb in
            withExtendedLifetime(held) {}
            let ok = cb.status == .completed
            state.withLock { $0.loupeBusy = false; if !ok { $0.centreShown = false } }
            guard ok else {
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
        let (drawn, dropped, ms, wall, held, meterMs) = state.withLock { ($0.drawn, $0.dropped, $0.milliseconds, $0.wallTime, $0.heldMs, $0.meterMs) }
        let picture = "frame \(Int(frame.size.width))x\(Int(frame.size.height)) angle \(frame.rotation.map { "\(Int($0))" } ?? "none")"
        log.notice("viewfinder drawn \(drawn, privacy: .public) dropped \(dropped, privacy: .public) \(wall ? "wall" : "gpu", privacy: .public) \(ms, format: .fixed(precision: 2), privacy: .public) ms held \(held, format: .fixed(precision: 1), privacy: .public) ms meter \(meterMs, format: .fixed(precision: 1), privacy: .public) ms \(picture, privacy: .public)")
        // Also to stdout: `devicectl ... launch --console` shows stdout, not the unified log.
        print("viewfinder drawn \(drawn) dropped \(dropped) \(wall ? "wall" : "gpu") \(String(format: "%.2f", ms)) ms held \(String(format: "%.1f", held)) ms meter \(String(format: "%.1f", meterMs)) ms \(picture)")
        #endif
    }
}

/// One ask for a small picture of the viewfinder: fulfilled once, by the frame that makes it or by a timeout (with nil).
final class SnapshotRequest: Sendable {
    let longEdge: Int
    let recipe: Recipe?             // nil: the live recipe
    init(longEdge: Int = 0, recipe: Recipe? = nil) { self.longEdge = longEdge; self.recipe = recipe }
    private struct Box { var done = false; var image: CGImage?; var waiter: CheckedContinuation<CGImage?, Never>? }
    private let box = Mutex(Box())

    func fulfil(_ image: CGImage?) {
        let waiter = box.withLock { b -> CheckedContinuation<CGImage?, Never>? in
            guard !b.done else { return nil }
            b.done = true; b.image = image
            defer { b.waiter = nil }
            return b.waiter
        }
        waiter?.resume(returning: image)
    }

    func value() async -> CGImage? {
        await withCheckedContinuation { (c: CheckedContinuation<CGImage?, Never>) in
            let ready = box.withLock { b -> (done: Bool, image: CGImage?) in
                if b.done { return (true, b.image) }
                b.waiter = c
                return (false, nil)
            }
            if ready.done { c.resume(returning: ready.image) }
        }
    }
}
