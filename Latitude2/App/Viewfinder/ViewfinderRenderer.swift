import CoreVideo
import QuartzCore
import Foundation
import LatitudeKit
import Metal
import os
import Synchronization

/// Turns frames into pictures. Owns the lineariser, the render graph and the meter. Not tied to a view, so it can be tested.
// @unchecked: the texture cache is thread-safe; `linear` is touched only while holding `busy`; the rest is in the `state` Mutex.
final class ViewfinderRenderer: @unchecked Sendable {
    private struct State {
        var recipe = Recipe.neutral
        var busy = false
        var drawn = 0, dropped = 0
        var milliseconds = 0.0
        var reading = MeterReading.empty
        var metering = false             // a meter read of the linear intermediate is in progress
        #if DEBUG
        var lastLog = 0.0
        #endif
    }

    private let gpu: GPU
    private let lineariser: FrameLineariser
    private let graph: RenderGraph
    private let meter: Meter
    private let cache: CVMetalTextureCache
    private let state = Mutex(State())
    private var linear: MTLTexture?        // the frame's size, reused until the size changes; owned by whoever set `busy`
    private let meterQueue = DispatchQueue(label: "Latitude2.viewfinder.meter", qos: .userInitiated)
    private let meterDone = NSCondition()  // `reading` waits on it while a meter read is in progress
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

    /// The newest meter reading. Updated every fourth frame drawn.
    /// If a read is in progress (it starts as that frame presents) this waits for it, so it is never one reading behind.
    var reading: MeterReading {
        meterDone.lock()
        defer { meterDone.unlock() }
        while state.withLock({ $0.metering }) { meterDone.wait() }
        return state.withLock { $0.reading }
    }

    var framesDrawn: Int { state.withLock { $0.drawn } }
    var framesDropped: Int { state.withLock { $0.dropped } }
    /// GPU time of the last finished frame.
    var lastFrameMilliseconds: Double { state.withLock { $0.milliseconds } }

    /// Draws `frame` into `target` (the drawable's texture, or any texture in a test) and calls `present` once the GPU has finished.
    /// Returns false, having done nothing, if the last frame is still being drawn.
    /// `target` must have the frame's aspect ratio: the render graph stretches to fill it.
    @discardableResult func draw(_ frame: CameraFrame, into target: MTLTexture, present: @escaping @Sendable () -> Void) -> Bool {
        let width = CVPixelBufferGetWidth(frame.buffer), height = CVPixelBufferGetHeight(frame.buffer)
        // Claim the renderer, and the linear intermediate with it, or drop the frame.
        let claim: (recipe: Recipe, metered: Bool)? = state.withLock { s in
            guard !s.busy else { s.dropped += 1; return nil }
            s.busy = true
            s.drawn += 1
            return (s.recipe, s.drawn % 4 == 0)
        }
        guard let claim else { return false }

        if let l = linear, l.width != width || l.height != height { linear = nil }
        if linear == nil { linear = try? gpu.texture(width: width, height: height) }
        var cvTexture: CVMetalTexture?
        guard let linear,
              CVMetalTextureCacheCreateTextureFromImage(nil, cache, frame.buffer, nil, .bgra8Unorm, width, height, 0, &cvTexture) == kCVReturnSuccess,
              let cvTexture, let source = CVMetalTextureGetTexture(cvTexture),
              let commandBuffer = gpu.queue.makeCommandBuffer(),
              (try? lineariser.encode(source, colour: frame.colour, into: linear, on: commandBuffer)) != nil,
              (try? graph.encode(linear, fullSize: frame.size, recipe: claim.recipe, into: target, on: commandBuffer)) != nil
        else {
            state.withLock { $0.busy = false; $0.drawn -= 1; $0.dropped += 1 }   // could not draw: count it as dropped
            return false
        }
        let committed = CACurrentMediaTime()
        // The handler holds the frame (its pool buffer) and the cache's texture until the GPU is done; both go when it returns.
        nonisolated(unsafe) let held = (frame, cvTexture, linear)   // not Sendable; used only by the one handler below
        commandBuffer.addCompletedHandler { [self] cb in
            let gpuTime = cb.gpuEndTime - cb.gpuStartTime
            let ms = (gpuTime > 0 ? gpuTime : CACurrentMediaTime() - committed) * 1000   // the simulator may report no GPU times
            let metered = claim.metered && cb.status == .completed
            meterDone.lock()
            state.withLock { $0.milliseconds = ms; $0.metering = metered }
            meterDone.unlock()
            present()
            CVMetalTextureCacheFlush(cache, 0)
            logOncePerSecond()
            guard metered else { state.withLock { $0.busy = false }; return }
            nonisolated(unsafe) let linear = held.2         // `busy` stays set, so the next frame cannot write it before the read
            meterQueue.async { [self] in
                let reading = meter.read(linear)
                meterDone.lock()
                state.withLock { $0.reading = reading; $0.metering = false; $0.busy = false }
                meterDone.broadcast()
                meterDone.unlock()
            }
        }
        commandBuffer.commit()
        return true
    }

    private func logOncePerSecond() {
        #if DEBUG
        let now = CACurrentMediaTime()
        let line: (Int, Int, Double)? = state.withLock { s in
            guard now - s.lastLog >= 1 else { return nil }
            s.lastLog = now
            return (s.drawn, s.dropped, s.milliseconds)
        }
        if let (drawn, dropped, ms) = line {
            log.notice("viewfinder drawn \(drawn, privacy: .public) dropped \(dropped, privacy: .public) gpu \(ms, format: .fixed(precision: 2), privacy: .public) ms")
        }
        #endif
    }
}
