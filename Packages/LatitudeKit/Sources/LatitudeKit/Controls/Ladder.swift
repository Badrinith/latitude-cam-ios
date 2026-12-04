import Foundation

public enum ControlKey: Int, Sendable, CaseIterable, Codable { case shutter, iso, aperture, focus, whiteBalance }   // the order of CameraLayout.keys

/// One stop on a ladder: what it is called on the dial, and the number the camera is given (nil for the automatic stop).
public struct Stop: Sendable, Equatable { public let label: String; public let value: Double?; public let isWhole: Bool }

/// The stops one key can be set to, in dial order. Exactly one stop is automatic unless the ladder is fixed.
public struct Ladder: Sendable, Equatable {
    public let key: ControlKey
    public let stops: [Stop]
    public let autoIndex: Int?            // nil when the control cannot be automatic or cannot change
    public let degreesPerStop: Double     // 6 for shutter, ISO, aperture; 12 for focus; 4.5 for white balance
    private let inStops: Bool             // compare in log2 (shutter, ISO, aperture) rather than linearly
    public var isFixed: Bool { stops.count <= 1 }

    /// Nearest non-automatic stop; the automatic stop only if there is nothing else. A non-finite value (or, on the log ladders, a non-positive one)
    /// gives the first non-automatic stop. On an empty ladder it returns 0: callers must check `stops.isEmpty`.
    public func index(nearest value: Double) -> Int {
        let candidates = stops.indices.filter { stops[$0].value != nil }
        guard let first = candidates.first else { return autoIndex ?? 0 }
        guard value.isFinite, !inStops || value > 0 else { return first }
        func distance(_ i: Int) -> Double { inStops ? abs(log2(stops[i].value! / value)) : abs(stops[i].value! - value) }
        return candidates.min { distance($0) < distance($1) } ?? first
    }

    private static let autoStop = Stop(label: "A", value: nil, isWhole: false)
    private static let shutterDenominators: [Double] = [30, 40, 50, 60, 80, 100, 125, 160, 200, 250, 320, 400, 500, 640, 800, 1000, 1250, 1600, 2000, 2500, 3200, 4000, 5000, 6400, 8000]
    private static let wholeShutterDenominators: Set<Double> = [30, 60, 125, 250, 500, 1000, 2000, 4000, 8000]
    /// The stops slower than 1/30, slowest first like the rest of the shutter ladder: label, seconds, whole stop.
    private static let longShutterStops: [(String, Double, Bool)] = [
        ("1\"", 1, true), ("0.8\"", 0.8, false), ("0.6\"", 0.6, false), ("1/2", 1.0 / 2, true), ("0.4\"", 0.4, false), ("1/3", 1.0 / 3, false),
        ("1/4", 1.0 / 4, true), ("1/5", 1.0 / 5, false), ("1/6", 1.0 / 6, false), ("1/8", 1.0 / 8, true), ("1/10", 1.0 / 10, false), ("1/13", 1.0 / 13, false),
        ("1/15", 1.0 / 15, true), ("1/20", 1.0 / 20, false), ("1/25", 1.0 / 25, false)]
    private static let isoValues: [Double] = [32, 40, 50, 64, 80, 100, 125, 160, 200, 250, 320, 400, 500, 640, 800, 1000, 1250, 1600, 2000, 2500, 3200, 4000, 5000, 6400]
    private static let wholeISOValues: Set<Double> = [50, 100, 200, 400, 800, 1600, 3200, 6400]

    /// Inside [low, high] to within a hundredth of a stop; false for nonsense (NaN, non-positive).
    private static func within(_ v: Double, _ low: Double, _ high: Double) -> Bool {
        low > 0 && high > 0 && log2(v / low) >= -0.01 && log2(high / v) >= -0.01
    }

    public static func shutter(fastest: Double, slowest: Double) -> Ladder {
        let long = longShutterStops.map { Stop(label: $0.0, value: $0.1, isWhole: $0.2) }
        let short = shutterDenominators.map { Stop(label: "1/\(Int($0))", value: 1 / $0, isWhole: wholeShutterDenominators.contains($0)) }
        let stops = (long + short).filter { within($0.value!, fastest, slowest) }
        return Ladder(key: .shutter, stops: [autoStop] + stops, autoIndex: 0, degreesPerStop: 6, inStops: true)
    }

    public static func iso(lowest: Double, highest: Double) -> Ladder {
        let stops = isoValues.filter { within($0, lowest, highest) }
            .map { Stop(label: "\(Int($0))", value: $0, isWhole: wholeISOValues.contains($0)) }
        return Ladder(key: .iso, stops: [autoStop] + stops, autoIndex: 0, degreesPerStop: 6, inStops: true)
    }

    public static func aperture(stops fNumbers: [Double]) -> Ladder {
        let stops = Set(fNumbers.filter { $0.isFinite && $0 > 0 }).sorted().map { f -> Stop in
            let one = String(format: "%.1f", f)
            return Stop(label: "ƒ" + (one.hasSuffix(".0") ? String(one.dropLast(2)) : one), value: f, isWhole: true)
        }
        let variable = stops.count > 1
        return Ladder(key: .aperture, stops: variable ? [autoStop] + stops : stops, autoIndex: variable ? 0 : nil, degreesPerStop: 6, inStops: true)
    }

    public static let focus: Ladder = {
        var stops: [Stop] = []
        for i in 0...20 {
            let label = i == 0 ? "NEAR" : (i == 20 ? "FAR" : "")
            stops.append(Stop(label: label, value: Double(i) / 20, isWhole: i % 5 == 0))
        }
        stops.append(Stop(label: "AF", value: nil, isWhole: false))
        return Ladder(key: .focus, stops: stops, autoIndex: 21, degreesPerStop: 12, inStops: false)
    }()

    public static func whiteBalance(coolest: Double, warmest: Double) -> Ladder {
        let stops = stride(from: 2800.0, through: 8400, by: 100).filter { $0 >= coolest && $0 <= warmest }
            .map { Stop(label: "\(Int($0))K", value: $0, isWhole: Int($0 - 2800) % 400 == 0) }
        return Ladder(key: .whiteBalance, stops: stops + [autoStop], autoIndex: stops.count, degreesPerStop: 4.5, inStops: false)
    }
}
