#include <metal_stdlib>
using namespace metal;

// Must match LineariseParams in FrameLineariser.swift.
struct LineariseParams {
    float3x3 toWorking;    // the frame's linear primaries to linear Display P3 (identity for a P3 frame)
    float white;           // the neutral stock's shoulder white point, scene linear, as Develop.metal gets it
};

// The sRGB curve, which Display P3 shares.
static float3 srgbDecode(float3 v) {
    return select(pow((v + 0.055) / 1.055, 2.4), v / 12.92, v <= 0.04045);
}

// undoDisplayCurve comes from DisplayCurve.metal, which FrameLineariser puts in front of this file.

kernel void linearise(texture2d<float, access::sample> source [[texture(0)]],
                      texture2d<float, access::write> target [[texture(1)]],
                      constant LineariseParams& p [[buffer(0)]],
                      uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= target.get_width() || gid.y >= target.get_height()) return;
    // Same size: read the pixel itself. Otherwise sample smoothly at the target pixel's centre (the encoded values,
    // as a camera scaler would).
    constexpr sampler smooth(coord::normalized, filter::linear, address::clamp_to_edge);
    uint2 size = uint2(target.get_width(), target.get_height());
    float3 v = all(size == uint2(source.get_width(), source.get_height()))
        ? source.read(gid).rgb
        : source.sample(smooth, (float2(gid) + 0.5) / float2(size)).rgb;
    // max returns the other operand for NaN, so nothing negative or NaN is written.
    float3 d = clamp(p.toWorking * srgbDecode(clamp(v, 0.0, 1.0)), 0.0, 1.0);
    // Camera frames are already developed, so undo Develop.metal's stage 6 curve as well as the encoding: the develop pass
    // with the neutral recipe then shows the frame as the camera made it, instead of a second tone curve on top.
    target.write(float4(undoDisplayCurve(d, p.white), 1.0), gid);
}
