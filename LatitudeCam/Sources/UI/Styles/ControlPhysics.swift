import Foundation

/// Gesture maths shared by the value controls. Positions are in stops (0 = first stop).
enum ControlPhysics {
    /// Past an end the control moves 22% of the finger's travel, so the end feels like resistance.
    static func rubberBand(_ x: Double, lower: Double, upper: Double) -> Double {
        if x < lower { return lower - (lower - x) * 0.22 }
        if x > upper { return upper + (x - upper) * 0.22 }
        return x
    }

    /// Where a flicked drum or wheel coasts to; velocity in stops per second.
    static func landing(position: Double, velocity: Double) -> Double { position + velocity * 0.14 }

    /// Allowed stops crossed between two stop indices, signed; either end may already be refused.
    static func steps(from a: Int, to b: Int, allowed: [Int]) -> Int {
        allowed.filter { $0 <= b }.count - allowed.filter { $0 <= a }.count
    }

    static func nearest(_ position: Double, in allowed: [Int]) -> Int? {
        allowed.min { abs(Double($0) - position) < abs(Double($1) - position) }
    }

    /// A lever or strip thrown this far has turned the crank this many degrees; a full throw is one wind.
    static func leverDegrees(throwFraction: Double) -> Double { min(max(throwFraction, 0), 1) * 360 }

    /// Degrees to send so the crank matches the throw; never negative, so going back and forward again can't wind twice.
    static func leverWind(throwFraction: Double, crankAngle: Double) -> Double {
        max(0, leverDegrees(throwFraction: throwFraction) - crankAngle)
    }

    /// Which stops of a scale print their label: every one, else every 2nd or 3rd… so printed neighbours keep a gap
    /// of 0.8 font; the current stop always prints and its unprinted neighbours make way for it. Pitch and widest in points.
    static func printedLabels(count: Int, on: Int?, pitch: Double, widest: Double, font: Double) -> [Bool] {
        let every = (1...max(1, count)).first { pitch * Double($0) >= widest + font * 0.8 } ?? max(1, count)
        return (0..<count).map { i in
            if i == on { return true }
            if let on, abs(i - on) < every { return false }
            return i % every == 0
        }
    }

    /// Short names for small faces and windows: the full name, then a short one, then the shortest.
    static func names(_ name: String) -> [String] {
        let short = name.replacingOccurrences(of: "APERTURE", with: "ƒ").replacingOccurrences(of: "SHUTTER", with: "SPEED")
        let shortest = name.hasPrefix("APERTURE") ? "ƒ" : name == "SHUTTER" ? "SEC" : short
        return [name, short, shortest]
    }
}
