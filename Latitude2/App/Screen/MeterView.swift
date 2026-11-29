import LatitudeKit
import SwiftUI

/// The light meter: one bar per quarter stop, brightest at the top, each the colour of its zone; the sensor's limit in amber.
struct MeterView: View {
    let reading: MeterReading
    var limit = 3.3

    nonisolated private static let top = MeterReading.highestStop, bottom = MeterReading.lowestStop, pad = 8.0

    var body: some View {
        Canvas { context, size in
            let span = size.height - 2 * Self.pad
            func y(_ stop: Double) -> Double { Self.pad + span * (Self.top - stop) / (Self.top - Self.bottom) }
            let binHeight = span / (Self.top - Self.bottom) / Double(MeterReading.binsPerStop)
            let largest = Double(reading.bins.max() ?? 0)
            if largest > 0 {
                for (i, share) in reading.bins.enumerated() where share > 0 {
                    let stop = Self.bottom + Double(i) / Double(MeterReading.binsPerStop)
                    let length = max(2, (Double(share) / largest).squareRoot() * (size.width - 8))
                    let bar = CGRect(x: (size.width - length) / 2, y: y(stop) - binHeight / 2 + 0.5, width: length, height: max(1.5, binHeight - 1))
                    context.fill(Path(roundedRect: bar, cornerRadius: 1), with: .color(Meter.zone(stop: stop, limit: limit).colour))
                }
            }
            context.fill(Path(CGRect(x: 2, y: y(limit) - 1, width: size.width - 4, height: 2)), with: .color(.amber))
            context.fill(Path(CGRect(x: size.width / 2 - 5, y: y(0) - 0.5, width: 10, height: 1)), with: .color(.white.opacity(0.9)))
        }
        .glassEffect(.regular, in: .rect(cornerRadius: 15))
        .accessibilityElement()
        .accessibilityLabel("Light meter")
        .accessibilityValue(Self.words(reading))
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
