import LatitudeKit
import SwiftUI

/// What the editor's controls feel like, in the camera's ControlFeel patterns: a stop where a value means something (zero, the
/// straight line, the wheel's centre), a wall at an end, a light tick as a value runs. Pure; the views play what it returns.
enum EditorFeel {
    /// A slider's thumb going from `a` to `b`, both 0...1: a wall on reaching an end, a stop on reaching or crossing `origin`
    /// (not on leaving it), a tick on crossing one of its `marks`.
    static func slider(from a: Double, to b: Double, origin: Double, marks: Double = 10) -> ControlFeel? {
        guard a != b else { return nil }
        if (b <= 0 && a > 0) || (b >= 1 && a < 1) { return .wall }
        if (a < origin && b >= origin) || (a > origin && b <= origin) { return .fullStop }
        return floor(a * marks) != floor(b * marks) ? .tick : nil
    }

    /// Curve point `i` of five going from `a` to `b`: a tick on reaching or crossing the straight line, where it sits at i/4.
    static func curve(_ i: Int, from a: Double, to b: Double) -> ControlFeel? {
        let line = Double(i) / 4
        return (a < line && b >= line) || (a > line && b <= line) ? .tick : nil
    }

    /// The grade wheel's puck: a wall on reaching the rim, a stop on coming back to the centre, a tick on crossing a 30° mark.
    static func wheel(from a: (hue: Double, amount: Double), to b: (hue: Double, amount: Double)) -> ControlFeel? {
        if b.amount >= 1 && a.amount < 1 { return .wall }
        if b.amount <= 0 && a.amount > 0 { return .fullStop }
        guard a.amount > 0, b.amount > 0 else { return nil }
        return floor(GradeWheelMath.wrapped(a.hue) / 30) != floor(GradeWheelMath.wrapped(b.hue) / 30) ? .tick : nil
    }
}

extension EnvironmentValues {
    /// Plays a feel: every key, ring and switch in the app clicks through it (Settings turns them all off).
    @Entry var feel: @MainActor (ControlFeel) -> Void = { ControlHaptics.shared.play($0) }
}
