import LatitudeKit
import SwiftUI

/// The wheel's geometry: 0 degrees at +x, angles counter-clockwise on screen (y is negated).
enum GradeWheelMath {
    /// The puck's offset from the centre.
    static func point(hue: Double, amount: Double, radius: CGFloat) -> CGPoint {
        let a = hue * .pi / 180, r = Double(radius) * amount
        return CGPoint(x: r * cos(a), y: -r * sin(a))
    }

    /// `hue` wrapped into 0..<360.
    static func wrapped(_ hue: Double) -> Double {
        let h = hue.truncatingRemainder(dividingBy: 360)
        return h < 0 ? h + 360 : h
    }

    /// Hue 0..<360 and amount 0...1 for a touch at `offset` from the centre; at the centre the hue stays as it was.
    static func value(at offset: CGPoint, radius: CGFloat, previousHue: Double) -> (hue: Double, amount: Double) {
        let d = Double(hypot(offset.x, offset.y))
        guard d > 0 else { return (previousHue, 0) }
        var h = atan2(-Double(offset.y), Double(offset.x)) * 180 / .pi
        if h < 0 { h += 360 }
        if h >= 360 { h -= 360 }
        return (h, min(1, d / Double(radius)))
    }
}

/// One grade wheel: a hue ring with a puck. A drag sets hue and amount, a double tap sets the amount to 0.
struct GradeWheelView: View {
    let title: String
    let hue: Double
    let amount: Double
    let begin: () -> Void
    let move: (Double, Double) -> Void
    let end: () -> Void
    let reset: () -> Void
    /// VoiceOver: change in hue (degrees) and amount.
    let nudge: (Double, Double) -> Void
    /// The wheel's widest.
    var side: CGFloat = 168

    @State private var dragging = false
    @Environment(\.feel) private var feel

    private static let ring: CGFloat = 12

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geo in
                let side = min(geo.size.width, geo.size.height), radius = side / 2 - Self.ring
                let centre = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
                let p = GradeWheelMath.point(hue: hue, amount: amount, radius: radius)
                ZStack {
                    Color.clear.instrumentGlass(in: .circle)             // a glass disc
                    Circle().strokeBorder(AngularGradient(colors: Self.rim, center: .center), lineWidth: Self.ring)
                    // A mark each 30° of hue across the ring, and the centre ring the puck clicks into.
                    ForEach(0..<12, id: \.self) { i in
                        Capsule().fill(ControlStyle.text.opacity(0.85)).frame(width: 2, height: Self.ring)
                            .offset(y: -(radius + Self.ring / 2)).rotationEffect(.degrees(Double(i) * 30))
                    }
                    Circle().strokeBorder(ControlStyle.muted, lineWidth: 1.5).frame(width: 12, height: 12)
                    // The puck in the colour it gives, as the mockup draws it; at no amount, the plain text colour.
                    Circle().fill(amount > 0 ? Self.colour(hue) : ControlStyle.plateRaised).frame(width: 18, height: 18)
                        .overlay(Circle().strokeBorder(ControlStyle.text, lineWidth: dragging ? 3 : 2.5))
                        .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                        .offset(x: p.x, y: p.y)
                }
                .frame(width: side, height: side)
                .position(centre)
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 4)   // a tap must not move the puck, so the double tap can reset
                    .onChanged { g in
                        if !dragging { dragging = true; begin() }
                        let v = GradeWheelMath.value(at: CGPoint(x: g.location.x - centre.x, y: g.location.y - centre.y),
                                                     radius: radius, previousHue: hue)
                        if let f = EditorFeel.wheel(from: (hue, amount), to: v) { feel(f) }
                        move(v.hue, v.amount)
                    }
                    .onEnded { _ in dragging = false; end() })
                .onTapGesture(count: 2) { feel(.autoStop); reset() }
                .onDisappear { if dragging { dragging = false; end() } }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(minWidth: 44, maxWidth: side, minHeight: 44)
            Text(title.uppercased()).galleryLabel(ControlStyle.text).lineLimit(1).minimumScaleFactor(0.75)
            Text(Self.shortValue(hue: hue, amount: amount)).font(.system(size: 11, weight: .medium, design: .monospaced)).monospacedDigit()
                .foregroundStyle(ControlStyle.muted).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(Self.value(hue: hue, amount: amount))
        .accessibilityAdjustableAction { d in
            switch d {
            case .increment: nudge(0, 0.05)
            case .decrement: nudge(0, -0.05)
            @unknown default: break
            }
        }
        .accessibilityAction(named: "Turn hue left") { nudge(-15, 0) }
        .accessibilityAction(named: "Turn hue right") { nudge(15, 0) }
        .accessibilityAction(named: "Reset", reset)
    }

    /// VoiceOver's value. Wrapped and clamped first: a recipe file may hold any finite value, and Int() traps on a huge one.
    static func value(hue: Double, amount: Double) -> String {
        let a = min(max(amount, 0), 1)
        return a == 0 ? "None" : "Hue \(Int(GradeWheelMath.wrapped(hue).rounded()) % 360)\u{00B0}, \(Int((a * 100).rounded()))%"
    }

    /// The reading under the wheel: "H 205 · S 14". Wrapped and clamped as `value`.
    static func shortValue(hue: Double, amount: Double) -> String {
        "H \(Int(GradeWheelMath.wrapped(hue).rounded()) % 360) · S \(Int((min(max(amount, 0), 1) * 100).rounded()))"
    }

    /// The colour a hue gives, as on the ring.
    static func colour(_ hue: Double) -> Color {
        let a = hue * .pi / 180
        let c = OKLab.p3(SIMD3(0.7, 0.12 * Float(cos(a)), 0.12 * Float(sin(a))))
        return Color(.displayP3, red: Double(EditorScreen.encode(c.x)), green: Double(EditorScreen.encode(c.y)), blue: Double(EditorScreen.encode(c.z)))
    }

    /// The ring's colours: OKLCH hue around at L 0.7, C 0.12, in Display P3. Angle 0 is at +x, as the puck's.
    private static let rim: [Color] = stride(from: 0, through: 360, by: 30).map { deg in
        let a = -Double(deg) * .pi / 180   // the gradient runs clockwise on screen, hue counter-clockwise
        let c = OKLab.p3(SIMD3(0.7, 0.12 * Float(cos(a)), 0.12 * Float(sin(a))))
        return Color(.displayP3, red: Double(EditorScreen.encode(c.x)), green: Double(EditorScreen.encode(c.y)), blue: Double(EditorScreen.encode(c.z)))
    }
}
