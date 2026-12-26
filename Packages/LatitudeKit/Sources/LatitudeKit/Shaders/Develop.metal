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
    float2 fullSize;       // the frame's width and height in full-size pixels (since 6D the vignette reads `picture`)
    float vignette;        // -1...1, clamped; 0 skips the stage
    float vignetteMid;     // 0...1, clamped
    // Effects, plan 6D. Each clamped on the CPU and skipped at 0 / none / off, so Neutral stays bit-exact.
    float4 picture;        // the picture in frame pixels: origin xy, size zw (the crop window in the editor, else the whole frame)
    float leak;            // 0...1
    float dust;            // 0...1
    uint border;           // 0 none, 1 black, 2 white
    int4 stamp;            // day, month, two-digit year, on
    // Masks, plan 7A.
    float3x3 toSource;     // frame pixels to source pixels: the crop's homography, else the identity
    float2 sourceSize;     // the upright source's full size, which a brush is normalised to
    uint maskCount;        // at most 8
    int showMask;          // the mask tinted red, -1 for none
    float hdrStops;        // > 0: alpha carries the HDR gain, up to 2^hdrStops (HDRGain.headroomStops); 0: the source's alpha
    uint screen;           // 1: write srgbDecode(encoded) * gain with alpha 1 (Display.screen)
    // Film model, plan 9B. 0 takes stage 4b's gains and power curve exactly as before.
    uint modelOn;
    float modelStrength;   // 0...1, the film's strength
    float3x3 S;            // sensitivity: layer exposure from linear P3
    float3x3 C;            // dye: the density each dye layer prints from the three layers
    float gamma;           // the green curve's slope at mid grey, >= 0.1 for a valid model
    uint huesOn;           // 1: the film moves each hue on its own (filmBands). 0 skips it, so no bit changes.
    float brightness;      // the mid tones, -1...1
    float grainRoughness;  // 0...1, 0 skips it
    float lutStrength;     // 0...1, 0 skips the film's LUT
};

// The tone tools a mask can move. Must match LocalTone in RenderGraph.swift.
struct LocalTone {
    float3x3 whiteBalance;
    float exposure, white, toneContrast, highlights, shadows, blacks, saturation, vibrance;
    uint curveOn;
    float brightness;
};

