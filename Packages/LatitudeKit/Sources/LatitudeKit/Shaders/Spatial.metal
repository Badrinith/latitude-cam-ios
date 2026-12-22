#include <metal_stdlib>
using namespace metal;

// The Detail pre-pass, plan 6B. Linear in, linear out; Develop.metal runs after it.
constant float3 luma = float3(0.2290, 0.6917, 0.0793);   // Display P3 luminance weights, as in Develop.metal

struct SpatialParams {   // each tool already clamped on the CPU; a tool at 0 is skipped
    float sharpen, texture, clarity, dehaze, noise, colourNoise;
};

struct WarpParams {   // as WarpParams in SpatialPass.swift
    float3x3 homography;   // output pixels to source pixels, the crop's (plan 6C); read only when project is 1
    float2 fullSize, outOrigin, outStep, srcOrigin, srcScale;   // fullSize: the source's
    float distortion;
    uint project;
};

// The crop, then lens distortion: q = radial(H p). With no crop (project 0) p is already a source position. For each output pixel at full-frame position p, read the source at q, bilinearly, edges clamped. The picture
// need not be the whole frame: srcOrigin and srcScale place the source texture in it. A source the size of the output, with no
// distortion, reads every pixel at its own centre, so the result is that source exactly.
kernel void spatialWarp(texture2d<float, access::sample> src [[texture(0)]],
                        texture2d<float, access::write> out [[texture(1)]],
                        constant WarpParams& w [[buffer(0)]],
                        uint2 gid [[thread_position_in_grid]]) {
    constexpr sampler linearClamp(coord::pixel, filter::linear, address::clamp_to_edge);
    float2 p = w.outOrigin + (float2(gid) + 0.5) * w.outStep;
    if (w.project != 0) { float3 h = w.homography * float3(p, 1.0); p = h.xy / h.z; }
    float2 c = 0.5 * w.fullSize, u = (p - c) / (0.5 * length(w.fullSize));
    float kd = -0.15 * w.distortion, s = 1.0 / (1.0 + max(kd, 0.0));
    float2 q = c + 0.5 * length(w.fullSize) * u * s * (1.0 + kd * dot(u, u));
    out.write(src.sample(linearClamp, (q - w.srcOrigin) * w.srcScale), gid);
}

struct FringeParams {   // as FringeParams in SpatialPass.swift
    float3x3 toLMS, toLab, fromLab, fromLMS;   // as DevelopParams, from OKLab.swift
    float fringe, sigma;   // sigma: the blur's, in texture pixels
};

static float3 labOf(constant FringeParams& f, float3 rgb) {
    float3 lms = f.toLMS * rgb;
    return f.toLab * (sign(lms) * pow(abs(lms), 1.0 / 3.0));
}

// OKLab L alone, for the fringe edge blur.
kernel void spatialLabL(texture2d<float, access::read> src [[texture(0)]],
                        texture2d<float, access::write> out [[texture(1)]],
                        constant FringeParams& f [[buffer(0)]],
                        uint2 gid [[thread_position_in_grid]]) {
    out.write(float4(labOf(f, clamp(src.read(gid).rgb, -65504.0, 65504.0)).x, 0.0, 0.0, 1.0), gid);
}

// Purple and green fringes sit on edges. Where the blurred OKLab L (gf) has a gradient, the chroma of purple and
// green pixels is turned down. Everything else is passed through untouched, negatives included.
kernel void spatialFringe(texture2d<float, access::read> src [[texture(0)]],
                          texture2d<float, access::read> gf [[texture(1)]],
                          texture2d<float, access::write> out [[texture(2)]],
                          constant FringeParams& f [[buffer(0)]],
                          uint2 gid [[thread_position_in_grid]]) {
    float4 px = src.read(gid);
    float3 rgb = clamp(px.rgb, -65504.0, 65504.0);
    float3 lab = labOf(f, rgb);
    float hue = atan2(lab.z, lab.y) * (180.0 / M_PI_F);
    if (hue < 0.0) hue += 360.0;
    // Edge strength: a blurred step of height H has gradient H / (sqrt(2 pi) sigma) at its middle, so this estimates H, in OKLab L. Unlike
    // |L - blur|, it is large on a thin fringe lying between a bright and a dark side.
    int2 size = int2(gf.get_width(), gf.get_height()), g = int2(gid);
    float2 grad = 0.5 * float2(gf.read(uint2(min(g + int2(1, 0), size - 1))).x - gf.read(uint2(max(g - int2(1, 0), 0))).x,
                               gf.read(uint2(min(g + int2(0, 1), size - 1))).x - gf.read(uint2(max(g - int2(0, 1), 0))).x);
    float e = smoothstep(0.1, 0.5, 2.5066283 * f.sigma * length(grad));
    float wPurple = smoothstep(270.0, 285.0, hue) * (1.0 - smoothstep(330.0, 345.0, hue));
    float wGreen = smoothstep(110.0, 125.0, hue) * (1.0 - smoothstep(165.0, 180.0, hue));
    float k = 1.0 - f.fringe * e * max(wPurple, wGreen);
    if (k >= 1.0) { out.write(float4(rgb, px.a), gid); return; }
    float3 c = f.fromLab * float3(lab.x, lab.yz * k);
    out.write(float4(clamp(f.fromLMS * (c * c * c), -65504.0, 65504.0), px.a), gid);
}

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

