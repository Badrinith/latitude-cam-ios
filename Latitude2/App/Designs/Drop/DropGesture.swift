import CoreGraphics
import Foundation

/// What one touch on Drop's bead was, decided as it lifts. The thresholds are named so they can be tuned on the device.
enum DropGesture {
    enum Direction: Equatable { case up, down, left, right }
    enum Kind: Equatable { case tap, hold, flick(Direction), move }

    /// A tap or a flick lifts within this; a still finger past it is a hold.
    static let quick: TimeInterval = 0.35
    /// Under this a finger is still.
    static let still: CGFloat = 10
    static let flickDistance: CGFloat = 30
    static let flickSpeed: CGFloat = 600

    /// Still: moved under `still` from where it landed.
    static func isStill(_ t: CGSize) -> Bool { hypot(t.width, t.height) < still }

    /// A tap: lifted by `quick`, still, and never `left` the still radius on the way. A hold: still past `quick`. A flick: lifted by `quick`, at least `flickDistance` and `flickSpeed`,
    /// its way the larger axis of the movement. Anything else moves the bead, so a slow press that drifts never shoots.
    static func classify(duration: TimeInterval, translation t: CGSize, velocity v: CGSize, left: Bool = false) -> Kind {
        if isStill(t) { return left ? .move : duration <= quick ? .tap : .hold }   // out and back: the bead moved, so no shot
        guard duration <= quick, hypot(t.width, t.height) >= flickDistance, hypot(v.width, v.height) >= flickSpeed else { return .move }
        return .flick(abs(t.width) > abs(t.height) ? (t.width > 0 ? .right : .left) : (t.height < 0 ? .up : .down))
    }
}
