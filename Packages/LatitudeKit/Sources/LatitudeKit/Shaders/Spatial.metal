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

// One axis of a Gaussian, edges clamped. Taps and weights are exact and the same wherever the tile sits, which MPSImageGaussianBlur is
// not: it differed from the whole frame by up to 5/255 in the tile tests.
kernel void spatialBlur(texture2d<float, access::read> src [[texture(0)]],
                        texture2d<float, access::write> out [[texture(1)]],
                        constant float* weights [[buffer(0)]],   // weights[0...radius], one side, summing to 1 with the mirror
                        constant int& radius [[buffer(1)]],
                        constant int2& axis [[buffer(2)]],
                        uint2 gid [[thread_position_in_grid]]) {
    int2 size = int2(src.get_width(), src.get_height());
    float4 sum = src.read(gid) * weights[0];
    for (int i = 1; i <= radius; i++) {
        sum += weights[i] * (src.read(uint2(clamp(int2(gid) + axis * i, int2(0), size - 1)))
                           + src.read(uint2(clamp(int2(gid) - axis * i, int2(0), size - 1))));
    }
    out.write(sum, gid);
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
    float L = pk.x, Y = dot(rgb, luma);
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
        float3 ratio = rgb / max(Y, 1e-6);
        c = mix(ratio, gn.read(gid).rgb, p.colourNoise) * (Y * gain);
    }
    if (p.dehaze != 0.0) {
        float v = gc.read(gid).y, mY = gc.read(gid).z;
        if (p.dehaze > 0.0) {
            float h = 0.8 * p.dehaze * v;
            c = max(c - h, 0.0) * mY / max(mY - h, 0.2 * mY);
        } else {
            c += 0.5 * abs(p.dehaze) * (mY - c);
        }
    }
    out.write(float4(clamp(c, 0.0, 65504.0), 1.0), gid);
}
