#include <metal_stdlib>
using namespace metal;

// Must match DevelopParams in RenderGraph.swift.
struct DevelopParams {
    float3x3 whiteBalance; // stage 3, linear Display P3 in and out; exactly the identity at the as-shot white
    float4 gains;          // film colour balance, already mixed by strength
    float2 origin;         // this image's top-left in full-frame pixels
    float2 step;           // full-frame pixels per target pixel
    float exposure;        // linear gain
    float contrast;        // already mixed by strength
    float white;           // shoulder white point, scene linear
    float grainAmount;     // grain * 0.08, peak to peak in display units
    float grainFrequency;  // grain cells across the frame's long edge
    float longEdge;        // the frame's long edge in full-frame pixels
    uint seed;             // grain seed: one per photograph, the same for every tile of it
    // Stage 5 tools, each clamped to -1...1 on the CPU. (Whites moves `white`.)
    float toneContrast;
    float highlights;
    float shadows;
    float blacks;
    float saturation;
    float vibrance;
    uint curveOn;          // 0 skips the curve stage, so no bit changes
    // Film, plan 3B, each already mixed by strength. Each is skipped at its identity, so Neutral stays bit-exact.
    float filmSaturation;  // around luminance, 1 = none
    float fade;            // 0...1, stock and recipe together
    float pivot;           // the film contrast's pivot: mid grey moved by push, so a push brightens mid grey like exposure
    float4 mono;           // rgb: tint for black and white; w: its weight, 0 = colour
    float4 shadowTint;     // already times 0.4
    float4 highlightTint;  // already times 0.4
    // Mixer and Grade, plan 6A. OKLab on linear Display P3; each stage is skipped at its identity so Neutral stays bit-exact.
    float3x3 toLMS;        // linear P3 to LMS
    float3x3 toLab;        // cube-rooted LMS to OKLab
    float3x3 fromLab;
    float3x3 fromLMS;
    uint mixerOn;
    uint gradeOn;
    float gradeBalance;    // -1...1
    float4 gradeShadows;   // OKLab a, b offset in xy
    float4 gradeMidtones;
    float4 gradeHighlights;
    // Optics, plan 6B.
    float2 fullSize;       // the frame's width and height in full-size pixels
    float vignette;        // -1...1, clamped; 0 skips the stage
    float vignetteMid;     // 0...1, clamped
};

static float3 cbrtSigned(float3 v) { return sign(v) * pow(abs(v), 1.0 / 3.0); }
static float3 toOKLab(constant DevelopParams& p, float3 rgb) { return p.toLab * cbrtSigned(p.toLMS * rgb); }
static float3 fromOKLab(constant DevelopParams& p, float3 lab) {
    float3 c = p.fromLab * lab;
    return min(max(p.fromLMS * (c * c * c), 0.0), 65504.0);
}

static float srgbEncode(float x) {
    // 1.055 * x^(1/2.4) - 0.055, written so x = 1 gives exactly 1 (the half-float write rounds toward zero).
    return x <= 0.0031308 ? 12.92 * x : 1.0 + 1.055 * (pow(x, 1.0 / 2.4) - 1.0);
}

// Integer hash of a lattice point and the seed to -0.5...0.5 (grainAmount is peak to peak); a pure function of
// position and seed, so renders repeat exactly and each photograph gets its own grain field.
static float lattice(int2 p, uint seed) {
    uint h = uint(p.x) * 0x8da6b343u ^ uint(p.y) * 0xd8163841u ^ seed * 0x9e3779b9u;
    h ^= h >> 16; h *= 0x7feb352du; h ^= h >> 15; h *= 0x846ca68bu; h ^= h >> 16;
    return float(h) / 4294967295.0 - 0.5;
}

// Smooth value noise: lattice values blended with a quintic, so a downsampled big render matches a small one.
static float valueNoise(float2 p, uint seed) {
    float2 i = floor(p), f = p - i;
    float2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    int2 c = int2(i);
    float a = lattice(c, seed), b = lattice(c + int2(1, 0), seed), d = lattice(c + int2(0, 1), seed), e = lattice(c + int2(1, 1), seed);
    return mix(mix(a, b, u.x), mix(d, e, u.x), u.y);
}

