#include <metal_stdlib>
using namespace metal;

// Must match LineariseParams in FrameLineariser.swift.
struct LineariseParams {
    float3x3 toWorking;    // the frame's linear primaries to linear Display P3 (identity for a P3 frame)
};

// The sRGB curve, which Display P3 shares. Camera frames are already tone-mapped, so undoing only the encoding is
// the approximate inverse: 119 of 255 (the encoding of 0.18) comes back as 0.1845.
static float3 srgbDecode(float3 v) {
    return select(pow((v + 0.055) / 1.055, 2.4), v / 12.92, v <= 0.04045);
}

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
    float3 rgb = max(p.toWorking * srgbDecode(clamp(v, 0.0, 1.0)), 0.0);
    target.write(float4(rgb, 1.0), gid);
}
