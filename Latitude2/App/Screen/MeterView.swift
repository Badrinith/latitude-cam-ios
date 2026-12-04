import LatitudeKit
import SwiftUI

/// The live viewfinder's limit, in stops above mid grey, used for `lost`, the limit line and the zone colours.
enum LiveMeter {
    /// 8-bit preview frames clip at +2.47 stops: the limit until a RAW shot has measured the sensor's own.
    static let fallbackLimit = 2.4
    static var limit: Double { Preferences.meterLimit ?? fallbackLimit }
}

/// The light meter, as the mockup draws it: each occupied quarter-stop bin is a bar whose length is that bin's share of
/// the frame (the largest bin fills the strip), in its zone colour, brightest at the top; the sensor's limit in amber
/// across the strip, and a small index at mid grey. Empty bins draw nothing.
struct MeterView: View {
    let reading: MeterReading

    nonisolated private static let top = MeterReading.highestStop, bottom = MeterReading.lowestStop, pad = 10.0, inset = 5.0

    var body: some View {
        Canvas { context, size in
            let span = size.height - 2 * Self.pad, width = size.width - 2 * Self.inset
            func y(_ stop: Double) -> Double { Self.pad + span * (Self.top - stop) / (Self.top - Self.bottom) }
            let binHeight = span / (Self.top - Self.bottom) / Double(MeterReading.binsPerStop)
            let largest = Double(reading.bins.max() ?? 0)
            if largest > 0 {
                for (i, share) in reading.bins.enumerated() where share > 0 {
                    let stop = Self.bottom + Double(i) / Double(MeterReading.binsPerStop)
                    let length = max(3, Double(share) / largest * width)
                    let bar = CGRect(x: (size.width - length) / 2, y: y(stop) - binHeight / 2 + 0.5, width: length, height: max(2, binHeight - 1))
                    context.fill(Path(roundedRect: bar, cornerRadius: 1), with: .color(Meter.zone(stop: stop, limit: LiveMeter.limit).colour))
                }
            }
            context.fill(Path(CGRect(x: 2, y: y(LiveMeter.limit) - 1, width: size.width - 4, height: 2)), with: .color(.amber))
            context.fill(Path(CGRect(x: 0, y: y(0) - 0.75, width: 4, height: 1.5)), with: .color(.white))
            context.fill(Path(CGRect(x: size.width - 4, y: y(0) - 0.75, width: 4, height: 1.5)), with: .color(.white))
        }
        .glassEffect(.smoked, in: .rect(cornerRadius: 15))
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
