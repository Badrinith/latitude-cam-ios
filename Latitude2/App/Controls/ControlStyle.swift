import LatitudeKit
import SwiftUI

/// The controls' shared geometry, words and finish.
enum ControlStyle {
    /// The dial's drag: the signed angle in degrees a finger moved around `centre` from `from` to `to`, wrapped to ±180.
    /// Positive is clockwise on screen (y grows downward).
    static func turn(from: CGPoint, to: CGPoint, about centre: CGPoint) -> Double {
        let a = atan2(from.y - centre.y, from.x - centre.x), b = atan2(to.y - centre.y, to.x - centre.x)
        let d = remainder(Double(b - a), 2 * .pi)       // wraps to ±π
        return d.isFinite ? d * 180 / .pi : 0
    }

    /// A drag's turn, damped as the finger nears the hub: inside the label band's inner edge a small movement sweeps a large angle,
    /// so each event's turn is scaled by the finger's distance from the centre over that edge (never more than 1).
    static func dragTurn(from: CGPoint, to: CGPoint, layout: CameraLayout) -> Double {
        let c = layout.dialCentre, inner = layout.labelBandInner, r = hypot(to.x - c.x, to.y - c.y)
        return turn(from: from, to: to, about: c) * (inner > 0 ? min(1, Double(r / inner)) : 1)
    }

    /// A release's speed, held to 1500 degrees a second on a 6-degree ladder (in proportion on others), so a flick cannot run away.
    static func releaseVelocity(_ degreesPerSecond: Double, degreesPerStop: Double) -> Double {
        let cap = 1500 * max(degreesPerStop, 0) / 6
        return degreesPerSecond.isFinite ? min(max(degreesPerSecond, -cap), cap) : 0
    }

    /// True when a touch at `point` is on the dial's ring (between the label band's inner edge and the rim + 12 pt) and not on a key or the lens.
    static func isOnRing(_ point: CGPoint, layout: CameraLayout) -> Bool {
        let c = layout.dialCentre, r = hypot(point.x - c.x, point.y - c.y)
        return r >= layout.labelBandInner && r <= layout.dialRadius + 12
            && !layout.keys.contains { $0.contains(point) } && !layout.lens.contains(point)
    }

    static func markText(_ mark: KeyMark) -> String? {
        switch mark {
        case .none: nil
        case .auto: "AUTO"
        case .held: "HELD"
        case .fixed: "FIXED"
        case .card: "CARD"
        }
    }

    /// The mark a face shows: none where the value already says automatic ("AF").
    static func markText(for face: KeyFace) -> String? {
        face.mark == .auto && (face.value == "AF" || face.value == "A") ? nil : markText(face.mark)
    }

    /// The name VoiceOver reads for the dial turning a key: "Shutter speed" for the speed key, the key's own name otherwise.
    static func dialName(_ name: String) -> String { name == "SHUTTER" ? "Shutter speed" : fullName(name) }

    /// The full name VoiceOver reads for a key's short name.
    static func fullName(_ name: String) -> String {
        ["SHUTTER": "Speed", "ISO": "ISO", "APERTURE": "Aperture", "FOCUS": "Focus", "WB": "White balance"][name] ?? name
    }

