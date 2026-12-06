import LatitudeKit
import SwiftUI

/// The live viewfinder's limit, in stops above mid grey, used for `lost`, the limit line and the zone colours.
enum LiveMeter {
    /// 8-bit preview frames clip at +2.47 stops: the limit until a RAW shot has measured the sensor's own.
    static let fallbackLimit = 2.4
    static var limit: Double { Preferences.meterLimit ?? fallbackLimit }
}

/// The light meter, as the Liquid Glass mockup draws it: a dark bar on the picture's edge holding one bar a stop, brightest at the top,
/// each as long as that stop's share of the frame (the largest fills the width), white below the sensor's limit and red above it,
/// a dashed red line at the limit, and the share of lost highlights in red at its foot.
struct MeterView: View {
    let reading: MeterReading

    nonisolated private static let top = MeterReading.highestStop, bottom = MeterReading.lowestStop, pad = 6.0, foot = 20.0

    var body: some View {
        let stops = Int(Self.top - Self.bottom), per = MeterReading.binsPerStop
        let shares = (0..<stops).map { s in reading.bins.dropFirst(s * per).prefix(per).reduce(0, +) }   // lowest stop first
        VStack(spacing: 0) {
            Canvas { context, size in
                let pitch = size.height / Double(stops), width = size.width
                let largest = Double(shares.max() ?? 0), limit = LiveMeter.limit
                func y(_ stop: Double) -> Double { size.height * (Self.top - stop) / (Self.top - Self.bottom) }
                if largest > 0 {
                    for (i, share) in shares.enumerated() where share > 0 {
                        let stop = Self.bottom + Double(i) + 0.5, clipped = stop > limit
                        let bar = CGRect(x: 0, y: y(stop) - pitch * 0.35, width: max(3, Double(share) / largest * width), height: pitch * 0.7)
                        context.fill(Path(roundedRect: bar, cornerRadius: 1.5), with: .color(clipped ? .red : .white.opacity(0.75)))
                    }
                }
                var line = Path()
                line.move(to: CGPoint(x: 0, y: y(limit)))
                line.addLine(to: CGPoint(x: width, y: y(limit)))
                context.stroke(line, with: .color(.red), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
            }
            .padding(.vertical, 2)
            Text(ScreenText.lostPercent(reading.lost) ?? " ")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(.red)
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(height: Self.foot - 6)
                .dynamicTypeSize(...DynamicTypeSize.large)   // the bar is 34 pt wide; VoiceOver has the figure
                .upright()
        }
        .padding(Self.pad)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.black.opacity(0.5)))
        .accessibilityElement()
        .accessibilityLabel("Light meter")
        .accessibilityValue(Self.words(reading))
        .accessibilityAddTraits(.updatesFrequently)
    }

    /// Where most of the picture sits, in stops from mid grey, and how much is lost.
    static func words(_ reading: MeterReading) -> String {
        guard let peak = reading.bins.indices.max(by: { reading.bins[$0] < reading.bins[$1] }), reading.bins[peak] > 0 else {
            return "No reading yet"
        }
        let stops = (bottom + Double(peak) / Double(MeterReading.binsPerStop)).rounded()
        let place = stops == 0 ? "at mid grey" : "\(Int(abs(stops))) \(abs(stops) == 1 ? "stop" : "stops") \(stops > 0 ? "over" : "under") mid grey"
        return "Most of the picture is \(place), \(ScreenText.reading(lost: reading.lost))"
    }
}