kernel void develop(texture2d<float, access::sample> source [[texture(0)]],
                    texture2d<float, access::write> target [[texture(1)]],
                    constant DevelopParams& p [[buffer(0)]],
                    constant float4* curve [[buffer(1)]],
                    constant float4* bands [[buffer(2)]],   // mixer: x centre in radians; y, z, w hue, saturation, brightness shifts
                    uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= target.get_width() || gid.y >= target.get_height()) return;
    // Same size: read the pixel itself, so the result is exact. Otherwise sample smoothly at the target pixel's centre.
    constexpr sampler smooth(coord::normalized, filter::linear, address::clamp_to_edge);
    uint2 size = uint2(target.get_width(), target.get_height());
    float4 px = all(size == uint2(source.get_width(), source.get_height()))
        ? source.read(gid)
        : source.sample(smooth, (float2(gid) + 0.5) / float2(size));

    // Stages in the order of spec section 8. Stages 1 and 2 (RAW to linear colour in the working space) are the decoder's work.
    const float3 luma = float3(0.2290, 0.6917, 0.0793);   // Display P3 luminance weights

    // Stage 3. White balance, a chromatic adaptation from the as-shot white. Infinite light is capped first: inf * 0 is NaN.
    float3 rgb = p.whiteBalance * clamp(px.rgb, -65504.0, 65504.0);

    // Stage 4a. Exposure.
    rgb *= p.exposure;

    // Optics: vignette, in stops by distance from the frame's centre (0 at the centre, 1 at a corner). Skipped at 0.
    float2 framePos = p.origin + (float2(gid) + 0.5) * p.step;
    if (p.vignette != 0.0) {
        float r = length(framePos - 0.5 * p.fullSize) / (0.5 * length(p.fullSize));
        float w = smoothstep(0.9 * p.vignetteMid, 1.0, r);
        rgb *= exp2(1.5 * p.vignette * w);
    }

    // Stage 4b. Film: colour balance, then a power curve pivoting on mid grey. Negative light has no curve, so floor it.
    // (Halation in linear light and the separate print stage of section 9 belong here too, when they come.)
    // The scene's colour before the film's balance and saturation: on black and white the Mixer reads its bands from it.
    float3 scene = min(max(rgb, 0.0), 65504.0);
    rgb = max(rgb * p.gains.rgb, 0.0);
    rgb = p.pivot * pow(rgb / p.pivot, p.contrast);

    // Cap at the largest finite half so a blown pixel goes white and stage 5 never sees infinity.
    rgb = min(max(rgb, 0.0), 65504.0);
    // Film saturation around luminance, after the cap so infinity never meets itself.
    if (p.filmSaturation != 1.0) {
        float y = dot(rgb, luma), fs = p.filmSaturation;
        // A boost eases off as a colour nears pure, so strong reds and yellows keep their shading instead of clipping flat.
        if (fs > 1.0) {
            float mx = max3(rgb.r, rgb.g, rgb.b), chroma = (mx - min3(rgb.r, rgb.g, rgb.b)) / max(mx, 1e-6);
            fs = 1.0 + (fs - 1.0) * (1.0 - chroma * chroma);
        }
        rgb = max(y + (rgb - y) * fs, 0.0);
    }

    // Stage 5, Light: global per-pixel tone moves in stops, by the pixel's distance from mid grey in stops.
    float s = log2(max(dot(rgb, luma), 1e-6) / 0.18);
    float stops = 1.5 * p.shadows * (1.0 - smoothstep(-4.0, 0.0, s)) + 1.5 * p.highlights * smoothstep(0.0, 3.0, s)
                + 0.5 * p.toneContrast * s;
    float lift = exp2(stops);
    rgb *= lift;
    scene *= lift;

    // Stage 5, Colour: saturation and vibrance in linear light around luminance. Skipped at zero so the result stays exact.
    if (p.saturation != 0.0 || p.vibrance != 0.0) {
        float y = dot(rgb, luma), mx = max3(rgb.r, rgb.g, rgb.b);
        float chroma = (mx - min3(rgb.r, rgb.g, rgb.b)) / max(mx, 1e-6);
        rgb = max(y + (rgb - y) * (1.0 + p.saturation) * (1.0 + p.vibrance * (1.0 - chroma)), 0.0);
    }
    rgb = min(rgb, 65504.0);

    // Mixer: OKLCH, each of eight bands moves hue, chroma and lightness. The weight is a smoothstep between the two
    // nearest band centres round the circle, and fades out towards grey where hue means nothing.
    if (p.mixerOn != 0) {
        float3 lab = toOKLab(p, rgb);
        float C = length(lab.yz), h = atan2(lab.z, lab.y);
        // Black and white: the film has already greyed the pixel, so the bands and the grey guard read the scene's colour
        // from before the film, by the stock's weight. The shifts still act on the pixel itself: on a grey pixel
        // only brightness moves it, which makes the Mixer a black-and-white colour filter. Colour stocks (w = 0) are as before.
        float2 ab = p.mono.w != 0.0 ? mix(lab.yz, toOKLab(p, scene).yz, p.mono.w) : lab.yz;
        float hb = atan2(ab.y, ab.x);
        float c0 = bands[0].x, hh = hb < c0 ? hb + 2.0 * M_PI_F : hb;   // c0 is the lowest centre
        float3 shift = 0.0;
        for (uint i = 0; i < 8; i++) {
            float lo = bands[i].x, hi = i == 7 ? c0 + 2.0 * M_PI_F : bands[i + 1].x;
            if (hh >= lo && hh < hi) {
                float w = smoothstep(0.0, 1.0, (hh - lo) / (hi - lo));
                shift = (1.0 - w) * bands[i].yzw + w * bands[(i + 1) & 7].yzw;
            }
        }
        float g = smoothstep(0.0, 0.04, length(ab));
        h += g * shift.x * (30.0 * M_PI_F / 180.0);
        C *= max(0.0, 1.0 + g * shift.y);
        lab = float3(lab.x * exp2(g * shift.z * 0.5), C * cos(h), C * sin(h));
        rgb = fromOKLab(p, lab);
    }

    // Black and white: after the Mixer so the stock stays grey, and before the Grade so the grade can tone it.
    if (p.mono.w != 0.0) rgb += (dot(rgb, luma) * p.mono.rgb - rgb) * p.mono.w;

    // Grade: a colour wheel each for shadows, mid tones and highlights, as an OKLab a/b offset; balance moves the split.
    if (p.gradeOn != 0) {
        float gs = log2(max(dot(rgb, luma), 1e-6) / 0.18) + 2.0 * p.gradeBalance;   // + balance: more of the picture counts as highlights
        float wS = 1.0 - smoothstep(-4.0, 0.0, gs), wH = smoothstep(0.0, 3.0, gs), wM = max(0.0, 1.0 - wS - wH);
        float3 lab = toOKLab(p, rgb);
        lab.yz += wS * p.gradeShadows.xy + wM * p.gradeMidtones.xy + wH * p.gradeHighlights.xy;
        rgb = fromOKLab(p, lab);
    }

    // Stage 6. SDR display transform: a log-logistic S-curve, x^c / (x^c + k), scaled so the shoulder's white point lands on
    //    exactly 1 and k solved so mid grey stays mid grey. c > 1 gives a toe that sets real blacks and a slope above one
    //    through the mid tones; the old Reinhard shoulder (slope below one, no toe) left pictures grey and foggy.
    const float c = 1.5;
    float a = pow(0.18, c), b = pow(p.white, c);
    float k = 0.82 * a * b / (0.18 * b - a);
    float3 xc = pow(rgb, c);
    float3 d = xc / (xc + k) * ((b + k) / b);
    d = clamp(d, 0.0, 1.0);
    // Print stage on display values: shadow and highlight tints, then a fade that lifts black and lowers white.
    if (any(p.shadowTint.rgb != 0.0) || any(p.highlightTint.rgb != 0.0)) {
        float l = dot(d, luma);
        d = clamp(d + p.shadowTint.rgb * (1.0 - l) * (1.0 - l) + p.highlightTint.rgb * l * l, 0.0, 1.0);
    }
    if (p.fade != 0.0) d = d * (1.0 - 0.16 * p.fade) + 0.08 * p.fade;
    // Blacks: lift black to b, or press the toe down by b, keeping white at 1.
    float bl = 0.04 * p.blacks;
    d = bl >= 0.0 ? bl + d * (1.0 - bl) : saturate((d + bl) / (1.0 + bl));
    float3 encoded = float3(srgbEncode(d.r), srgbEncode(d.g), srgbEncode(d.b));

    // Curve: five-point tone curve on display values, all-channel first (already in the table), read with linear interpolation.
    if (p.curveOn != 0) {
        float3 pos = saturate(encoded) * 255.0;
        float3 lo = floor(pos), f = pos - lo;
        uint3 i0 = uint3(lo), i1 = min(i0 + 1, 255u);
        encoded = float3(mix(curve[i0.r].r, curve[i1.r].r, f.r),
                         mix(curve[i0.g].g, curve[i1.g].g, f.g),
                         mix(curve[i0.b].b, curve[i1.b].b, f.b));
    }

    // Stage 7. Grain, sized against the frame's long edge (square cells, same per sensor pixel upright or turned),
    //    strongest in the mid tones.
    float weight = 1.0 - abs(2.0 * dot(encoded, luma) - 1.0) * 0.6;
    encoded += valueNoise(framePos / p.longEdge * p.grainFrequency, p.seed) * p.grainAmount * weight;

    target.write(float4(saturate(encoded), px.a), gid);
}
