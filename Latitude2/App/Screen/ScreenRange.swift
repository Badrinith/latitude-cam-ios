import LatitudeKit
import Metal
import QuartzCore

/// A picture layer's range: HDR (Display.screen's extended linear P3, with the export's headroom) or the SDR layer it always was.
enum ScreenRange {
    /// `sdrFormat`: the layer's own format when off (the viewfinder and the front mirror bgra8Unorm, the editor rgba16Float).
    static func apply(to layer: CAMetalLayer, hdr: Bool, sdrFormat: MTLPixelFormat) {
        let format = hdr ? MTLPixelFormat.rgba16Float : sdrFormat, space = hdr ? CGColorSpace.extendedLinearDisplayP3 : CGColorSpace.displayP3
        let range: CALayer.DynamicRange = hdr ? .high : .standard
        // Called on every SwiftUI update: a layer already in range is left alone.
        guard layer.pixelFormat != format || layer.preferredDynamicRange != range || layer.colorspace?.name != space else { return }
        layer.pixelFormat = format
        layer.colorspace = CGColorSpace(name: space)
        layer.preferredDynamicRange = range
        layer.contentsHeadroom = hdr ? CGFloat(exp2(HDRGain.headroomStops)) : 0
    }
}