// Glow (plan 6D): the part of the picture that will be bright after exposure and push, for the glow's blur. Glow is light, so
// it is never negative. `gain` is 2^(exposure + push), clamped on the CPU.
kernel void spatialBright(texture2d<float, access::read> src [[texture(0)]],
                          texture2d<float, access::write> out [[texture(1)]],
                          constant float& gain [[buffer(0)]],
                          uint2 gid [[thread_position_in_grid]]) {
    float3 rgb = clamp(src.read(gid).rgb, 0.0, 65504.0);
    out.write(float4(rgb * smoothstep(0.6, 1.6, dot(rgb, luma) * gain), 1.0), gid);
}

struct LensParams {   // as LensParams in SpatialPass.swift
    float3x3 toSource;             // output pixels to source pixels
    float2 outOrigin, outStep, sourceSize;
    float radius, focus;           // radius: the widest blur, in texture pixels; focus: the depth kept sharp
};

// Lens blur, first half: how far out of focus each pixel is, in alpha, and its light weighted by that. A sharp pixel weighs
// nothing, so its colour never spreads into the blur behind it.
// shortcut: the depth is read at the crop's homography, like a mask's matte, and does not follow the Distortion slider; upgrade with theirs.
kernel void spatialDefocus(texture2d<float, access::read> src [[texture(0)]],
                           texture2d<float, access::sample> depth [[texture(1)]],
                           texture2d<float, access::write> out [[texture(2)]],
                           constant LensParams& l [[buffer(0)]],
                           uint2 gid [[thread_position_in_grid]]) {
    constexpr sampler s(coord::normalized, filter::linear, address::clamp_to_edge);
    float3 h = l.toSource * float3(l.outOrigin + (float2(gid) + 0.5) * l.outStep, 1.0);
    float c = smoothstep(0.05, 0.6, abs(depth.sample(s, h.xy / h.z / l.sourceSize).r - l.focus));
    out.write(float4(clamp(src.read(gid).rgb, 0.0, 64.0) * c, c), gid);
}

// Second half: an even disc, as an open lens draws one, over the softened first half.
kernel void spatialLens(texture2d<float, access::read> src [[texture(0)]],
                        texture2d<float, access::read> sharp [[texture(1)]],
                        texture2d<float, access::sample> soft [[texture(2)]],
                        texture2d<float, access::write> out [[texture(3)]],
                        constant LensParams& l [[buffer(0)]],
                        uint2 gid [[thread_position_in_grid]]) {
    constexpr sampler s(coord::pixel, filter::linear, address::clamp_to_edge);
    float4 px = src.read(gid);
    float c = sharp.read(gid).a;
    if (c <= 0.0) { out.write(px, gid); return; }
    float4 sum = 0.0;
    for (int i = 0; i < 64; i++) {
        float r = sqrt((float(i) + 0.5) / 64.0) * l.radius * c, a = float(i) * 2.39996323;
        sum += soft.sample(s, float2(gid) + 0.5 + r * float2(cos(a), sin(a)));
    }
    out.write(float4(mix(px.rgb, sum.rgb / max(sum.a, 1e-4), smoothstep(0.0, 0.2, c)), px.a), gid);
}

// The picture plus the blurred bright part times `tint`: white for the glow, red for a stock's halation. Everything else, negatives included, passes through as the other steps leave it.
kernel void spatialGlow(texture2d<float, access::read> src [[texture(0)]],
                        texture2d<float, access::read> blurred [[texture(1)]],
                        texture2d<float, access::write> out [[texture(2)]],
                        constant float3& tint [[buffer(0)]],
                        uint2 gid [[thread_position_in_grid]]) {
    float4 px = src.read(gid);
    float3 rgb = clamp(px.rgb, -65504.0, 65504.0);
    out.write(float4(clamp(rgb + tint * blurred.read(gid).rgb, -65504.0, 65504.0), px.a), gid);
}
