import LatitudeKit
import MetalKit
import SwiftUI

/// The Metal view. Sized by its parent to the layout's frame; it never crops or stretches because that frame has the picture's shape.
struct ViewfinderView: UIViewRepresentable {
    let renderer: ViewfinderRenderer
    let source: FrameSource

    init(renderer: ViewfinderRenderer, source: FrameSource) {
        self.renderer = renderer
        self.source = source
    }

    /// Which view last took each source's frames, so a view going away clears `onFrame` only if it is still its own.
    @MainActor private static var owners: [ObjectIdentifier: ObjectIdentifier] = [:]

    @MainActor final class Coordinator {
        weak var source: FrameSource?
        init(source: FrameSource) { self.source = source }
    }

    func makeCoordinator() -> Coordinator { Coordinator(source: source) }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: try? GPU.shared().device)
        view.framebufferOnly = false                  // the render graph writes the drawable from a compute kernel
        view.colorPixelFormat = .bgra8Unorm
        view.isPaused = true                          // drawn only when a frame arrives
        view.enableSetNeedsDisplay = false
        view.isOpaque = true
        view.backgroundColor = .black
        // MTKView's currentDrawable is main-thread only; frames arrive on the camera's queue, where the layer's nextDrawable() is safe.
        let layer = view.layer as! CAMetalLayer
        // Develop.metal writes Display P3 primaries with the sRGB transfer curve: that is the displayP3 colour space.
        layer.colorspace = CGColorSpace(name: CGColorSpace.displayP3)

        nonisolated(unsafe) let drawingLayer = layer  // CAMetalLayer is not Sendable; only nextDrawable() is called off the main thread
        let renderer = renderer
        source.onFrame = { frame in
            guard let drawable = drawingLayer.nextDrawable() else { return }
            nonisolated(unsafe) let presenting = drawable   // presented once, from the GPU completion handler
            renderer.draw(frame, into: drawable.texture) { presenting.present() }
        }
        Self.owners[ObjectIdentifier(source)] = ObjectIdentifier(context.coordinator)
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {}

    static func dismantleUIView(_ view: MTKView, coordinator: Coordinator) {
        guard let source = coordinator.source, owners[ObjectIdentifier(source)] == ObjectIdentifier(coordinator) else { return }
        owners[ObjectIdentifier(source)] = nil
        source.onFrame = nil
    }
}
