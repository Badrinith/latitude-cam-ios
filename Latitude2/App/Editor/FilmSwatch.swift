import LatitudeKit
import SwiftUI

/// A small drawn landscape in a stock's look, for where no frame is at hand (the camera's film sheet, the recipes).
/// shortcut: the look is a per-colour approximation of the stock (balance, mono mix, saturation, its own hues, contrast, fade, tints), not the
/// render graph; upgrade to a GPU thumbnail of a fixed card if the swatches must match the developed frame exactly.
/// shortcut: the swatch draws from the stage-A values only and ignores a stock's film model, so a modelled stock's swatch is its
/// old look; revisit in the owner's design pass.
struct FilmSwatch: View {
    let stock: FilmStock

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            func c(_ r: Double, _ g: Double, _ b: Double) -> Color { Self.look(SIMD3(r, g, b), stock) }
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(Gradient(colors: [c(0.24, 0.36, 0.46), c(0.66, 0.55, 0.50), c(0.98, 0.66, 0.40)]),
                                           startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 0.62)))
            ctx.fill(Path(ellipseIn: CGRect(x: w * 0.6, y: h * 0.38, width: w * 0.12, height: w * 0.12)), with: .color(c(1, 0.92, 0.75)))
            var hills = Path()
            hills.move(to: CGPoint(x: 0, y: h * 0.62)); hills.addLine(to: CGPoint(x: w * 0.28, y: h * 0.42))
            hills.addLine(to: CGPoint(x: w * 0.5, y: h * 0.25)); hills.addLine(to: CGPoint(x: w * 0.7, y: h * 0.45))
            hills.addLine(to: CGPoint(x: w * 0.85, y: h * 0.36)); hills.addLine(to: CGPoint(x: w, y: h * 0.5))
            hills.addLine(to: CGPoint(x: w, y: h * 0.75)); hills.addLine(to: CGPoint(x: 0, y: h * 0.75)); hills.closeSubpath()
            ctx.fill(hills, with: .color(c(0.45, 0.42, 0.50)))
            ctx.fill(Path(CGRect(x: 0, y: h * 0.62, width: w, height: h * 0.13)), with: .color(c(0.30, 0.34, 0.25)))
            ctx.fill(Path(CGRect(x: 0, y: h * 0.75, width: w, height: h * 0.25)),
                     with: .linearGradient(Gradient(colors: [c(0.46, 0.53, 0.53), c(0.22, 0.26, 0.29)]),
                                           startPoint: CGPoint(x: 0, y: h * 0.75), endPoint: CGPoint(x: 0, y: h)))
        }
        .accessibilityHidden(true)
    }

    /// One display colour through the stock's look, approximately.
    static func look(_ rgb: SIMD3<Double>, _ s: FilmStock) -> Color {
        var v = rgb * s.gains
        let luma = (v * SIMD3(0.2126, 0.7152, 0.0722)).sum()
        if let mono = s.mono { v = SIMD3(repeating: luma) * mono } else { v = SIMD3(repeating: luma) + (v - luma) * s.saturation }
        if s.mono == nil {     // the hues move in linear light
            func each(_ v: SIMD3<Double>, _ power: Double) -> SIMD3<Double> { SIMD3(pow(max(v.x, 0), power), pow(max(v.y, 0), power), pow(max(v.z, 0), power)) }
            v = each(SIMD3<Double>(s.turned(SIMD3<Float>(each(v, 2.2)))), 1 / 2.2)
        }
        v = (v - 0.5) * s.contrast + 0.5
        v += s.shadowTint * (1 - luma) * 2 + s.highlightTint * luma * 2
        v = v * (1 - s.fade) + s.fade * 0.35
        var c = v.clamped(lowerBound: SIMD3(repeating: 0), upperBound: SIMD3(repeating: 1))
        if let table = s.lut?.cube { c = SIMD3<Double>(table.sample(SIMD3<Float>(c))) }
        return Color(.sRGB, red: c.x, green: c.y, blue: c.z)
    }
}
