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

    /// The second canvas over the first, which the film's wash uncovers it with.
    var wash = false
    /// VoiceOver cannot hold the photo: this shows it before the edits, and again after.
    var compare: (() -> Void)?

    init(renderer: EditorRenderer, hdr: Bool = false, hint: String = "", wash: Bool = false, compare: (() -> Void)? = nil) {
        self.renderer = renderer; self.hdr = hdr; self.hint = hint; self.wash = wash; self.compare = compare
    }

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
        view.isAccessibilityElement = !wash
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
        if wash { renderer.washLayer = layer; return view }
        renderer.hdr = hdr
        view.renderer = renderer
        renderer.attach(layer)
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        view.accessibilityHint = hint
        view.accessibilityCustomActions = compare.map { act in [UIAccessibilityCustomAction(name: "Compare with the original") { _ in act(); return true }] }
        if let layer = view.layer as? CAMetalLayer, view.device != nil { ScreenRange.apply(to: layer, hdr: hdr, sdrFormat: .rgba16Float) }
        if !wash { renderer.hdr = hdr }
    }

    static func dismantleUIView(_ view: MTKView, coordinator: ()) {
        guard let layer = view.layer as? CAMetalLayer else { return }
        (view as? SizedMTKView)?.renderer?.detach(layer)
    }
}

/// What is still covered while a film spreads up from the bar: nothing at 1, the whole photo at 0.
struct WashCover: View, Animatable {
    var p: Double
    nonisolated var animatableData: Double { get { p } set { p = newValue } }
    var body: some View {
        GeometryReader { g in
            RadialGradient(stops: [.init(color: .clear, location: max(0, p * 1.35 - 0.35)), .init(color: .black, location: min(1, max(0.001, p * 1.35)))],
                           center: .bottom, startRadius: 0, endRadius: hypot(g.size.width / 2, g.size.height) * 1.02)
        }
    }
}
