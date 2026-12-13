import LatitudeKit
import MetalKit
import SwiftUI

/// The editor's picture: a Metal view set up as the viewfinder's, drawn only by `EditorRenderer`.
/// The caller must give it the picture's aspect ratio: the render graph stretches to fill the drawable.
struct EditorCanvas: UIViewRepresentable {
    let renderer: EditorRenderer
    var hdr = false
    /// VoiceOver: what the picture cannot do (a brush mask is painted by touch).
    var hint = ""

    init(renderer: EditorRenderer, hdr: Bool = false, hint: String = "") { self.renderer = renderer; self.hdr = hdr; self.hint = hint }

    /// The drawable follows the bounds (MTKView resizes it only when `currentDrawable` is read, which this view never does);
    /// each new size hands the layer to the renderer again, which redraws the last picture at that size.
    final class SizedMTKView: MTKView {
        var renderer: EditorRenderer?
        override func layoutSubviews() {
            super.layoutSubviews()
            guard !bounds.isEmpty, let layer = layer as? CAMetalLayer else { return }   // a zero drawable size is refused
            let size = CGSize(width: bounds.width * contentScaleFactor, height: bounds.height * contentScaleFactor)
            guard layer.drawableSize != size else { return }
            layer.drawableSize = size
            renderer?.attach(layer)
        }
        override func didMoveToWindow() { super.didMoveToWindow(); setNeedsLayout() }   // a new screen can change the scale, not the bounds
    }

    func makeUIView(context: Context) -> MTKView {
        let view = SizedMTKView(frame: .zero)
        view.backgroundColor = .black
        view.isAccessibilityElement = true
        view.accessibilityLabel = "The picture"
        view.accessibilityTraits = .image
        guard let gpu = try? GPU.shared(), let layer = view.layer as? CAMetalLayer else { return view }   // no Metal: stays black
        view.device = gpu.device
        view.framebufferOnly = false                  // the render graph writes the drawable from a compute kernel
        view.colorPixelFormat = .rgba16Float
        view.isPaused = true                          // drawn only when the recipe changes
        view.enableSetNeedsDisplay = false
        view.isOpaque = true
        view.autoResizeDrawable = false               // layoutSubviews alone sets the drawable's size
        ScreenRange.apply(to: layer, hdr: hdr, sdrFormat: .rgba16Float)
        renderer.hdr = hdr
        view.renderer = renderer
        renderer.attach(layer)
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        view.accessibilityHint = hint
        if let layer = view.layer as? CAMetalLayer, view.device != nil { ScreenRange.apply(to: layer, hdr: hdr, sdrFormat: .rgba16Float) }
        renderer.hdr = hdr
    }

    static func dismantleUIView(_ view: MTKView, coordinator: ()) {
        guard let layer = view.layer as? CAMetalLayer else { return }
        (view as? SizedMTKView)?.renderer?.detach(layer)
    }
}
