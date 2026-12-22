import LatitudeKit
import SwiftUI

/// The controls' shared words and finish.
enum ControlStyle {
    /// A release's speed, held to 1500 degrees a second on a 6-degree ladder (in proportion on others), so a flick cannot run away.
    static func releaseVelocity(_ degreesPerSecond: Double, degreesPerStop: Double) -> Double {
        let cap = 1500 * max(degreesPerStop, 0) / 6
        return degreesPerSecond.isFinite ? min(max(degreesPerSecond, -cap), cap) : 0
    }

    /// A value as it is shown ("1/60", "400", "5200K", "ƒ1.8", "AF", "45%") in the words VoiceOver should say.
    static func spoken(_ value: String, iso: Bool = false) -> String {
        switch value {
        case "A": return "automatic"
        case "AF": return "autofocus"
        case "Near", "Far": return value.lowercased()
        case "—", "": return "not known yet"
        default: break
        }
        if value.hasPrefix("1/"), let n = Int(value.dropFirst(2)) {
            // "one 60th" is read as "one sixtieth".
            return "one \(n.formatted(.number.grouping(.never)))\(ordinalSuffix(n)) of a second"
        }
        if value.hasSuffix("K"), let k = Int(value.dropLast()) { return "\(k) kelvin" }
        if value.hasSuffix("s"), let n = Double(value.dropLast()) { return "\(value.dropLast()) second" + (n == 1 ? "" : "s") }
        if value.hasPrefix("ƒ") { return "f " + value.dropFirst() }
        return iso ? "ISO \(value)" : value
    }

    private static func ordinalSuffix(_ n: Int) -> String {
        if (11...13).contains(n % 100) { return "th" }
        return [1: "st", 2: "nd", 3: "rd"][n % 10] ?? "th"
    }

    static func spoken(_ mark: KeyMark) -> String? {
        switch mark {
        case .none: nil
        case .auto: "automatic"
        case .held: "held"
        case .fixed: "fixed"
        case .card: "set from a grey card"
        }
    }

    /// Every round key and the height of every capsule key.
    static let keySide: CGFloat = 44
    /// The least height of a row that does or sets something.
    static let rowHeight: CGFloat = 48

    // Barrel's dark metal, neutral so it never tints a picture beside it. The whole app is dark (Info.plist), so there is one set.
    static let plate = Color(hex: 0x141414)        // a page's groups
    static let plateRaised = Color(hex: 0x2A2A2A)
    static let hairline = Color(hex: 0x303235)
    static let text = Color(hex: 0xF3F3F1)
    static let muted = Color(hex: 0xA8A8A8)
    static let contrastEdge: CGFloat = 2            // Increase Contrast: every control's edge, in the text colour
}

extension View {
    /// Puts the view at `rect`, in the coordinates of a top-leading, full-screen ZStack.
    func place(_ rect: CGRect) -> some View {
        frame(width: max(0, rect.width), height: max(0, rect.height)).offset(x: rect.minX, y: rect.minY)
    }
}

/// A key's or a bar's face, flat: dark for a key, red when `lit`, nearly black where nothing is pressed.
/// Increase Contrast adds a 2 pt edge in the text colour.
struct KeyMetal<S: InsettableShape>: ViewModifier {
    let shape: S
    var interactive = false
    var lit = false
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            .background {
                shape.fill(interactive || lit ? Barrel.face(lit: lit) : Barrel.scrim.opacity(0.88))
            }
            .overlay {
                if contrast == .increased { shape.strokeBorder(ControlStyle.text, lineWidth: ControlStyle.contrastEdge).allowsHitTesting(false) }
            }
    }
}

/// How things move, everywhere: what lies in a row travels sideways, a tray comes from the edge it lives behind, a state fades.
enum Motion {
    /// A key or a small mark: light and quick.
    static let key = Animation.spring(response: 0.22, dampingFraction: 0.82)
    /// A panel, a page or a highlight travelling: heavier, arriving without a bounce.
    static let slide = Animation.spring(response: 0.36, dampingFraction: 0.9)
    /// A ring turning by itself: mass on a stiff detent.
    static let settle = Animation.interpolatingSpring(mass: 1, stiffness: 210, damping: 24)
    /// A short fade in place of travel under Reduce Motion.
    static func of(_ a: Animation, _ reduceMotion: Bool) -> Animation { reduceMotion ? .easeOut(duration: 0.15) : a }
}

extension View {
    func keyMetal<S: InsettableShape>(in shape: S, interactive: Bool = false, lit: Bool = false) -> some View {
        modifier(KeyMetal(shape: shape, interactive: interactive, lit: lit))
    }

    /// A solid plate, for lists and anything that must read clearly: no glass behind it.
    func plate<S: InsettableShape>(_ shape: S) -> some View {
        background(shape.fill(ControlStyle.plate)).overlay(shape.strokeBorder(ControlStyle.hairline, lineWidth: 1).allowsHitTesting(false))
    }
}

extension AnyTransition {
    /// One part pushes the last along a rail: in from `edge`, out at the other. For a view whose own frame is clipped. No fade.
    static func rail(from edge: Edge) -> AnyTransition {
        let out: Edge = switch edge { case .top: .bottom; case .bottom: .top; case .leading: .trailing; case .trailing: .leading }
        return .asymmetric(insertion: .move(edge: edge), removal: .move(edge: out))
    }
}
