import LatitudeKit
import SwiftUI

/// The Film group's stocks in one sideways strip, as the mockup: a small picture of the frame in each, its name under it in
/// monospaced type, and a 2 pt amber edge and a check on the one chosen. A tap picks it.
struct StockStrip: View {
    let chosen: String
    /// One per stock in `FilmStock.all` order; empty or nil until rendered.
    let thumbnails: [CGImage?]
    let pick: (FilmStock) -> Void
    @Environment(\.feel) private var feel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(FilmStock.all) { card($0).id($0.id) }
                }
                .padding(.vertical, 6)
            }
            .scrollIndicators(.hidden)
            .onAppear { proxy.scrollTo(chosen, anchor: .center) }     // the chosen card is in view, even at the strip's far end
        }
    }

    private func card(_ stock: FilmStock) -> some View {
        let on = stock.id == chosen
        let i = FilmStock.all.firstIndex(of: stock) ?? 0
        let image = i < thumbnails.count ? thumbnails[i] : nil
        return Button { feel(.fullStop); pick(stock) } label: {
            VStack(spacing: 4) {
                ZStack {
                    if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() } else { FilmSwatch(stock: stock) }
                }
                .frame(width: 72, height: 54)
                .clipShape(.rect(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(on ? Color.amber : ControlStyle.hairline, lineWidth: on ? 2 : 1))
                .overlay(alignment: .topTrailing) { if on { CheckBadge().offset(x: 5, y: -5) } }
                Text(stock.name).font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(ControlStyle.text).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(width: 76)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(stock.name), \(stock.family.rawValue), \(stock.character)")
        .accessibilityValue(on ? "chosen" : "")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// The chosen stock's mark: an amber disc with a check, so the choice is not told by the edge's colour alone.
struct CheckBadge: View {
    var body: some View {
        Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(Color.onAmber)
            .frame(width: 20, height: 20)
            .background(Circle().fill(Color.amber))
            .overlay(Circle().strokeBorder(ControlStyle.plate, lineWidth: 1.5))
            .accessibilityHidden(true)
    }
}

/// A small drawn landscape in a stock's look, for where no frame is at hand (the camera's film sheet, the recipes).
/// shortcut: the look is a per-colour approximation of the stock (balance, mono mix, saturation, contrast, fade, tints), not the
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
        v = (v - 0.5) * s.contrast + 0.5
        v += s.shadowTint * (1 - luma) * 2 + s.highlightTint * luma * 2
        v = v * (1 - s.fade) + s.fade * 0.35
        let c = v.clamped(lowerBound: SIMD3(repeating: 0), upperBound: SIMD3(repeating: 1))
        return Color(.sRGB, red: c.x, green: c.y, blue: c.z)
    }
}
