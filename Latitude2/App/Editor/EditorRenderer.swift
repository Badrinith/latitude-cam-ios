import Foundation
import LatitudeKit
import Metal
import Observation
import os
import QuartzCore

/// The editor's live picture. The negative is decoded once by `open`; each `show` re-runs only the render graph, into the
/// attached layer's next drawable (or, with no layer, an offscreen texture of the image's size). One render at a time:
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
    @ObservationIgnored private var offscreen: MTLTexture?
    @ObservationIgnored private var waiting: Recipe?
    @ObservationIgnored private var inFlight = false
    @ObservationIgnored private var idlers: [CheckedContinuation<Void, Never>] = []
    @ObservationIgnored private let log = Logger(subsystem: "com.latitude.cam.two", category: "editor")

    init(developer: Developer, gpu: GPU) {
        self.developer = developer
        self.gpu = gpu
    }

    /// Decodes the negative; a recipe shown before this finishes is drawn when it does.
    func open(_ id: UUID, source: Source, longEdge: Int) async {
        state = .opening
        negative = nil
        offscreen = nil
        do {
            let opened = try await developer.open(id, source: source, longEdge: longEdge)
            negative = opened
            state = .ready(asShot: opened.asShot)
        } catch {
            log.error("editor could not open the negative: \(error, privacy: .public)")
            state = .failed
        }
        drawNext()
    }

    /// The layer to draw into from now on. Called again when its size changes: the last picture is drawn again at the new size.
    func attach(_ layer: CAMetalLayer) {
        self.layer = layer
        if waiting == nil { waiting = lastDrawn }
        drawNext()
    }

    /// Latest wins: replaces any recipe still waiting.
    func show(_ recipe: Recipe) {
        waiting = recipe
        drawNext()
    }

    /// Returns once no render is on the GPU and none can start now.
    func idle() async {
        guard inFlight else { return }
        await withCheckedContinuation { idlers.append($0) }
    }

    private func drawNext() {
        guard !inFlight else { return }
        guard let negative, let recipe = waiting, let target = nextTarget(for: negative) else { return settle() }
        guard let cb = gpu.developQueue.makeCommandBuffer() else { return settle() }
        do {
            try developer.encode(negative, recipe: recipe, into: target.texture, on: cb)
        } catch {
            log.error("editor could not draw: \(error, privacy: .public)")
            waiting = nil
            return settle()
        }
        if let drawable = target.drawable { cb.present(drawable) }
        waiting = nil
        inFlight = true
        renders += 1
        cb.addCompletedHandler { @Sendable [weak self] cb in
            let ok = cb.status == .completed
            Task { @MainActor in self?.finished(recipe, ok: ok) }
        }
        cb.commit()
    }

    private func finished(_ recipe: Recipe, ok: Bool) {
        inFlight = false
        if ok { lastDrawn = recipe } else { log.error("editor GPU work failed") }
        drawNext()
    }

    /// The layer's next drawable, or the offscreen texture with no layer. Nil for a zero-size layer: draw nothing and wait.
    private func nextTarget(for negative: OpenNegative) -> (texture: MTLTexture, drawable: CAMetalDrawable?)? {
        if let layer {
            guard layer.drawableSize.width > 0, layer.drawableSize.height > 0, let drawable = layer.nextDrawable() else { return nil }
            return (drawable.texture, drawable)
        }
        if offscreen == nil { offscreen = try? gpu.texture(width: negative.image.width, height: negative.image.height) }
        return offscreen.map { ($0, nil) }
    }

    private func settle() {
        let waking = idlers
        idlers = []
        waking.forEach { $0.resume() }
    }
}
