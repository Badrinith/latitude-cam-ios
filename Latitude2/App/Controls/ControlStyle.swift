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
    static let keySide: CGFloat = 48

    // Barrel's dark metal, neutral so it never tints a picture beside it. The whole app is dark (Info.plist), so there is one set.
    static let plate = Color(hex: 0x141517)        // a page's groups
    static let plateRaised = Color(hex: 0x2A2C2F)
    static let hairline = Color(hex: 0x303235)
    static let text = Color(hex: 0xF3F3F1)
    static let muted = Color(hex: 0xA6A9AD)
    static let contrastEdge: CGFloat = 2            // Increase Contrast: every control's edge, in the text colour
    /// A value set in the monospaced face, with two exceptions so every glyph matches the digits: the aperture's "ƒ" in SF Pro at 90%
    /// (the monospaced ƒ is a wide hooked glyph), and white balance's "K" at 70%, so the key and the dial can both keep it.
    static func valueText(_ value: String, size: CGFloat, weight: Font.Weight) -> Text {
        let mono = Font.system(size: size, weight: weight, design: .monospaced).monospacedDigit()
        if value.hasPrefix("ƒ") {
            return Text("\(Text("ƒ").font(.system(size: size * 0.9, weight: weight)))\(Text(value.dropFirst()).font(mono))")
        }
        if value.hasSuffix("K"), Int(value.dropLast()) != nil {
            return Text("\(Text(value.dropLast()).font(mono))\(Text("K").font(.system(size: size * 0.7, weight: weight, design: .monospaced)))")
        }
        return Text(value).font(mono)
    }

}

extension View {
    /// Puts the view at `rect`, in the coordinates of a top-leading, full-screen ZStack.
    func place(_ rect: CGRect) -> some View {
        frame(width: max(0, rect.width), height: max(0, rect.height)).offset(x: rect.minX, y: rect.minY)
    }

    /// A soft shadow cast only outside `shape`, so it never darkens the glass it belongs to.
    /// No shadow at all when `color` is nil (Increase Contrast).
    func outerShadow<S: Shape>(_ shape: S, color: Color?, radius: CGFloat, y: CGFloat) -> some View {
        background {
            if let color {
                shape.fill(color)
                .blur(radius: radius)
                .offset(y: y)
                .mask {
                    Rectangle().padding(-4 * radius - abs(y))
                        .overlay { shape.blendMode(.destinationOut) }
                        .compositingGroup()
                }
                .allowsHitTesting(false)
            }
        }
    }
}

/// A key's or a bar's metal: a raised dark face for a key, amber when `lit`, a flat dark bar where nothing is pressed.
/// Increase Contrast adds a 2 pt edge in the text colour.
struct KeyMetal<S: InsettableShape>: ViewModifier {
    let shape: S
    var interactive = false
    var lit = false
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            .background {
                if interactive || lit { shape.fill(Barrel.face(lit: lit)).shadow(color: .black.opacity(0.7), radius: 3, y: 2) } else { shape.fill(Barrel.scrim.opacity(0.88)) }
            }
            .overlay {
                shape.strokeBorder(contrast == .increased ? ControlStyle.text : .white.opacity(0.14), lineWidth: contrast == .increased ? ControlStyle.contrastEdge : 1)
                    .allowsHitTesting(false)
            }
    }
}

/// How things move: every movement is one of these springs, so it starts from rest, carries its speed and settles.
enum Motion {
    /// A key or a small mark: light and quick, with a trace of give.
    static let key = Animation.spring(response: 0.24, dampingFraction: 0.66)
    /// A panel, a page or a highlight travelling: heavier, arriving without a bounce.
    static let slide = Animation.spring(response: 0.42, dampingFraction: 0.86)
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
