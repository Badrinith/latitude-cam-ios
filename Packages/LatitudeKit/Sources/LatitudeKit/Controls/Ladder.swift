import Foundation

/// Every ring on the barrel.
public enum ControlKey: Int, Sendable, CaseIterable, Codable { case shutter, iso, aperture, focus, whiteBalance, exposure, tint }

/// One stop on a ladder: what it is called on the dial, and the number the camera is given (nil for the automatic stop).
public struct Stop: Sendable, Equatable {
    public let label: String, value: Double?, isWhole: Bool
    public init(label: String, value: Double?, isWhole: Bool) { self.label = label; self.value = value; self.isWhole = isWhole }
}

/// The stops one key can be set to, in dial order. At most one stop is automatic (no value); a ring never turns onto it.
public struct Ladder: Sendable, Equatable {
    public let key: ControlKey
    public let stops: [Stop]
    public let autoIndex: Int?            // where the ring goes back to: the automatic stop, or 0 for exposure and tint; nil on a fixed ladder
    public let degreesPerStop: Double     // 6 for exposure, shutter, ISO, aperture; 2 for focus; 3 for white balance and tint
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

    /// Where a value sits on the ring, in stops and parts of a stop: how an automatic ring follows the camera. Held to the ladder's ends.
    public func position(of value: Double) -> Double {
        let at = index(nearest: value)
        guard stops.indices.contains(at), let here = stops[at].value, value.isFinite, !inStops || value > 0 else { return Double(at) }
        func scale(_ v: Double) -> Double { inStops ? log2(v) : v }
        for next in [at - 1, at + 1] where stops.indices.contains(next) {
            guard let there = stops[next].value, there != here else { continue }
            let part = (scale(value) - scale(here)) / (scale(there) - scale(here))
            if part > 0, part <= 1 { return Double(at) + Double(next - at) * part }
        }
        return Double(at)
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

    /// The lens's travel in hundredths: iOS reports no distance.
    public static let focus: Ladder = {
        let stops = (0...100).map { (n: Int) -> Stop in
            Stop(label: [0: "Near", 100: "Far"][n] ?? "\(n)", value: Double(n) / 100, isWhole: n % 10 == 0)
        }
        return Ladder(key: .focus, stops: stops + [Stop(label: "AF", value: nil, isWhole: false)], autoIndex: 101, degreesPerStop: 2, inStops: false)
    }()

    public static func whiteBalance(coolest: Double, warmest: Double) -> Ladder {
        let kelvins: [Double] = stride(from: 2500.0, through: 10000, by: 100).filter { $0 >= coolest && $0 <= warmest }
        let stops = kelvins.map { (k: Double) -> Stop in Stop(label: "\(Int(k))K", value: k, isWhole: Int(k) % 500 == 0) }
        return Ladder(key: .whiteBalance, stops: stops + [autoStop], autoIndex: stops.count, degreesPerStop: 3, inStops: false)
    }

    /// Green to magenta, in the camera's own tint units.
    public static let tint: Ladder = {
        let stops = (-50...50).map { (n: Int) -> Stop in
            Stop(label: n == 0 ? "0" : (n < 0 ? "\u{2212}" : "+") + "\(2 * abs(n))", value: Double(2 * n), isWhole: n % 5 == 0)
        }
        return Ladder(key: .tint, stops: stops, autoIndex: 50, degreesPerStop: 3, inStops: false)
    }()

    /// Exposure compensation, three stops either way in thirds.
    public static let exposure = Ladder(key: .exposure, stops: (-9...9).map {
        Stop(label: thirds($0), value: Double($0) / 3, isWhole: $0 % 3 == 0)
    }, autoIndex: 9, degreesPerStop: 6, inStops: false)

    /// Thirds of a stop as a photographer writes them: "0", "+⅓", "−1⅔".
    public static func thirds(_ n: Int) -> String {
        let whole = abs(n) / 3, part = ["", "⅓", "⅔"][abs(n) % 3]
        return n == 0 ? "0" : (n < 0 ? "\u{2212}" : "+") + (whole == 0 ? "" : "\(whole)") + part
    }
}
