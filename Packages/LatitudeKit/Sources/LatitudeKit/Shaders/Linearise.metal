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

// Undoes Develop.metal's stage 6 curve on linear light already in the working space, clamped to 0...1 first.
// Forward: d = x^c / (x^c + k) * (b + k) / b. Inverse: y = d * b / (b + k), x = (k y / (1 - y))^(1/c); y < 1 always.
static float3 undoDisplayCurve(float3 d, float white) {
    const float c = 1.5;
    float a = pow(0.18, c), b = pow(white, c);
    float k = 0.82 * a * b / (0.18 * b - a);
    float3 y = clamp(d, 0.0, 1.0) * (b / (b + k));
    return pow(k * y / (1.0 - y), 1.0 / c);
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
    float3 d = clamp(p.toWorking * srgbDecode(clamp(v, 0.0, 1.0)), 0.0, 1.0);
    // Camera frames are already developed, so undo Develop.metal's stage 6 curve as well as the encoding: the develop pass
    // with the neutral recipe then shows the frame as the camera made it, instead of a second tone curve on top.
    target.write(float4(undoDisplayCurve(d, p.white), 1.0), gid);
}

// The same undo for a processed still (the camera's HEIF or JPEG), which Core Image has already made linear: run by
// DisplayCurveUndo inside the decoder's Core Image graph. `offset` is the output's top-left in the input texture.
kernel void undoCurve(texture2d<float, access::read> source [[texture(0)]],
                      texture2d<float, access::write> target [[texture(1)]],
                      constant float& white [[buffer(0)]],
                      constant uint2& offset [[buffer(1)]],
                      uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= target.get_width() || gid.y >= target.get_height()) return;
    float4 v = source.read(gid + offset);
    target.write(float4(undoDisplayCurve(v.rgb, white), v.a), gid);
}
