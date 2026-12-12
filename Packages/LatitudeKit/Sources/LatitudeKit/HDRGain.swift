import Foundation

/// The HDR gain: how much brighter than its SDR value a pixel is shown on an HDR screen. The Metal copy is in Develop.metal.
public enum HDRGain {
    /// Stops of headroom over the SDR picture: the gain tops out at 2^headroomStops.
    public static let headroomStops: Float = 2

    /// 1 up to a stop over mid grey, rising to the headroom a stop past `white`, the shoulder white point the pixel's tone uses.
    /// `luminance` is linear, at the input to the display transform.
    public static func gain(luminance: Float, white: Float) -> Float {
        let s = log2(max(luminance, 1e-6) / 0.18), sw = log2(white / 0.18)
        let t = min(max((s - 1) / sw, 0), 1)       // smoothstep(1, sw + 1, s)
        return exp2(headroomStops * t * t * (3 - 2 * t))
    }
}
