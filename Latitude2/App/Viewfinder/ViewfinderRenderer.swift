import CoreVideo
import QuartzCore
import Foundation
import LatitudeKit
import Metal
import os
import Synchronization

/// Turns frames into pictures. Owns the lineariser, the render graph and the meter. Not tied to a view, so it can be tested.
// @unchecked: the texture cache is thread-safe; `linear` and `developed` are touched only while holding `busy`; the rest is in `state`.
final class ViewfinderRenderer: @unchecked Sendable {
    private struct State {
        var recipe = Recipe.neutral
        var marks: ZebraPass.Marks = []  // the sensor's and the film's limits, and sharp edges, marked on screen
        var hdr = false                  // draw for an HDR layer (Display.screen)
        var busy = false
        var drawn = 0, dropped = 0
        var milliseconds = 0.0
        var wallTime = false             // the last time was measured on the CPU, because the GPU reported none
        var reading = MeterReading.empty
        var readingAt = 0.0              // when the frame `reading` was taken from was committed (CACurrentMediaTime); 0 before one
        var lastDrawAt = 0.0             // when the last frame was claimed, to tell a slow frame rate
        var heldMs = 0.0, meterMs = 0.0  // the last frame's claim to release, and the last meter read; for the stats line
        var wanted: [SnapshotRequest] = []   // snapshots the next frame drawn is to make
        var recorder: FilmRecorder?      // the clip being filmed, which gets every frame at its full size
        var films: [FilmStock] = []      // what the glass over the picture shows each frame in
        var glass: GlassFrame?           // the newest frame in them
        var size: CGSize?                // the newest frame's
        var inLog = false                // and whether it is Log
        var lastStats = 0.0, lastError = 0.0, lastAspect = 0.0   // when each kind of log line was last written
    }

    private enum DrawError: Error { case textureCache(CVReturn), noCommandBuffer, wrongShape }

    private let gpu: GPU
    private let lineariser: FrameLineariser
    private let graph: RenderGraph
    private let meter: Meter
    private let cache: CVMetalTextureCache
    private let state = Mutex(State())
    private var linear: MTLTexture?        // the frame's size, reused until the size changes; owned by whoever set `busy`
    private let spare = OSAllocatedUnfairLock<MTLTexture?>(uncheckedState: nil)   // takes `linear`'s place while a metered frame is read, so no frame waits
    private var developed: MTLTexture?     // the screen's size, for the zebra to read; owned like `linear`
    private let zebraPass: ZebraPass?      // nil if it could not compile: the picture then shows without stripes
    private var glass = [[MTLTexture]](repeating: [], count: 3)   // the glass's frames, in turn: one shown, one before it, one drawn; owned like `linear`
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

    /// The clip every frame goes into, from the next one drawn; nil ends it.
    var recorder: FilmRecorder? {
        get { state.withLock { $0.recorder } }
        set { state.withLock { $0.recorder = newValue } }
    }
    /// The films the glass wants each frame in, from the next one on, besides the viewfinder's own: none, one or two.
    var glassFilms: [FilmStock] {
        get { state.withLock { $0.films } }
        set { state.withLock { s in s.films = newValue; if newValue.isEmpty { s.glass = nil } } }
    }
    /// The newest frame drawn for it. Never waits.
    var glassFrame: GlassFrame? { state.withLock { $0.glass } }
    /// The newest frame's size; nil before one.
    var frameSize: CGSize? { state.withLock { $0.size } }
    var isLog: Bool { state.withLock { $0.inLog } }
    /// Waits, on the camera's queue, for the frame before this one: while filming a frame is late rather than lost. Never past `seconds`.
    func waitUntilFree(seconds: Double) {
        let end = CACurrentMediaTime() + seconds
        while isBusy, CACurrentMediaTime() < end { usleep(300) }
    }

    /// Red stripes over the clipped highlights, from the next frame on (the spec's Clipping state). Off to start.
    var zebra: Bool {
        get { state.withLock { $0.marks.contains(.clipping) } }
        set { state.withLock { $0.marks.set(.clipping, newValue) } }
    }

