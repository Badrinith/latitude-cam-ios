import LatitudeKit
import MetalKit
import os
import SwiftUI

/// The Metal view. Sized by its parent to a rect of the picture's shape (Classic's layout frame, a design's `CameraDeck.fit`), so it never crops or stretches.
/// Its layer is the source's preview layer: the camera turns its frames to be level in it.
struct ViewfinderView: UIViewRepresentable {
    let renderer: ViewfinderRenderer
    let source: FrameSource
    let hdr: Bool

    init(renderer: ViewfinderRenderer, source: FrameSource, hdr: Bool = false) {
        self.renderer = renderer
        self.source = source
        self.hdr = hdr
    }

    /// The token of the view that last took each live source's frames, so a view going away clears `onFrame` only if it is
    /// still its own. Keyed by the source's identity, which is exact while the coordinator's weak reference to it is alive.
    @MainActor private static var owners: [ObjectIdentifier: UUID] = [:]
    private static let log = Logger(subsystem: "com.latitude.cam.two", category: "viewfinder")

    @MainActor final class Coordinator {
        weak var source: FrameSource?
        let token = UUID()
        init(source: FrameSource) { self.source = source }
    }

    func makeCoordinator() -> Coordinator { Coordinator(source: source) }

    /// MTKView resizes its drawable only when `currentDrawable` is read, which this view never does (frames take the layer's
    /// nextDrawable() off the main thread); so the drawable follows the bounds here, or a new picture shape would never fit it.
    final class SizedMTKView: MTKView {
        override func layoutSubviews() {
            super.layoutSubviews()
            guard !bounds.isEmpty else { return }   // a zero drawable size is refused
            (layer as? CAMetalLayer)?.drawableSize = CGSize(width: bounds.width * contentScaleFactor, height: bounds.height * contentScaleFactor)
        }
        override func didMoveToWindow() { super.didMoveToWindow(); setNeedsLayout() }   // a new screen can change the scale, not the bounds
    }

    func makeUIView(context: Context) -> MTKView {
        let view = SizedMTKView(frame: .zero)
        view.backgroundColor = .black
        guard let gpu = try? GPU.shared() else {
            Self.log.error("viewfinder has no Metal device; it will stay black")
            return view
        }
        view.device = gpu.device
        view.framebufferOnly = false                  // the render graph writes the drawable from a compute kernel
        view.colorPixelFormat = .bgra8Unorm
        view.isPaused = true                          // drawn only when a frame arrives
        view.enableSetNeedsDisplay = false
        view.isOpaque = true
        view.autoResizeDrawable = false               // SizedMTKView.layoutSubviews alone sets the drawable's size
        // MTKView's currentDrawable is main-thread only; frames arrive on the camera's queue, where the layer's nextDrawable() is safe.
        guard let layer = view.layer as? CAMetalLayer else {
            Self.log.error("viewfinder's layer is not a CAMetalLayer; it will stay black")
            return view
        }
        ScreenRange.apply(to: layer, hdr: hdr, sdrFormat: .bgra8Unorm)
        renderer.setHDR(hdr)

        nonisolated(unsafe) let drawingLayer = layer  // CAMetalLayer is not Sendable; only nextDrawable() is called off the main thread
        let renderer = renderer
        source.onFrame = { frame in
            let films = renderer.recorder
            let clean = films?.kind.isLog == true         // its frames need no drawing, so none is waited for
            if films != nil, !clean { renderer.waitUntilFree(seconds: 0.02) }
            guard !renderer.isBusy else { if clean { renderer.draw(frame, into: nil) {} } else { renderer.noteDropped() }; return }   // skip before taking a drawable
            guard let drawable = drawingLayer.nextDrawable() else { if films != nil { renderer.draw(frame, into: nil) {} }; return }
            nonisolated(unsafe) let presenting = drawable   // presented once, from the GPU completion handler
            renderer.draw(frame, into: drawable.texture) { FrontMirror.shared.copy(presenting.texture); presenting.present() }
        }
        Self.owners[ObjectIdentifier(source)] = context.coordinator.token
        source.attach(previewLayer: layer)
        return view
    }

    /// A changed source or renderer is ignored; the view keeps its first ones. A changed `hdr` is applied to both.
    func updateUIView(_ view: MTKView, context: Context) {
        guard view.device != nil, let layer = view.layer as? CAMetalLayer else { return }
        ScreenRange.apply(to: layer, hdr: hdr, sdrFormat: .bgra8Unorm)
        renderer.setHDR(hdr)
    }

    static func dismantleUIView(_ view: MTKView, coordinator: Coordinator) {
        guard let source = coordinator.source, owners[ObjectIdentifier(source)] == coordinator.token else { return }
        owners[ObjectIdentifier(source)] = nil
        source.onFrame = nil
    }
}
