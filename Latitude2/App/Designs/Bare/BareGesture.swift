import CoreGraphics
import LatitudeKit

/// What one finger on Bare's picture means, from where it started and how far it has moved. y grows downward.
enum BareGesture: Equatable {
    case none, exposure(thirds: Int), film(steps: Int), shutter, focus(CGPoint)

    static let edge: CGFloat = 24        // starts this near a screen edge are the system's
    static let band: CGFloat = 0.22      // the shutter band: this share of the screen, above the bottom inset
    static let slop: CGFloat = 10        // under this a touch is a tap
    static let third: CGFloat = 24       // points of drag a third of a stop
    static let stock: CGFloat = 60       // points of drag a film

    static func classify(start: CGPoint, translation: CGSize, size: CGSize, safe: Insets) -> BareGesture {
        guard start.x >= edge, start.x <= size.width - edge, start.y >= edge, start.y <= size.height - edge else { return .none }
        let (dx, dy) = (translation.width, translation.height)
        if hypot(dx, dy) < slop { return inBand(start, size: size, safe: safe) ? .shutter : .focus(start) }
        return abs(dy) >= abs(dx) ? .exposure(thirds: Int(-dy / third)) : .film(steps: Int(-dx / stock))
    }

    /// Whether `point` is in the shutter band: the lowest 22% of the screen above the bottom inset, and the inset below it.
    static func inBand(_ point: CGPoint, size: CGSize, safe: Insets) -> Bool { point.y >= bandTop(size: size, safe: safe) }
    static func bandTop(size: CGSize, safe: Insets) -> CGFloat { size.height - safe.bottom - band * size.height }

    /// A touch that started in the band: still a press, a swipe up (the gallery), a sideways drag (film) or a drag down, swallowed
    /// so it never fights the home swipe. Anything but a press lets the shutter go without a shot.
    enum Band: Equatable { case press, gallery, film(steps: Int), cancel }

    static func band(translation t: CGSize) -> Band {
        let (dx, dy) = (t.width, t.height)
        if hypot(dx, dy) < slop { return .press }
        if abs(dy) >= abs(dx) { return dy < 0 ? .gallery : .cancel }
        return .film(steps: Int(-dx / stock))
    }
}

/// One touch on Bare's shutter band, on the lens path: down rests the lens, a lift inside still a press fires, and the moment it
/// becomes a swipe the shutter lets go. What it was as it lifts (a swipe up: the gallery) is the caller's to act on.
@MainActor final class BareBand {
    private let press: ShutterPress
    private var moved = false              // it stopped being a press: this touch never fires
    init(controls: ControlsModel) { press = ShutterPress(controls) }

    @discardableResult func changed(_ t: CGSize) -> BareGesture.Band {
        let now = BareGesture.band(translation: t)
        if now != .press { moved = true }
        if moved { press.dragOff() } else { press.down() }
        return moved ? now : .press
    }

    @discardableResult func ended(_ t: CGSize, inside: Bool) -> BareGesture.Band {
        let now = moved ? BareGesture.band(translation: t) : .press
        press.lift(inside: inside && !moved)
        moved = false
        return now
    }

    /// The system took the touch, or the view went away: no shot.
    func cancel() { press.cancel(); moved = false }
}
