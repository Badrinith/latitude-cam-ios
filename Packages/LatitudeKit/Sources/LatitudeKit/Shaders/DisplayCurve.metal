#include <metal_stdlib>

// Undoes Develop.metal's stage 6 curve on linear light already in the working space, clamped to 0...1 first.
// Forward: d = x^c / (x^c + k) * (b + k) / b. Inverse: y = d * b / (b + k), x = (k y / (1 - y))^(1/c); y < 1 always.
// The one copy of the inverse: put in front of Linearise.metal for the viewfinder, and of DisplayCurveUndo's Core Image kernel
// for processed stills.
static float3 undoDisplayCurve(float3 d, float white) {
    const float c = 1.5;
    float a = metal::pow(0.18, c), b = metal::pow(white, c);
    float k = 0.82 * a * b / (0.18 * b - a);
    float3 y = metal::clamp(d, 0.0, 1.0) * (b / (b + k));
    return metal::pow(k * y / (1.0 - y), 1.0 / c);
}
