#include <metal_stdlib>
using namespace metal;

// Heal and clone spots, plan 7C (builder's call 5). Every position is absolute: in pixels of the full picture at the source's
// scale, so a tile computes exactly what the whole frame does.

constant uint K = 32;                    // boundary angles

struct SpotParams {                      // must match RetouchPass.SpotParams: 64 bytes
    float2 centre, source;               // the destination's and the source's centres
    float2 dstOrigin, srcOrigin;         // where each patch texture's (0, 0) sits
    float2 copyOrigin;                   // where the copy's (0, 0) sits
    int2 gridOrigin;                     // the copy pixel of the grid's first thread
    float radius;
    uint clone;
    uint base;                           // this spot's first d_k in the buffer
    float opacity;
};

// Bilinear, with reads past the texture clamped to its edge; `q` is absolute, pixel centres at .5.
static float4 sampleAt(texture2d<float, access::read> t, float2 q) {
    float2 g = q - 0.5, i = floor(g), f = g - i;
    int2 hi = int2(t.get_width(), t.get_height()) - 1, a = int2(i);
    uint2 p0 = uint2(clamp(a, int2(0), hi)), p1 = uint2(clamp(a + 1, int2(0), hi));
    float4 top = mix(t.read(uint2(p0.x, p0.y)), t.read(uint2(p1.x, p0.y)), f.x);
    float4 bottom = mix(t.read(uint2(p0.x, p1.y)), t.read(uint2(p1.x, p1.y)), f.x);
    return mix(top, bottom, f.y);
}

// d_k: the mean of dst - src at 0.95R, R and 1.05R along angle k.
kernel void retouchRing(texture2d<float, access::read> dst [[texture(0)]],
                        texture2d<float, access::read> src [[texture(1)]],
                        constant SpotParams &p [[buffer(0)]],
                        device float4 *d [[buffer(1)]],
                        uint k [[thread_position_in_grid]]) {
    if (k >= K) return;
    float th = 2 * M_PI_F * float(k) / float(K);
    float2 u = float2(cos(th), sin(th));
    const float radii[3] = { 0.95, 1.0, 1.05 };
    float4 sum = 0;
    for (uint i = 0; i < 3; i++) {
        float2 o = u * (radii[i] * p.radius);
        sum += sampleAt(dst, p.centre + o - p.dstOrigin) - sampleAt(src, p.source + o - p.srcOrigin);
    }
    d[p.base + k] = sum / 3;
}

// The spot over the copy: src(p + offset), plus for heal the normalised Poisson sum of d_k, blended in by alpha.
kernel void retouchSpot(texture2d<float, access::read> src [[texture(0)]],
                        texture2d<float, access::read_write> copy [[texture(1)]],
                        constant SpotParams &p [[buffer(0)]],
                        const device float4 *d [[buffer(1)]],
                        uint2 gid [[thread_position_in_grid]]) {
    int2 pix = p.gridOrigin + int2(gid);
    float2 v = p.copyOrigin + float2(pix) + 0.5 - p.centre;
    float r = length(v), R = p.radius;
    if (r >= R) return;
    float alpha = p.opacity * (1 - smoothstep(p.clone != 0 ? 0.7 * R : 0.85 * R, R, r));
    if (alpha <= 0) return;                // nothing to add, and rho may round to 1 here
    float4 out = sampleAt(src, p.source + v - p.srcOrigin);
    if (p.clone == 0) {
        float rho = r / R, phi = atan2(v.y, v.x);
        // Normalised by the weights' sum, not K: 32 angles alone ripple near the rim (Ruling 3).
        float4 c = 0;
        float sum = 0;
        for (uint k = 0; k < K; k++) {
            float a = phi - 2 * M_PI_F * float(k) / float(K);
            float P = (1 - rho * rho) / ((1 - rho) * (1 - rho) + 2 * rho * (1 - cos(a)));   // no cancellation near the rim
            c += d[p.base + k] * P;
            sum += P;
        }
        out += c / sum;
    }
    float4 cur = copy.read(uint2(pix));
    float4 blended = mix(cur, out, alpha);
    copy.write(float4(blended.rgb, cur.a), uint2(pix));
}
