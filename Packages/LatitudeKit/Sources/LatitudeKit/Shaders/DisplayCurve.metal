#include <metal_stdlib>

// Undoes Develop.metal's stage 6 curve on linear light already in the working space, clamped to 0...1 first.
// Forward: d = x^c / (x^c + k) * (b + k) / b. Inverse: y = d * b / (b + k), x = (k y / (1 - y))^(1/c); y < 1 always.
// The one copy of the inverse: put in front of Linearise.metal for the viewfinder, and of DisplayCurveUndo's Core Image kernel
// for processed stills.
static float3 undoDisplayCurve(float3 d, float white) {
    const float c = 1.5;
    float a = metal::pow(0.18, c), b = metal::pow(white, c);
    float k = 0.82 * a * b / (0.18 * b - a);
    d = metal::clamp(d, 0.0, 1.0);
    float s = (b + k) / b;
    float3 y = d / s, x = metal::pow(k * y / (1.0 - y), 1.0 / c);
    // Develop.metal then holds the hue: the middle channel goes part of the way to its scene place between the others.
    // That has no closed inverse, so the middle one is found by Newton's method; the other two are exact.
    float top = metal::max3(d.x, d.y, d.z), low = metal::min3(d.x, d.y, d.z);
    float hi = metal::max3(x.x, x.y, x.z), lo = metal::min3(x.x, x.y, x.z);
    if (hi - lo < 1e-5) return x;
    float hold = 0.7 * metal::smoothstep(0.1, 0.5, top);
    float slope = hold * (top - low) / (hi - lo);
    float3 m = x;
    for (int i = 0; i < 5; i++) {
        float3 r = metal::sqrt(m), p = m * r, q = p + k;
        float3 miss = (1.0 - hold) * s * p / q + hold * low + slope * (m - lo) - d;
        m = metal::clamp(m - miss / ((1.0 - hold) * s * c * r * k / (q * q) + slope), lo, hi);
    }
    return m;
}
