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

    static func nearest(_ position: Double, in allowed: [Int]) -> Int? {
        allowed.min { abs(Double($0) - position) < abs(Double($1) - position) }
    }
}