    /// A value as it is shown ("1/60", "400", "5200K", "ƒ1.8", "AF", "45%") in the words VoiceOver should say.
    /// Focus between its ends is a position, said "12 of 20".
    static func spoken(_ value: String, iso: Bool = false, focus: Bool = false) -> String {
        if focus, let n = Int(value) { return "\(n) of 20" }
        switch value {
        case "A": return "automatic"
        case "AF": return "autofocus"
        case "NEAR", "FAR": return value.lowercased()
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

    // The Liquid Glass tokens, as light/dark pairs. The camera screen is always dark, so it only ever sees the dark half.
    static let plate = Color(light: 0xFFFFFF, dark: 0x1C2430)        // solid surface; Reduce Transparency's stand-in for glass
    static let plateRaised = Color(light: 0xD5DDE7, dark: 0x2A3442)
    static let hairline = Color(light: 0xC2CCD8, dark: 0x3A4656)
    static let text = Color(light: 0x0B1220, dark: 0xF4F7FB)
    static let muted = Color(light: 0x4D5869, dark: 0xAAB4C2)
    static let press = Animation.spring(response: 0.28, dampingFraction: 0.72)
    /// Engaged controls grow a little under the finger and settle back when it lifts: the film rail, the keys, the dial.
    static let engage = Animation.spring(response: 0.26, dampingFraction: 0.72)
    static let engagedRail: CGFloat = 1.16
    static let engagedKey: CGFloat = 1.08
    static let engagedDial: CGFloat = 1.035   // a key press: the glass flexes and settles
    static let edge: CGFloat = 1.5                  // a lit control's text-coloured edge in light mode, where amber glass is only 1.55:1
    static let contrastEdge: CGFloat = 2            // Increase Contrast: every control's edge, in the text colour
    static let pressDepth: CGFloat = 3              // how far a pressed control sinks into the surface: its whole side wall
    static let wall: CGFloat = 3                    // how far a control stands proud of the surface, seen as a dark side wall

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

    /// The dial's scale: everything radial (ticks, numerals, the index, type) grows with the dial; the 196 pt half dial is the reference.
    static func dialScale(_ layout: CameraLayout) -> CGFloat { layout.dialScale }

    /// The amber index, in screen coordinates: its base on the rim, its tip pointing in over the collar, so it never reaches the picture.
    static func indexMark(_ layout: CameraLayout) -> Path {
        let c = layout.dialCentre, R = layout.dialRadius, k = dialScale(layout), a = Double(layout.dialIndex)
        var tri = Path()
        tri.move(to: CGPoint(x: -6 * k, y: 0))
        tri.addLine(to: CGPoint(x: 6 * k, y: 0))
        tri.addLine(to: CGPoint(x: 0, y: 10 * k))
        tri.closeSubpath()
        return tri.applying(CGAffineTransform(rotationAngle: a + .pi / 2)
            .concatenating(CGAffineTransform(translationX: c.x + (R - 0.5) * cos(a), y: c.y + (R - 0.5) * sin(a))))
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

/// What a held-down control shows on top of its glass: the bevel turned inward (dark at the top inside, an inner shadow from above)
/// and a soft light under the finger at `contact` (in the control's own coordinates). Increase Contrast shows a 2 pt white
/// inner rim instead, with no shadow or light.
struct PressedDepth<S: InsettableShape>: View {
    let shape: S
    let contact: CGPoint?
    let strong: Bool

    var body: some View {
        GeometryReader { proxy in
            if strong {
                shape.strokeBorder(.white, lineWidth: 2)
            } else {
                ZStack {
                    shape.fill(LinearGradient(stops: [.init(color: .black.opacity(0.38), location: 0), .init(color: .clear, location: 0.46)],
                                              startPoint: .top, endPoint: .bottom))
                    shape.fill(Color.white.shadow(.inner(color: .black.opacity(0.45), radius: 2.5, y: 2))).blendMode(.multiply)
                    if let contact {
                        let size = proxy.size
                        shape.fill(RadialGradient(colors: [.white.opacity(0.18), .clear],
                                                  center: UnitPoint(x: min(max(contact.x / max(size.width, 1), 0), 1),
                                                                    y: min(max(contact.y / max(size.height, 1), 0), 1)),
                                                  startRadius: 0, endRadius: 0.62 * hypot(size.width, size.height)))
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The instrument glass for the current appearance. Reduce Transparency makes it a solid plate; Increase Contrast adds a 2 pt edge
/// in the text colour. `lit` tints the glass itself amber, with a 1.5 pt text-coloured edge in light mode, where amber on the
/// light background is only 1.55:1, so the state never rests on colour alone.
struct InstrumentGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    var interactive = false
    var lit = false

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let glass = lit ? Glass.lit : Glass.instrument(scheme)
        Group {
            if reduceTransparency {
                content.background(shape.fill(lit ? Color.amber : ControlStyle.plate))
            } else {
                content.glassEffect(interactive ? glass.interactive() : glass, in: shape)
            }
        }
        .overlay {
            if contrast == .increased {
                shape.strokeBorder(ControlStyle.text, lineWidth: ControlStyle.contrastEdge).allowsHitTesting(false)
            } else if lit && scheme == .light {
                shape.strokeBorder(ControlStyle.text, lineWidth: ControlStyle.edge).allowsHitTesting(false)
            }
        }
    }
}

extension View {
    func instrumentGlass<S: InsettableShape>(in shape: S, interactive: Bool = false, lit: Bool = false) -> some View {
        modifier(InstrumentGlass(shape: shape, interactive: interactive, lit: lit))
    }

    /// A solid plate, for lists and anything that must read clearly: no glass behind it.
    func plate<S: InsettableShape>(_ shape: S) -> some View {
        background(shape.fill(ControlStyle.plate)).overlay(shape.strokeBorder(ControlStyle.hairline, lineWidth: 1).allowsHitTesting(false))
    }
}
