import LatitudeKit
import Metal
import QuartzCore

/// A picture layer's range: HDR (Display.screen's extended linear P3, with the export's headroom) or the SDR layer it always was.
enum ScreenRange {
    /// `sdrFormat`: the layer's own format when off (the viewfinder and the front mirror bgra8Unorm, the editor rgba16Float).
    static func apply(to layer: CAMetalLayer, hdr: Bool, sdrFormat: MTLPixelFormat) {
        layer.pixelFormat = hdr ? .rgba16Float : sdrFormat
        layer.colorspace = CGColorSpace(name: hdr ? CGColorSpace.extendedLinearDisplayP3 : CGColorSpace.displayP3)
        layer.preferredDynamicRange = hdr ? .high : .standard
        layer.contentsHeadroom = hdr ? CGFloat(exp2(HDRGain.headroomStops)) : 0
    }
}
