#include <metal_stdlib>
using namespace metal;

// The Detail pre-pass, plan 6B. Linear in, linear out; Develop.metal runs after it.
constant float3 luma = float3(0.2290, 0.6917, 0.0793);   // Display P3 luminance weights, as in Develop.metal

struct SpatialParams {   // each tool already clamped on the CPU; a tool at 0 is skipped
    float sharpen, texture, clarity, dehaze, noise, colourNoise;
};

// (log2 luminance, min channel, luminance, 0): the three things the blurs and the bilateral read.
kernel void spatialPack(texture2d<float, access::read> src [[texture(0)]],
                        texture2d<float, access::write> pack [[texture(1)]],
                        uint2 gid [[thread_position_in_grid]]) {
    float3 c = clamp(src.read(gid).rgb, -65504.0, 65504.0);
    float y = clamp(dot(c, luma), 0.0, 65504.0);
    pack.write(float4(log2(max(y, 1e-6)), min(min(c.r, c.g), c.b), y, 0.0), gid);
}

// Colour without brightness, for the colour-noise blur.
kernel void spatialRatio(texture2d<float, access::read> src [[texture(0)]],
                         texture2d<float, access::write> ratio [[texture(1)]],
                         uint2 gid [[thread_position_in_grid]]) {
    float3 c = clamp(src.read(gid).rgb, -65504.0, 65504.0);
    ratio.write(float4(clamp(c / max(dot(c, luma), 1e-6), -64.0, 64.0), 1.0), gid);
}

// One axis of a Gaussian by bilinear tap pairs: each fetch is a linear sample between two pixels, which halves the reads. The offsets
// depend only on the tap, never on where the tile sits, so a tile matches the whole frame. (Edges clamp.)
// MPSImageGaussianBlur did not: it differed from the whole frame by up to 5/255 in the tile tests.
kernel void spatialBlur(texture2d<float, access::sample> src [[texture(0)]],
                        texture2d<float, access::write> out [[texture(1)]],
                        constant float2* taps [[buffer(0)]],   // (offset in pixels, weight); taps[0] is the centre; weights sum to 1 with the mirror
                        constant int& count [[buffer(1)]],
                        constant int2& axis [[buffer(2)]],
                        uint2 gid [[thread_position_in_grid]]) {
    constexpr sampler linearClamp(coord::pixel, filter::linear, address::clamp_to_edge);
    float2 at = float2(gid) + 0.5, step = float2(axis);
    float4 sum = src.sample(linearClamp, at) * taps[0].y;
    for (int j = 1; j < count; j++) {
        sum += taps[j].y * (src.sample(linearClamp, at + step * taps[j].x) + src.sample(linearClamp, at - step * taps[j].x));
    }
    out.write(sum, gid);
}

// One axis of a box blur, one thread per row or column, sliding the window so the cost does not depend on its width. Three of these
// per axis make a Gaussian for large sigma. Edges clamp.
kernel void spatialBox(texture2d<float, access::read> src [[texture(0)]],
                       texture2d<float, access::write> out [[texture(1)]],
                       constant int& radius [[buffer(0)]],
                       constant int2& axis [[buffer(1)]],
                       uint line [[thread_position_in_grid]]) {
    int2 size = int2(src.get_width(), src.get_height());
    int n = axis.x != 0 ? size.x : size.y, lines = axis.x != 0 ? size.y : size.x;
    if (int(line) >= lines) return;
    int2 base = axis.x != 0 ? int2(0, int(line)) : int2(int(line), 0);
    float4 sum = float4(0.0);
    for (int j = -radius; j <= radius; j++) sum += src.read(uint2(base + axis * clamp(j, 0, n - 1)));
    float inverse = 1.0 / float(2 * radius + 1);
    for (int i = 0; i < n; i++) {
        out.write(sum * inverse, uint2(base + axis * i));
        sum += src.read(uint2(base + axis * clamp(i + radius + 1, 0, n - 1))) - src.read(uint2(base + axis * clamp(i - radius, 0, n - 1)));
    }
}