    /// Red along sharp edges, for focusing by hand. Off to start.
    var peaking: Bool {
        get { state.withLock { $0.marks.contains(.edges) } }
        set { state.withLock { $0.marks.set(.edges, newValue) } }
    }

    /// Draws for an HDR layer (Display.screen) from the next frame claimed on; off to start. Snapshots stay SDR.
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
    /// the target (as during a rotation), or of another shape (between photographs and video), is dropped instead, so the last good picture
    /// stays up. While filming, a frame that cannot be shown, or has no target, still goes into the clip.
    @discardableResult func draw(_ frame: CameraFrame, into target: MTLTexture?, present: @escaping @Sendable () -> Void) -> Bool {
        let width = CVPixelBufferGetWidth(frame.buffer), height = CVPixelBufferGetHeight(frame.buffer)
        let clean = state.withLock { $0.size = frame.size; $0.inLog = frame.colour.isLog; return $0.recorder.flatMap { $0.kind.isLog ? $0 : nil } }
        // A Log clip keeps the camera's frame as it is, whether or not it can be shown.
        if let clean {
            if frame.colour.isLog { clean.add(frame.buffer, at: frame.time) }
            guard target != nil else { return true }
        }
        let shape = Double(width) / Double(height)
        let target = target.flatMap { (t: MTLTexture) -> MTLTexture? in
            let ratio = Double(t.width) / Double(t.height) / shape
            return ratio > 0.9 && ratio < 1.1 ? t : nil
        }
        guard target != nil || recorder != nil else {
            state.withLock { $0.dropped += 1 }
            logError("viewfinder dropped a frame of another shape: \(width)x\(height)")
            return false
        }
        // Claim the renderer, and the linear intermediate with it, or drop the frame.
        let claim: (recipe: Recipe, metered: Bool, wanted: [SnapshotRequest], marks: ZebraPass.Marks, hdr: Bool, film: FilmRecorder?, seed: UInt32, glass: [FilmStock])? = state.withLock { s in
            guard !s.busy else { s.dropped += 1; return nil }
            s.busy = true
            s.drawn += 1
            defer { s.wanted = [] }
            // Every fourth frame is metered; when frames come slower than ten a second, every one is, or the reading would be seconds old.
            let now = CACurrentMediaTime(), slow = s.lastDrawAt > 0 && now - s.lastDrawAt > 0.1
            s.lastDrawAt = now
            return (s.recipe, s.drawn % 4 == 0 || slow, s.wanted, s.marks, s.hdr, s.recorder, UInt32(truncatingIfNeeded: s.drawn), s.films)
        }
        guard let claim else { return false }

        let commandBuffer: MTLCommandBuffer, held: ([CVMetalTexture], MTLTexture)
        let limit = frame.colour.isLog ? LiveMeter.logLimit : LiveMeter.limit
        var small: [Int: MTLTexture] = [:]
        var filmed: (buffer: CVPixelBuffer, held: CVMetalTexture)?
        var shown: GlassFrame?
        var own: [ObjectIdentifier: MTLTexture] = [:]     // a snapshot asked for in a recipe of its own
        do {
            if let l = linear, l.width != width || l.height != height { linear = nil }
            let linear = try linear ?? gpu.texture(width: width, height: height)
            self.linear = linear
            guard let cb = gpu.queue.makeCommandBuffer() else { throw DrawError.noCommandBuffer }
            var planes: [CVMetalTexture] = []
            func plane(_ i: Int, _ format: MTLPixelFormat, _ w: Int, _ h: Int) throws -> MTLTexture {
                var cv: CVMetalTexture?
                let made = CVMetalTextureCacheCreateTextureFromImage(nil, cache, frame.buffer, nil, format, w, h, i, &cv)
                guard made == kCVReturnSuccess, let cv, let t = CVMetalTextureGetTexture(cv) else { throw DrawError.textureCache(made) }
                planes.append(cv)
                return t
            }
            if frame.colour.isLog {
                let b = frame.buffer, luma = try plane(0, .r16Unorm, width, height), chroma = try plane(1, .rg16Unorm, CVPixelBufferGetWidthOfPlane(b, 1), CVPixelBufferGetHeightOfPlane(b, 1))
                try lineariser.encodeLog(luma: luma, chroma: chroma, colour: frame.colour, into: linear, on: cb)
            } else {
                try lineariser.encode(plane(0, .bgra8Unorm, width, height), colour: frame.colour, into: linear, on: cb)
            }
            if let target, !claim.marks.isEmpty, let zebraPass {
                if let d = developed, d.width != target.width || d.height != target.height { developed = nil }
                let developed = try developed ?? gpu.texture(width: target.width, height: target.height)
                self.developed = developed
                try graph.encode(linear, fullSize: frame.size, recipe: claim.recipe, into: developed, on: cb, spatial: false)
                try zebraPass.encode(developed, linear: linear, band: claim.recipe.latitude, sensor: limit, marks: claim.marks, into: target,
                                     linearLight: claim.hdr, on: cb)
            } else if let target {
                try graph.encode(linear, fullSize: frame.size, recipe: claim.recipe, display: claim.hdr ? .screen : .sdr, into: target, on: cb, spatial: false)
            }
            if let target, !claim.glass.isEmpty {
                let slot = claim.seed % 3, textures = try glassTextures(Int(slot), like: target, count: claim.glass.count)
                for (stock, texture) in zip(claim.glass, textures) {
                    try graph.encode(linear, fullSize: frame.size, recipe: CaptureModel.liveRecipe(stock), display: claim.hdr ? .screen : .sdr, into: texture, on: cb, spatial: false)
                }
                shown = GlassFrame(films: claim.glass.map(\.id), textures: textures, isLinear: claim.hdr)
            }
            // The clip's own frame: the same light through the same film, whole, without the marks and with the grain, new for each frame.
            if let film = claim.film, !film.kind.isLog, let empty = film.empty() {
                var cvFilm: CVMetalTexture?
                let made = CVMetalTextureCacheCreateTextureFromImage(nil, cache, empty, [kCVMetalTextureUsage: MTLTextureUsage([.shaderWrite, .shaderRead]).rawValue] as CFDictionary,
                                                                     film.kind.isProRes ? .bgr10a2Unorm : .bgra8Unorm, width, height, 0, &cvFilm)
                guard made == kCVReturnSuccess, let cvFilm, let t = CVMetalTextureGetTexture(cvFilm) else { throw DrawError.textureCache(made) }
                guard CVPixelBufferGetWidth(empty) == width, CVPixelBufferGetHeight(empty) == height else { throw DrawError.wrongShape }
                var recipe = claim.recipe
                recipe.film.grain = film.grain
                try graph.encode(linear, fullSize: frame.size, recipe: recipe, into: t, on: cb, grain: film.grain > 0, seed: claim.seed, spatial: false)
                filmed = (empty, cvFilm)
            }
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
            held = (planes, linear)
        } catch {
            claim.wanted.forEach { $0.fulfil(nil) }
            state.withLock { $0.busy = false; $0.drawn -= 1; $0.dropped += 1 }   // could not draw: count it as dropped
            logError("viewfinder could not draw a frame: \(error)")
            return false
        }

        let committed = CACurrentMediaTime()
        // The handler holds the frame (its pool buffer) and the cache's texture until the GPU is done; both go when it returns.
        nonisolated(unsafe) let inFlight = (frame, held)   // not Sendable; used only by the one handler below
        nonisolated(unsafe) let intoFilm = filmed
        let shows = target != nil
        let intoGlass = shown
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
                if let intoGlass, !$0.films.isEmpty { $0.glass = intoGlass }
                $0.milliseconds = (gpuTime > 0 ? gpuTime : CACurrentMediaTime() - committed) * 1000
            }
            if let intoFilm { claim.film?.add(intoFilm.buffer, at: inFlight.0.time) }
            // The metered light is read aside, and the next frame uses the other texture at once.
            let aside = claim.metered ? spare.withLockUnchecked { s -> Bool in
                guard let other = s else { return false }
                self.linear = other; s = nil
                return true
            } : false
            // Free before presenting, so a frame drawn as soon as this one shows is not dropped; a metered frame stays busy for the read.
            if !claim.metered || aside { state.withLock { $0.busy = false; $0.heldMs = (CACurrentMediaTime() - committed) * 1000 } }
            if shows { present() }
            logStats(inFlight.0)
            guard claim.metered else { return }
            nonisolated(unsafe) let linear = inFlight.1.1   // `busy` stays set (or it was put aside), so the next frame cannot write it before the read
            meterQueue.async { [self] in
                let start = CACurrentMediaTime()
                let reading = meter.read(linear, limit: limit)
                let end = CACurrentMediaTime()
                state.withLock {
                    $0.reading = reading; $0.readingAt = committed
                    if !aside { $0.busy = false; $0.heldMs = (end - committed) * 1000 }
                    $0.meterMs = (end - start) * 1000
                }
                if let next = aside ? linear : try? gpu.texture(width: width, height: height) { spare.withLockUnchecked { $0 = next } }
            }
        }
        commandBuffer.commit()
        return true
    }

    /// Asks for a picture of the next frame drawn, developed with the live recipe into 32 × 24 (24 × 32 for an upright frame), in Display P3
    /// as the viewfinder shows it. Returns at once: the next `draw` adds the small render to its own command buffer, and the request's
    /// `value()` gives the picture, or nil if no frame arrives within `timeout` seconds.
    /// `longEdge` 0 is the 32 × 24 the match figure uses; the picture shown after a shot asks for a larger one, at most 1600.
    /// `recipe` develops it in another recipe than the live one (the film sheet's live swatches).
    func requestSnapshot(timeout: Double = 0.5, longEdge: Int = 0, recipe: Recipe? = nil) -> SnapshotRequest {
        let request = SnapshotRequest(longEdge: longEdge, recipe: recipe)
        state.withLock { $0.wanted.append(request) }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { request.fulfil(nil) }
        return request
    }

    /// `seed` counts the frames drawn, so the one before stays untouched while the screen may still be reading it.
    private func glassTextures(_ slot: Int, like target: MTLTexture, count: Int) throws -> [MTLTexture] {
        if let t = glass[slot].first, t.width != target.width || t.height != target.height || t.pixelFormat != target.pixelFormat { glass[slot] = [] }
        while glass[slot].count < count {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: target.pixelFormat, width: target.width, height: target.height, mipmapped: false)
            d.usage = [.shaderWrite, .shaderRead]; d.storageMode = .private
            guard let made = gpu.device.makeTexture(descriptor: d) else { throw RenderGraphError.couldNotStart }
            glass[slot].append(made)
        }
        return Array(glass[slot].prefix(count))
    }

    private func snapshotTarget(for frame: CGSize, longEdge: Int) -> MTLTexture? {
        let wide = frame.width > frame.height
        let long = longEdge > 0 ? min(longEdge, 1600) : 32, short = long * 3 / 4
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

extension CGImage {
    /// Left for right.
    var unmirrored: CGImage? {
        guard let space = colorSpace, let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                                        bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        c.translateBy(x: CGFloat(width), y: 0); c.scaleBy(x: -1, y: 1)
        c.draw(self, in: CGRect(x: 0, y: 0, width: width, height: height))
        return c.makeImage()
    }
}

/// One camera frame, in each of the films the glass asked for.
struct GlassFrame: @unchecked Sendable {     // its textures are only read, until two frames later
    let films: [String], textures: [MTLTexture]
    /// Drawn for an HDR layer: linear light.
    let isLinear: Bool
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
