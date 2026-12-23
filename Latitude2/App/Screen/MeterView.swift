import LatitudeKit
import SwiftUI

/// The live viewfinder's limit, in stops above mid grey, used for `lost`, the limit line and the zone colours.
enum LiveMeter {
    /// 8-bit preview frames clip at +2.47 stops: the limit until a RAW shot has measured the sensor's own.
    static let fallbackLimit = 2.4
    static var limit: Double { Preferences.meterLimit ?? fallbackLimit }
    /// shortcut: Log's curve ends at +6 stops and the camera's highlights a little under it, taken as half a stop until clips from a phone tell.
    static let logLimit = 5.5
}

/// The scene against the film: how far the scene's range runs past the film's latitude at each end, in stops (0 when inside).
struct Fit: Equatable {
    let scene: ClosedRange<Double>, film: ClosedRange<Double>
    /// The share of the frame clipped at the sensor: no film brings that back, so any loss the meter shows breaks the fit.
    var lost = 0.0
    var over: Double { max(0, scene.upperBound - film.upperBound) }
    var under: Double { max(0, film.lowerBound - scene.lowerBound) }
    /// Within a quarter stop at both ends: the meter's bins are a quarter stop wide.
    var inRange: Bool { over < 0.25 && under < 0.25 }
    var fits: Bool { inRange && ScreenText.lostPercent(lost) == nil }
}

/// The light meter, as the Liquid Glass mockup and the latitude band spec draw it: a dark bar on the picture's edge holding one bar
/// a stop, brightest at the top, each as long as that stop's share of the frame (the largest fills the width). The film's latitude is
/// a red bracket along the bars' base. Bars inside it are white; outside it, under the sensor's limit, grey with a hatch (lost only
/// in this print: the negative keeps them); above the limit, red, with a dashed red line at the limit. The foot gives the share lost,
/// in red, then the scene's span and the film's range, or FITS when the film holds the whole scene.
struct MeterView: View {
    let reading: MeterReading
    /// The film's latitude in stops from mid grey, already for its strength and push. The view does no film maths.
    let band: ClosedRange<Double>
    /// The film's name: "Gold 200".
    let film: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    nonisolated static let top = MeterReading.highestStop, bottom = MeterReading.lowestStop
    private static let pad = 6.0, inset = 5.0     // the bars start clear of the bracket

