import LatitudeKit
import Metal
import os
import QuartzCore
import SwiftUI

/// The viewfinder again on the Duo's front screen while it is open, so the people being photographed see the picture.
/// Each finished viewfinder frame is copied, as drawn, into the front screen's layer, which fits it with bars.
final class FrontMirror: Sendable {
    static let shared = FrontMirror()
    private let layer = OSAllocatedUnfairLock<CAMetalLayer?>(uncheckedState: nil)

    func attach(_ l: CAMetalLayer?) { nonisolated(unsafe) let l = l; layer.withLockUnchecked { $0 = l } }

    /// Called from the GPU's completion of a viewfinder frame, before it is presented; does nothing with no front screen up.
    func copy(_ texture: MTLTexture) {
        // A frame of the other format (the frame or two after HDR is switched) is skipped.
        guard let target = layer.withLockUnchecked({ $0 }), target.pixelFormat == texture.pixelFormat, let gpu = try? GPU.shared() else { return }
        let size = CGSize(width: texture.width, height: texture.height)
        if target.drawableSize != size { target.drawableSize = size }
        guard let drawable = target.nextDrawable(), drawable.texture.width == texture.width, drawable.texture.height == texture.height,
              let cb = gpu.queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() else { return }
        blit.copy(from: texture, to: drawable.texture)
        blit.endEncoding()
        cb.present(drawable)
        cb.commit()
    }
}

/// The front screen's view: a Metal layer the mirror draws into, black until frames come.
struct FrontMirrorView: UIViewRepresentable {
    let hdr: Bool     // as the viewfinder's, so its frames copy as they are
    final class LayerView: UIView {
        override static var layerClass: AnyClass { CAMetalLayer.self }
    }

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.backgroundColor = .black
        if let layer = view.layer as? CAMetalLayer, let gpu = try? GPU.shared() {
            layer.device = gpu.device
            ScreenRange.apply(to: layer, hdr: hdr, sdrFormat: .bgra8Unorm)   // as the viewfinder's
            layer.framebufferOnly = false               // a blit writes it
            layer.contentsGravity = .resizeAspect
            FrontMirror.shared.attach(layer)
        }
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {
        guard let layer = view.layer as? CAMetalLayer, layer.device != nil else { return }
        ScreenRange.apply(to: layer, hdr: hdr, sdrFormat: .bgra8Unorm)
    }

    static func dismantleUIView(_ view: LayerView, coordinator: ()) { FrontMirror.shared.attach(nil) }
}

extension View {
    /// Offers the front screen the viewfinder while the camera runs (iOS 27.1, a Duo open); `on` is the owner's setting, `hdr` the viewfinder's.
    @ViewBuilder func frontScreenMirror(_ on: Binding<Bool>, hdr: Bool) -> some View {
        if #available(iOS 27.1, *) {
            sceneAccessory { CameraCaptureAccessory(isEnabled: on) { FrontMirrorView(hdr: hdr).ignoresSafeArea() } }
        } else {
            self
        }
    }
}
