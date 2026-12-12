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
    private let fixing = OSAllocatedUnfairLock(initialState: false)   // a format fix is queued on main; later mismatches add none

    func attach(_ l: CAMetalLayer?) { nonisolated(unsafe) let l = l; layer.withLockUnchecked { $0 = l } }

    /// Called from the GPU's completion of a viewfinder frame, before it is presented; does nothing with no front screen up.
    func copy(_ texture: MTLTexture) {
        guard let target = layer.withLockUnchecked({ $0 }), let gpu = try? GPU.shared() else { return }
        // A frame of the other format (HDR was switched) is skipped, and the layer is set to the viewfinder's range: the front
        // screen's accessory may never update its view, which would leave it black.
        guard target.pixelFormat == texture.pixelFormat else { return fix(target, hdr: texture.pixelFormat == .rgba16Float) }
        let size = CGSize(width: texture.width, height: texture.height)
        if target.drawableSize != size { target.drawableSize = size }
        guard let drawable = target.nextDrawable(), drawable.texture.width == texture.width, drawable.texture.height == texture.height,
              drawable.texture.pixelFormat == texture.pixelFormat,   // updateUIView may have changed the format since the check above
              let cb = gpu.queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() else { return }
        blit.copy(from: texture, to: drawable.texture)
        blit.endEncoding()
        cb.present(drawable)
        cb.commit()
    }

    private func fix(_ target: CAMetalLayer, hdr: Bool) {
        guard fixing.withLock({ queued in defer { queued = true }; return !queued }) else { return }
        nonisolated(unsafe) let target = target
        DispatchQueue.main.async { [self] in
            // A layer detached since (its view gone, or another attached) is left as its view set it.
            if layer.withLockUnchecked({ $0 }) === target { ScreenRange.apply(to: target, hdr: hdr, sdrFormat: .bgra8Unorm) }
            fixing.withLock { $0 = false }
        }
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