    var body: some View {
        let span = reading.span(), fit = span.map { Fit(scene: $0, film: band, lost: reading.lost) }
        VStack(spacing: 0) {
            ZStack {
                bars
                Bracket(low: band.lowerBound, high: band.upperBound, top: Self.top, bottom: Self.bottom, reach: Self.inset)
                    .stroke(contrast == .increased ? Color.white : Color.accent, lineWidth: contrast == .increased ? 2 : 1.5)
                    .id(reduceMotion ? film : "")                                  // Reduce Motion: the old bracket fades out
                    .transition(.opacity)
            }
            .animation(reduceMotion ? .easeInOut(duration: 0.15) : Motion.slide, value: film)
            .padding(.vertical, 2)
            VStack(spacing: 1) {
                if let lost = ScreenText.lostPercent(reading.lost) { Text(lost).foregroundStyle(.red) }
                Text(span.map { "\(Int(($0.upperBound - $0.lowerBound).rounded())) st" } ?? " ").foregroundStyle(ControlStyle.muted)
                // FITS when the film holds the whole scene. Otherwise "9·Gold" where the film's word fits the 22 pt, else "[9]",
                // the bracket's own figure (VoiceOver names the film), red while the scene runs past it.
                let holds = Int((band.upperBound - band.lowerBound).rounded())
                if fit?.fits == true {
                    Text("FITS").foregroundStyle(.white)
                } else {
                    ViewThatFits(in: .horizontal) { Text("\(holds)·\(Self.short(film))"); Text("[\(holds)]") }
                        .foregroundStyle(fit == nil ? .white : Color.accent)
                }
            }
            .font(.system(size: 9, weight: .bold, design: .monospaced))
            .lineLimit(1).minimumScaleFactor(0.5)
            .padding(.top, 3)
            .dynamicTypeSize(...DynamicTypeSize.large)   // the bar is 34 pt wide; VoiceOver has the figures
            .upright()
        }
        .padding(Self.pad)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.black.opacity(0.5)))
        .accessibilityElement()
        .accessibilityLabel("Light meter")
        .accessibilityValue(Self.words(reading, band: band, film: film))
        .accessibilityAddTraits(.updatesFrequently)
    }

    private var bars: some View {
        let stops = Int(Self.top - Self.bottom), per = MeterReading.binsPerStop
        let shares = (0..<stops).map { s in reading.bins.dropFirst(s * per).prefix(per).reduce(0, +) }   // lowest stop first
        let band = band
        return Canvas { context, size in
            let pitch = size.height / Double(stops), width = size.width - Self.inset
            let largest = Double(shares.max() ?? 0), limit = LiveMeter.limit
            func y(_ stop: Double) -> Double { size.height * (Self.top - stop) / (Self.top - Self.bottom) }
            if largest > 0 {
                for (i, share) in shares.enumerated() where share > 0 {
                    let stop = Self.bottom + Double(i) + 0.5
                    let rect = CGRect(x: Self.inset, y: y(stop) - pitch * 0.35, width: max(3, Double(share) / largest * width), height: pitch * 0.7)
                    Self.bar(rect, stop: stop, band: band, limit: limit, in: context)
                }
            }
            var line = Path()
            line.move(to: CGPoint(x: 0, y: y(limit)))
            line.addLine(to: CGPoint(x: size.width, y: y(limit)))
            context.stroke(line, with: .color(.red), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
        }
    }

    /// One stop's bar: red past the sensor's limit, white inside the film's band, otherwise grey with a 1 pt hatch, so colour
    /// never carries the meaning alone. Shared with the negative screen's histogram.
    static func bar(_ rect: CGRect, stop: Double, band: ClosedRange<Double>, limit: Double, in context: GraphicsContext) {
        let bar = Path(roundedRect: rect, cornerRadius: 1.5)
        if stop > limit { context.fill(bar, with: .color(.red)); return }
        if band.contains(stop) { context.fill(bar, with: .color(.white.opacity(0.75))); return }
        context.fill(bar, with: .color(.white.opacity(0.45)))
        var hatch = context
        hatch.clip(to: bar)
        var lines = Path()
        let side = max(rect.width, rect.height)
        for x in stride(from: rect.minX - side, to: rect.maxX, by: 3) {
            lines.move(to: CGPoint(x: x, y: rect.minY + side)); lines.addLine(to: CGPoint(x: x + side, y: rect.minY))
        }
        hatch.stroke(lines, with: .color(.black.opacity(0.6)), lineWidth: 1)
    }

    /// "Gold" from "Gold 200": the foot has room for a word.
    static func short(_ film: String) -> String { String(film.split(separator: " ").first ?? "") }

    /// "Scene spans 11 stops. Gold 200 holds 9. 2 stops of highlights are outside the film and kept in the negative. 3 percent is lost."
    static func words(_ reading: MeterReading, band: ClosedRange<Double>, film: String) -> String {
        guard let span = reading.span() else { return "No reading yet" }
        let fit = Fit(scene: span, film: band, lost: reading.lost)
        func n(_ v: Double) -> Int { max(1, Int(v.rounded())) }
        func stops(_ v: Double) -> String { n(v) == 1 ? "1 stop" : "\(n(v)) stops" }
        func be(_ v: Double) -> String { n(v) == 1 ? "is" : "are" }
        var s = "Scene spans \(Int((span.upperBound - span.lowerBound).rounded())) stops. \(film) holds \(Int((band.upperBound - band.lowerBound).rounded()))."
        if fit.inRange {
            if fit.fits { s += " \(film) holds the whole scene." }
        } else if fit.over >= 0.25 {
            s += " \(stops(fit.over)) of highlights \(be(fit.over)) outside the film and kept in the negative."
            if fit.under >= 0.25 { s += " So \(be(fit.under)) \(stops(fit.under)) of shadows." }
        } else {
            s += " \(stops(fit.under)) of shadows \(be(fit.under)) outside the film and kept in the negative."
        }
        if reading.lost.isFinite, reading.lost >= 0.001 { s += " \(max(1, Int((min(reading.lost, 1) * 100).rounded()))) percent is lost." }
        return s
    }
}

/// The film's latitude along the meter's base: a vertical line from black limit to white limit, with a short foot at each end
/// reaching in to the bars, like the red parallel in the app icon. Animatable, so a film change springs it to its new size.
private struct Bracket: Shape {
    var low: Double, high: Double
    let top: Double, bottom: Double, reach: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(low, high) }
        set { low = newValue.first; high = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        func y(_ stop: Double) -> Double { rect.minY + rect.height * (top - min(max(stop, bottom), top)) / (top - bottom) }
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + reach, y: y(high)))
        p.addLine(to: CGPoint(x: rect.minX + 1, y: y(high)))
        p.addLine(to: CGPoint(x: rect.minX + 1, y: y(low)))
        p.addLine(to: CGPoint(x: rect.minX + reach, y: y(low)))
        return p
    }
}