// Bilateral filter on log luminance (pack.x), edges clamped.
kernel void spatialBilateral(texture2d<float, access::read> pack [[texture(0)]],
                             texture2d<float, access::write> out [[texture(1)]],
                             constant int& radius [[buffer(0)]],
                             constant float& rangeSigma [[buffer(1)]],
                             uint2 gid [[thread_position_in_grid]]) {
    int2 size = int2(pack.get_width(), pack.get_height());
    float centre = pack.read(gid).x, sigmaS = float(radius) * 0.5;
    float sum = 0.0, weights = 0.0;
    for (int dy = -radius; dy <= radius; dy++) {
        for (int dx = -radius; dx <= radius; dx++) {
            float l = pack.read(uint2(clamp(int2(gid) + int2(dx, dy), int2(0), size - 1))).x;
            float d = (l - centre) / rangeSigma;
            float w = exp(-0.5 * float(dx * dx + dy * dy) / (sigmaS * sigmaS) - 0.5 * d * d);
            sum += w * l; weights += w;
        }
    }
    out.write(float4(sum / weights, 0.0, 0.0, 1.0), gid);
}

// Unused texture slots are bound to `pack`; their tool is 0 so they are never read.
kernel void spatialApply(texture2d<float, access::read> src [[texture(0)]],
                         texture2d<float, access::read> pack [[texture(1)]],
                         texture2d<float, access::read> bilateral [[texture(2)]],
                         texture2d<float, access::read> gs [[texture(3)]],
                         texture2d<float, access::read> gt [[texture(4)]],
                         texture2d<float, access::read> gc [[texture(5)]],
                         texture2d<float, access::read> gn [[texture(6)]],
                         texture2d<float, access::write> out [[texture(7)]],
                         constant SpatialParams& p [[buffer(0)]],
                         uint2 gid [[thread_position_in_grid]]) {
    float3 rgb = clamp(src.read(gid).rgb, -65504.0, 65504.0);
    float4 pk = pack.read(gid);
    float L = pk.x, Y = max(dot(rgb, luma), 0.0);   // out of gamut can be negative; a black pixel stays black
    float L1 = p.noise > 0.0 ? mix(L, bilateral.read(gid).x, p.noise) : L;
    float L2 = L1;
    if (p.sharpen != 0.0) L2 += 1.5 * p.sharpen * clamp(L - gs.read(gid).x, -0.5, 0.5);
    if (p.texture != 0.0) L2 += 1.0 * p.texture * clamp(L - gt.read(gid).x, -1.0, 1.0);
    if (p.clarity != 0.0) {
        float m = 1.0 - smoothstep(2.0, 6.0, abs(L - log2(0.18)));   // not the deep shadows or the blown highlights
        L2 += 0.6 * p.clarity * clamp(gt.read(gid).x - gc.read(gid).x, -1.0, 1.0) * m;
    }
    float gain = exp2(L2 - L);
    float3 c = rgb * gain;
    if (p.colourNoise > 0.0) {
        float3 ratio = clamp(rgb / max(Y, 1e-6), -64.0, 64.0);   // as spatialRatio
        c = mix(ratio, gn.read(gid).rgb, p.colourNoise) * (Y * gain);
    }
    if (p.dehaze != 0.0) {
        float v = gc.read(gid).y, mY = gc.read(gid).z;
        if (p.dehaze > 0.0) {
            float h = 0.8 * p.dehaze * v;
            c = max(c - h, 0.0) * mY / max(max(mY - h, 0.2 * mY), 1e-6);   // flat black: 0/1e-6, not 0/0
        } else {
            c += 0.5 * abs(p.dehaze) * (mY - c);
        }
    }
    out.write(float4(clamp(c, 0.0, 65504.0), 1.0), gid);
}