// Must match MaskParams in RenderGraph.swift. kind: 0 brightness, 1 colour, 2 brush, 3 subject, 4 depth, 5 gradient, 6 oval. hue and range in radians.
struct MaskParams {
    LocalTone tone;
    uint kind, invert, apply;
    float amount, low, high, feather, hue, range;
    float4 shape;          // as Mask.shape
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

static float srgbDecode(float y) {
    return y <= 12.92 * 0.0031308 ? y / 12.92 : pow((y - 1.0) / 1.055 + 1.0, 2.4);   // srgbEncode's inverse, 1 maps to exactly 1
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

// Distance from q to the segment a-b.
static float segment(float2 q, float2 a, float2 b) {
    float2 pa = q - a, ba = b - a;
    return length(pa - ba * saturate(dot(pa, ba) / dot(ba, ba)));
}

// Distance from q to a seven-segment digit `w` wide, `h` high, stroke `s`, segments a...g in bits 0...6. Negative inside.
static float sevenSegment(float2 q, uint mask, float w, float h, float s) {
    float r = 0.5 * s, x0 = r, x1 = w - r, y0 = r, y1 = 0.5 * h, y2 = h - r, d = 1e9;
    if (mask & 1u)  d = min(d, segment(q, float2(x0, y0), float2(x1, y0)));
    if (mask & 2u)  d = min(d, segment(q, float2(x1, y0), float2(x1, y1)));
    if (mask & 4u)  d = min(d, segment(q, float2(x1, y1), float2(x1, y2)));
    if (mask & 8u)  d = min(d, segment(q, float2(x0, y2), float2(x1, y2)));
    if (mask & 16u) d = min(d, segment(q, float2(x0, y1), float2(x0, y2)));
    if (mask & 32u) d = min(d, segment(q, float2(x0, y0), float2(x0, y1)));
    if (mask & 64u) d = min(d, segment(q, float2(x0, y1), float2(x1, y1)));
    return d - r;
}

// Distance from q (text pixels, origin top-left) to the stamp `DD MM 'YY` with digits `h` high, 5.72 h wide.
static float stampText(float2 q, int4 date, float h) {
    constexpr uint masks[10] = { 0x3F, 0x06, 0x5B, 0x4F, 0x66, 0x6D, 0x7D, 0x07, 0x7F, 0x6F };
    float w = 0.55 * h, gap = 0.25 * h, s = 0.12 * h, space = 0.4 * h;
    int digits[6] = { date.x / 10, date.x % 10, date.y / 10, date.y % 10, date.z / 10, date.z % 10 };
    float x = 0.0, d = 1e9;
    for (int i = 0; i < 6; i++) {
        if (i == 2) x += space;
        if (i == 4) {                                      // the apostrophe before the year
            x += space;
            d = min(d, segment(q, float2(x + 0.5 * s, 0.5 * s), float2(x + 0.5 * s, 0.3 * h)) - 0.5 * s);
            x += s + gap;
        }
        d = min(d, sevenSegment(q - float2(x, 0.0), masks[clamp(digits[i], 0, 9)], w, h, s));
        x += w + (i == 5 ? 0.0 : gap);
    }
    return d;
}

constant float HOLD = 0.7;                               // how much of a bright colour's hue is kept; must match DisplayCurve.metal
constant float3 luma = float3(0.2290, 0.6917, 0.0793);   // Display P3 luminance weights

// Same size: read the pixel itself, so the result is exact. Otherwise sample smoothly at the target pixel's centre.
static float4 fetch(texture2d<float, access::sample> t, uint2 gid, uint2 size) {
    constexpr sampler smooth(coord::normalized, filter::linear, address::clamp_to_edge);
    return all(size == uint2(t.get_width(), t.get_height())) ? t.read(gid) : t.sample(smooth, (float2(gid) + 0.5) / float2(size));
}

// A layer's density at log exposure l: the 256-entry curve over l in [-3, 2], linearly interpolated, clamped at the ends.
static float density(constant float* film, uint layer, float l) {
    float x = saturate((l + 3.0) / 5.0) * 255.0;
    uint i = min(uint(x), 254u);
    return mix(film[layer * 256 + i], film[layer * 256 + i + 1], x - float(i));
}

// The film model, a copy of FilmModel.apply: exposure through S, density off the curves, dyes through C, printed as a positive
// (density rises with exposure) at contrast 1 round mid grey, which stays 0.18. The render path assumes a valid model: only FilmModels.shipped, which are validated, are ever attached.
static float3 filmModel(constant DevelopParams& p, constant float* film, float3 rgb) {
    float3 l = log10(max(p.S * rgb, 1e-6) / 0.18);
    float3 d = p.C * float3(density(film, 0, l.x), density(film, 1, l.y), density(film, 2, l.z));
    float3 g = p.C * float3(density(film, 0, 0.0), density(film, 1, 0.0), density(film, 2, 0.0));
    return mix(rgb, 0.18 * exp10((d - g) / p.gamma), p.modelStrength);
}

// Hue, chroma and lightness shifts for a hue in radians from eight bands (x: centre, ascending): a smoothstep between the two
// nearest band centres round the circle.
static float3 bandShift(constant float4* bands, float hue) {
    float c0 = bands[0].x, h = hue < c0 ? hue + 2.0 * M_PI_F : hue;   // c0 is the lowest centre
    for (uint i = 0; i < 8; i++) {
        float lo = bands[i].x, hi = i == 7 ? c0 + 2.0 * M_PI_F : bands[i + 1].x;
        if (h >= lo && h < hi) return mix(bands[i].yzw, bands[(i + 1) & 7].yzw, smoothstep(0.0, 1.0, (h - lo) / (hi - lo)));
    }
    return 0.0;
}

// One development of a pixel, stage 3 to the Curve: the base with its own tone, and each mask's variant with the mask's.
static float3 developCore(float4 px, constant DevelopParams& p, LocalTone tone, constant float4* curve, constant float4* bands,
                          constant float4* filmBands, constant float* film, texture3d<float, access::sample> lut, float2 framePos, thread float& gain) {
    // Stages in the order of spec section 8. Stages 1 and 2 (RAW to linear colour in the working space) are the decoder's work.

    // Stage 3. White balance, a chromatic adaptation from the as-shot white. Infinite light is capped first: inf * 0 is NaN.
    float3 rgb = tone.whiteBalance * clamp(px.rgb, -65504.0, 65504.0);

    // Stage 4a. Exposure.
    rgb *= tone.exposure;

    // Optics: vignette, in stops by distance from the frame's centre (0 at the centre, 1 at a corner). Skipped at 0.
    if (p.vignette != 0.0) {
        float r = length(framePos - (p.picture.xy + 0.5 * p.picture.zw)) / (0.5 * length(p.picture.zw));
        float w = smoothstep(0.9 * p.vignetteMid, 1.0, r);
        rgb *= exp2(1.5 * p.vignette * w);
    }

    // Stage 4b. Film: colour balance, then a power curve pivoting on mid grey. Negative light has no curve, so floor it.
    // (Halation in linear light and the separate print stage of section 9 belong here too, when they come.)
    // The scene's colour before the film's balance and saturation: on black and white the Mixer reads its bands from it.
    float3 scene = min(max(rgb, 0.0), 65504.0);
    if (p.modelOn != 0) {
        // A modelled stock: its own curves and dyes replace the balance, the power curve and the film saturation. Push is
        // already in the exposure, so it shifts the light the model sees. The model reads the capped light: inf * 0 is NaN.
        rgb = filmModel(p, film, scene);
    } else {
        rgb = scene * p.gains.rgb;   // the capped light: inf * 0 is NaN
        rgb = p.pivot * pow(rgb / p.pivot, p.contrast);
    }

    // Cap at the largest finite half so a blown pixel goes white and stage 5 never sees infinity.
    rgb = min(max(rgb, 0.0), 65504.0);
    // Film saturation around luminance, after the cap so infinity never meets itself.
    if (p.modelOn == 0 && p.filmSaturation != 1.0) {
        float y = dot(rgb, luma), fs = p.filmSaturation;
        // A boost eases off as a colour nears pure, so strong reds and yellows keep their shading instead of clipping flat.
        if (fs > 1.0) {
            float mx = max3(rgb.r, rgb.g, rgb.b), chroma = (mx - min3(rgb.r, rgb.g, rgb.b)) / max(mx, 1e-6);
            fs = 1.0 + (fs - 1.0) * (1.0 - chroma * chroma);
        }
        rgb = max(y + (rgb - y) * fs, 0.0);
    }

    // The film's own hues, a copy of FilmStock.turned: each hue turns, deepens and darkens by itself.
    // The stronger the colour the more it darkens, as dye does, so a sky that passes through grey shows no band.
    if (p.huesOn != 0) {
        float3 lab = toOKLab(p, rgb);
        float C = length(lab.yz), h = atan2(lab.z, lab.y);
        float3 shift = bandShift(filmBands, h);
        float depth = smoothstep(0.0, 0.18, C);
        h += shift.x; C *= 1.0 + shift.y;
        rgb = fromOKLab(p, float3(lab.x * (1.0 + shift.z * depth), C * cos(h), C * sin(h)));
    }

    // Stage 5, Light: global per-pixel tone moves in stops, by the pixel's distance from mid grey in stops.
    float s = log2(max(dot(rgb, luma), 1e-6) / 0.18);
    float stops = 1.5 * tone.shadows * (1.0 - smoothstep(-4.0, 0.0, s)) + 1.5 * tone.highlights * smoothstep(0.0, 3.0, s)
                + 0.5 * tone.toneContrast * s;
    // Brightness: the mid tones alone, nothing at black or white.
    if (tone.brightness != 0.0) stops += 0.9 * tone.brightness * smoothstep(-5.0, -0.5, s) * (1.0 - smoothstep(0.0, 3.5, s));
    float lift = exp2(stops);
    rgb *= lift;
    scene *= lift;

    // Stage 5, Colour: saturation and vibrance in linear light around luminance. Skipped at zero so the result stays exact.
    if (tone.saturation != 0.0 || tone.vibrance != 0.0) {
        float y = dot(rgb, luma), mx = max3(rgb.r, rgb.g, rgb.b);
        float chroma = (mx - min3(rgb.r, rgb.g, rgb.b)) / max(mx, 1e-6);
        rgb = max(y + (rgb - y) * (1.0 + tone.saturation) * (1.0 + tone.vibrance * (1.0 - chroma)), 0.0);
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
        float3 shift = bandShift(bands, hb);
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
        float gl = wS * p.gradeShadows.z + wM * p.gradeMidtones.z + wH * p.gradeHighlights.z;
        if (gl != 0.0) lab.x *= exp2(gl);
        rgb = fromOKLab(p, lab);
    }

    // The HDR gain, a copy of HDRGain.gain: 1 up to a stop over grey, rising to 2^hdrStops a stop past this tone's white point.
    gain = 1.0;
    if (p.hdrStops > 0.0) {
        float gs = log2(max(dot(rgb, luma), 1e-6) / 0.18), sw = log2(tone.white / 0.18);
        gain = exp2(p.hdrStops * smoothstep(1.0, sw + 1.0, gs));
    }

    // Stage 6. SDR display transform: a log-logistic S-curve, x^c / (x^c + k), scaled so the shoulder's white point lands on
    //    exactly 1 and k solved so mid grey stays mid grey. c > 1 gives a toe that sets real blacks and a slope above one
    //    through the mid tones; the old Reinhard shoulder (slope below one, no toe) left pictures grey and foggy.
    const float c = 1.5;
    float a = pow(0.18, c), b = pow(tone.white, c);
    float k = 0.82 * a * b / (0.18 * b - a);
    float3 xc = pow(rgb, c);
    float3 d = xc / (xc + k) * ((b + k) / b);
    d = clamp(d, 0.0, 1.0);
    // The curve runs on each channel, so on its own it turns bright oranges and skin yellow and bright skies cyan. The middle
    // channel goes most of the way back to where the scene had it between the other two, which holds the hue. Shadows keep
    // the curve's own warmth, and greys are untouched.
    float hi = max3(rgb.r, rgb.g, rgb.b), lo = min3(rgb.r, rgb.g, rgb.b);
    if (hi > lo) {
        float top = max3(d.r, d.g, d.b), low = min3(d.r, d.g, d.b);
        d = mix(d, low + (rgb - lo) / (hi - lo) * (top - low), HOLD * smoothstep(0.1, 0.5, top));
    }
    // Print stage on display values: shadow and highlight tints, then a fade that lifts black and lowers white.
    if (any(p.shadowTint.rgb != 0.0) || any(p.highlightTint.rgb != 0.0)) {
        float l = dot(d, luma);
        d = clamp(d + p.shadowTint.rgb * (1.0 - l) * (1.0 - l) + p.highlightTint.rgb * l * l, 0.0, 1.0);
    }
    if (p.fade != 0.0) d = d * (1.0 - 0.16 * p.fade) + 0.08 * p.fade;
    // Blacks: lift black to b, or press the toe down by b, keeping white at 1.
    float bl = 0.04 * tone.blacks;
    d = bl >= 0.0 ? bl + d * (1.0 - bl) : saturate((d + bl) / (1.0 + bl));

    // Effects follow the picture: in the editor that is the crop window, and the dimmed canvas outside it gets none.
    // Sizes are fractions of the picture's long edge L or short edge S, anti-aliased over the pixel's footprint.
    float2 inPic = framePos - p.picture.xy, u = inPic / p.picture.zw;
    bool picture = all(u >= 0.0) && all(u <= 1.0);
    float L = max(p.picture.z, p.picture.w), S = min(p.picture.z, p.picture.w), foot = max(p.step.x, p.step.y);
    // Light leak: warm light screened in from the right edge, its strength along the edge set by the photo's seed.
    if (picture && p.leak != 0.0) {
        float dx = p.picture.z - inPic.x;
        float i = p.leak * exp(-dx / (0.18 * S)) * (0.6 + 0.8 * valueNoise(float2(3.0 * u.y, 7.0), p.seed ^ 0x6c65616bu));
        d = 1.0 - (1.0 - d) * (1.0 - float3(1.0, 0.45, 0.15) * i);
    }
    // Dust and scratches: specks on a seeded grid and up to four scratches along the long edge. They only ever lighten.
    if (picture && p.dust != 0.0) {
        uint dustSeed = p.seed ^ 0x64757374u, scratchSeed = p.seed ^ 0x73637261u;
        float cell = L / 24.0, cover = 0.0;
        int2 home = int2(floor(inPic / cell));
        for (int j = -1; j <= 1; j++) { for (int k = -1; k <= 1; k++) {
            int2 c = home + int2(k, j);
            if (lattice(c, dustSeed) + 0.5 >= 0.5 * p.dust) continue;
            float2 centre = (float2(c) + 0.5 + float2(lattice(c, dustSeed + 1u), lattice(c, dustSeed + 2u))) * cell;
            float r = (0.0008 + 0.0022 * (lattice(c, dustSeed + 3u) + 0.5)) * L;
            // A speck smaller than the footprint covers the pixel by its area, not by a whole footprint.
            float small = min(1.0, 2.0 * r / foot);
            cover = max(cover, saturate((r - length(inPic - centre)) / foot + 0.5) * small * small);
        } }
        bool wide = p.picture.z >= p.picture.w;
        float along = wide ? inPic.x : inPic.y, across = wide ? inPic.y : inPic.x, halfWidth = 0.0002 * L, thin = min(1.0, 0.0004 * L / foot);
        int scratches = int(round(4.0 * p.dust));
        for (int k = 0; k < scratches; k++) {
            float at = (0.1 + 0.8 * (lattice(int2(k, 0), scratchSeed) + 0.5)) * S
                     + 2.0 * valueNoise(float2(along / (0.05 * L), float(k) * 17.0), scratchSeed) * 0.002 * L;
            cover = max(cover, saturate((halfWidth - abs(across - at)) / foot + 0.5) * thin);   // a scratch under a pixel wide, by its width
        }
        d = max(d, mix(d, 0.9, 0.8 * cover));
    }
    float3 encoded = float3(srgbEncode(d.r), srgbEncode(d.g), srgbEncode(d.b));

    // The film's LUT, on display values. shortcut: read with Display P3 values though most are made for sRGB, whose primaries are a little
    // less strong, so very vivid colours turn slightly further than the maker saw; convert round the read if that ever shows.
    if (p.lutStrength > 0.0) {
        constexpr sampler steps(coord::normalized, filter::linear, address::clamp_to_edge);
        float n = float(lut.get_width());
        encoded = mix(encoded, lut.sample(steps, (saturate(encoded) * (n - 1.0) + 0.5) / n).rgb, p.lutStrength);
    }

    // Curve: five-point tone curve on display values, all-channel first (already in the table), read with linear interpolation.
    if (tone.curveOn != 0) {
        float3 pos = saturate(encoded) * 255.0;
        float3 lo = floor(pos), f = pos - lo;
        uint3 i0 = uint3(lo), i1 = min(i0 + 1, 255u);
        encoded = float3(mix(curve[i0.r].r, curve[i1.r].r, f.r),
                         mix(curve[i0.g].g, curve[i1.g].g, f.g),
                         mix(curve[i0.b].b, curve[i1.b].b, f.b));
    }
    return encoded;
}

// How much a mask selects this pixel, 0...1, before its amount: measured on the base's display values, never another mask's.
static float maskSelection(constant MaskParams& m, float3 base, texture2d<float, access::sample> brush, constant DevelopParams& p,
                           float2 framePos) {
    float w;
    if (m.kind >= 5) {                                   // a shape on the uncropped source, like a stroke
        float3 h = p.toSource * float3(framePos, 1.0);
        float2 q = h.xy / h.z;
        if (m.kind == 5) {                               // measured in pixels, so the gradient runs square to its line
            float2 a = m.shape.xy * p.sourceSize, d = m.shape.zw * p.sourceSize - a;
            w = 1.0 - smoothstep(0.0, 1.0, dot(q - a, d) / max(dot(d, d), 1.0));
        } else {
            w = 1.0 - smoothstep(1.0 - max(m.feather, 0.01), 1.0, length((q / p.sourceSize - m.shape.xy) / m.shape.zw));
        }
    } else if (m.kind == 1) {
        float3 lin = select(pow((base + 0.055) / 1.055, 2.4), base / 12.92, base <= 0.04045);   // the inverse of srgbEncode
        float3 lab = toOKLab(p, lin);
        float d = fmod(abs(atan2(lab.z, lab.y) - m.hue), 2.0 * M_PI_F);
        d = min(d, 2.0 * M_PI_F - d);
        w = (1.0 - smoothstep(m.range * (1.0 - max(m.feather, 0.01)), m.range, d)) * smoothstep(0.0, 0.04, length(lab.yz));
    } else {
        float v;
        if (m.kind == 0) v = dot(base, luma);
        else {
            // A stroke or a matte sits on the uncropped source: the pixel's source position, normalised. Outside the source it reads 0.
            // shortcut: mattes, like brush strokes, are read at the crop homography and do not follow the Distortion slider or lens
            // correction being off, so a subject or depth edge can sit a little off with Distortion moved; upgrade by warping the
            // matte lookup like the pre-pass's warp(H(p)).
            constexpr sampler s(coord::normalized, filter::linear, address::clamp_to_zero);
            float3 q = p.toSource * float3(framePos, 1.0);
            v = brush.sample(s, q.xy / q.z / p.sourceSize).r;
        }
        if (m.kind == 2 || m.kind == 3) w = v;          // a brush's or the subject's coverage
        else {                                           // brightness of the base, or the depth matte: the band low...high
            float f = max(0.5 * m.feather, 0.001);
            w = smoothstep(m.low - f, m.low, v) * (1.0 - smoothstep(m.high, m.high + f, v));
        }
    }
    return m.invert != 0 ? 1.0 - w : w;
}

kernel void develop(texture2d<float, access::sample> source [[texture(0)]],
                    texture2d<float, access::write> target [[texture(1)]],
                    array<texture2d<float, access::sample>, 8> variants [[texture(2)]],   // each mask's source
                    array<texture2d<float, access::sample>, 8> brushes [[texture(10)]],   // each brush mask's raster, or its matte
                    texture3d<float, access::sample> lut [[texture(18)]],                 // the film's, unread at lutStrength 0
                    constant DevelopParams& p [[buffer(0)]],
                    constant float4* curve [[buffer(1)]],
                    constant float4* bands [[buffer(2)]],   // mixer: x centre in radians; y, z, w hue, saturation, brightness shifts
                    constant MaskParams* masks [[buffer(3)]],
                    constant float4* maskCurves [[buffer(4)]],   // 256 rows per mask
                    constant float* film [[buffer(5)]],          // the film model's curves, 3 x 256 densities; unread with modelOn 0
                    constant float4* filmBands [[buffer(6)]],    // the film's hues: x centre in radians; y turn, z chroma, w lightness; unread with huesOn 0
                    uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= target.get_width() || gid.y >= target.get_height()) return;
    uint2 size = uint2(target.get_width(), target.get_height());
    float4 px = fetch(source, gid, size);
    float2 framePos = p.origin + (float2(gid) + 0.5) * p.step;
    LocalTone baseTone = { p.whiteBalance, p.exposure, p.white, p.toneContrast, p.highlights, p.shadows, p.blacks, p.saturation,
                           p.vibrance, p.curveOn, p.brightness };
    float gain;
    float3 encoded = developCore(px, p, baseTone, curve, bands, filmBands, film, lut, framePos, gain);

    // Masks add: each moves the base towards its own development by its weight. A mask's core runs only where it selects.
    float shown = 0.0;
    if (p.maskCount > 0) {
        float3 base = encoded, acc = 0.0;
        float baseGain = gain, accGain = 0.0;
        for (uint i = 0; i < min(p.maskCount, 8u); i++) {
            float selected = maskSelection(masks[i], base, brushes[i], p, framePos), w = selected * masks[i].amount;
            if (int(i) == p.showMask) shown = selected;
            if (masks[i].apply == 0 || w <= 0.0) continue;
            float maskGain;
            acc += w * (developCore(fetch(variants[i], gid, size), p, masks[i].tone, maskCurves + 256 * i, bands, filmBands, film, lut, framePos, maskGain) - base);
            accGain += w * (maskGain - baseGain);
        }
        encoded = saturate(base + acc);
        gain = clamp(baseGain + accGain, 1.0, exp2(p.hdrStops));
    }

    // Effects follow the picture, as in developCore.
    float2 inPic = framePos - p.picture.xy, u = inPic / p.picture.zw;
    bool picture = all(u >= 0.0) && all(u <= 1.0);
    float S = min(p.picture.z, p.picture.w), foot = max(p.step.x, p.step.y);

    // Date stamp: orange seven-segment digits with a soft glow in the picture's bottom-right corner, under the grain.
    if (picture && p.stamp.w != 0) {
        float h = 0.035 * S, width = 5.72 * h;                     // six digits, six gaps, two spaces and the apostrophe
        float2 q = inPic - (p.picture.zw - 0.06 * S - float2(width, h));   // text pixels, from its top-left
        if (all(q > -h) && q.x < width + h && q.y < 2.0 * h) {        // the glow is nothing beyond one digit height
            float dist = stampText(q, p.stamp, h);
            float a = min(saturate(0.5 - dist / foot) + 0.35 * exp(-max(dist, 0.0) / (0.15 * h)), 1.0);
            encoded = 1.0 - (1.0 - encoded) * (1.0 - float3(1.0, 0.55, 0.15) * a);
        }
    }

    // Stage 7. Grain, sized against the frame's long edge (square cells, same per sensor pixel upright or turned),
    //    strongest in the mid tones.
    float weight = 1.0 - abs(2.0 * dot(encoded, luma) - 1.0) * 0.6;
    float2 at = framePos / p.longEdge * p.grainFrequency;
    float grain = valueNoise(at, p.seed);
    // Rough grain breaks each clump up with a finer, harder layer.
    if (p.grainRoughness != 0.0) grain = mix(grain, 0.7 * grain + 1.1 * valueNoise(at * 2.7, p.seed ^ 0x726f7567u), p.grainRoughness);
    encoded += grain * p.grainAmount * weight;

    // Border, last and flat, drawn inside the picture over its edges: black is a filed-out carrier, white a clean print margin.
    if (picture && p.border != 0) {
        float bw = 0.035 * S, cover = 0.0;
        if (p.border == 1) {
            float rc = 0.02 * S;
            float2 q = abs(inPic - 0.5 * p.picture.zw) - (0.5 * p.picture.zw - bw - rc);
            float sd = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - rc;        // > 0 in the border
            float along = q.x > q.y ? inPic.y : inPic.x + 7.0 * S;               // each side its own rough edge
            sd += valueNoise(float2(along / (0.01 * S), 3.0), p.seed ^ 0x626f7264u) * 0.004 * S;
            cover = saturate(sd / foot + 0.5);
        } else if (p.border == 3) {
            // The film itself: a dark rebate down both long sides with its holes, and a thin frame line across the ends.
            bool wide = p.picture.z >= p.picture.w;
            float across = wide ? inPic.y : inPic.x, along = wide ? inPic.x : inPic.y;
            float rebate = 0.075 * S, side = min(across, S - across), pitch = 0.075 * S;
            float end = min(along, max(p.picture.z, p.picture.w) - along);
            cover = max(saturate((rebate - side) / foot + 0.5), saturate((0.02 * S - end) / foot + 0.5));
            float2 q = abs(float2(fmod(along, pitch) - 0.5 * pitch, side - 0.5 * rebate)) - float2(0.013, 0.018) * S;
            float hole = saturate(0.5 - (length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 0.006 * S) / foot);
            encoded = mix(encoded, mix(float3(0.012), float3(0.86, 0.84, 0.8), hole), cover);
            gain = mix(gain, 1.0, cover);
            cover = 0.0;
        } else {
            float e = min(min(inPic.x, p.picture.z - inPic.x), min(inPic.y, p.picture.w - inPic.y));
            cover = saturate((bw - e) / foot + 0.5);
        }
        if (cover > 0.0) { encoded = mix(encoded, float3(p.border == 1 ? 0.0 : 0.94), cover); gain = mix(gain, 1.0, cover); }
    }

    // The editor's overlay: the chosen mask's selection tinted red at half strength. Never saved or exported.
    if (p.showMask >= 0) encoded = mix(encoded, float3(1.0, 0.15, 0.1), 0.5 * shown);

    if (p.screen == 1) {
        float3 e = saturate(encoded);
        target.write(float4(float3(srgbDecode(e.x), srgbDecode(e.y), srgbDecode(e.z)) * gain, 1.0), gid);
        return;
    }
    target.write(float4(saturate(encoded), p.hdrStops > 0.0 ? gain : px.a), gid);
}
