import LatitudeKit
import SwiftUI

/// Barrel's materials: machined metal, black anodised rings, amber for what is in use.
enum Barrel {
    static let key = Color(hex: 0x232527), amberInk = Color(hex: 0x17120A)
    static let index = Color(hex: 0xEE8A1E), refuse = Color(hex: 0xFF5146)
    static let ink = Color(hex: 0x101112), paper = Color(hex: 0xF3F3F1), quiet = Color(hex: 0x8B8E92)
    static let scrim = Color(hex: 0x0E0F10)

    static func din(_ size: CGFloat) -> Font { .custom("DINAlternate-Bold", fixedSize: size) }
    /// DIN that follows Dynamic Type, for titles on pages.
    static func title(_ size: CGFloat) -> Font { .custom("DINAlternate-Bold", size: size, relativeTo: .title) }

    static func stops(_ s: [(UInt32, Double)]) -> Gradient { Gradient(stops: s.map { .init(color: Color(hex: $0.0), location: $0.1) }) }
    static let black = stops([(0x000000, 0), (0x1A1B1D, 0.14), (0x47494C, 0.42), (0x36383B, 0.58), (0x141516, 0.86), (0x000000, 1)])
    static let knurl = stops([(0x000000, 0), (0x1C1D1F, 0.14), (0x55585B, 0.44), (0x2C2E30, 0.60), (0x101112, 0.86), (0x000000, 1)])

    static func face(lit: Bool) -> Color { lit ? .amber : key }

    /// A film's label colour, as on its cartridge.
    static func film(_ id: String) -> Color {
        Color(hex: ["neutral-200": 0xB9B9B4, "petal-160": 0xE9A6A0, "blush-400": 0xF2937E, "harvest-200": 0xEDB02E, "ember-400": 0xEA6A2B,
                    "fern-400": 0x5FA15A, "seaglass-400": 0x7CC6BC, "prism-100": 0x4C79E0, "marquee-250": 0xC99A5B, "neon-500": 0xC8324A,
                    "canyon-50": 0xB4532A, "atlas-100": 0x7D93A8, "glacier-100": 0x5FA8DC, "crimson-64": 0xB3202E, "grit-400": 0x77736E,
                    "slate-400": 0x97A0A8, "silk-100": 0xC9CACC, "onyx-100": 0x2B2C30, "umber-100": 0x8A6A4E, "snap-640": 0x8FB7B2,
                    "snap-cream": 0xE6D3AE][id] ?? 0xB9B9B4)
    }
    /// The films whose label is too dark for black print.
    static func filmInk(_ id: String) -> Color { ["onyx-100", "umber-100", "crimson-64", "neon-500", "canyon-50"].contains(id) ? .white : .black }
}

/// A round or capsule key: flat and dark, amber while on, sinking a little under the finger. The ring and the button are the only metal.
struct BarrelKeyStyle: ButtonStyle {
    var lit = false
    var onPress: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(lit ? Barrel.amberInk : .white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                Capsule().fill(Barrel.face(lit: lit))
                    .overlay { if contrast == .increased { Capsule().strokeBorder(.white, lineWidth: 2) } }
            }
            .contentShape(.capsule)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .brightness(configuration.isPressed ? -0.08 : 0)
            .animation(Motion.key, value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, down in if down { onPress() } }
    }
}

/// A 35 mm cartridge standing on its end: the film's colour between dark caps, with the spool's nub.
struct FilmCan: View {
    let stockID: String
    var body: some View {
        VStack(spacing: 0) {
            UnevenRoundedRectangle(topLeadingRadius: 2, topTrailingRadius: 2).fill(Color(hex: 0x55585B)).frame(width: 14, height: 5)
            VStack(spacing: 0) {
                Color(hex: 0x1D1E20).frame(height: 6)
                Barrel.film(stockID)
                Color(hex: 0x1D1E20).frame(height: 6)
            }
            .overlay { LinearGradient(stops: [.init(color: .black.opacity(0.55), location: 0), .init(color: .white.opacity(0.35), location: 0.3),
                                              .init(color: .clear, location: 0.55), .init(color: .black.opacity(0.6), location: 1)],
                                      startPoint: .leading, endPoint: .trailing) }
            .clipShape(.rect(cornerRadius: 5))
            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(.white.opacity(0.18), lineWidth: 1) }
        }
    }
}

/// How one key's ring is drawn and turned.
struct RingLook {
    let title: String, unit: String
    /// Degrees of ring between two stops.
    let degrees: Double
    /// Turned so a higher stop stands to the left: the shutter, so slower and brighter lies the way ISO grows.
    var mirrored = false

    init(_ key: ControlKey) {
        switch key {
        case .exposure: self.init(title: "Exposure", unit: "±", degrees: 5)
        case .aperture: self.init(title: "Aperture", unit: "ƒ", degrees: 17)
        case .shutter: self.init(title: "Shutter", unit: "sec", degrees: 14.0 / 3, mirrored: true)
        case .iso: self.init(title: "ISO", unit: "ISO", degrees: 5)
        case .focus: self.init(title: "Focus", unit: "Focus", degrees: 2)
        case .whiteBalance: self.init(title: "Kelvin", unit: "K", degrees: 3.2)
        case .tint: self.init(title: "Tint", unit: "Tint", degrees: 2.8)
        }
    }
    init(title: String, unit: String, degrees: Double, mirrored: Bool = false) {
        self.title = title; self.unit = unit; self.degrees = degrees; self.mirrored = mirrored
    }

    /// Stops turned by a finger moving `dx` points along a ring `width` points across: at the middle the ring keeps under the finger.
    func stops(dx: CGFloat, width: CGFloat) -> Double {
        guard width > 0, degrees > 0 else { return 0 }
        return Double(-dx) / (Double(width) / 2 * degrees * .pi / 180) * (mirrored ? -1 : 1)
    }

    /// A stop as engraved: the ring's name carries the unit.
    static func engraved(_ label: String, _ key: ControlKey) -> String {
        switch key {
        case .shutter: label.hasPrefix("1/") ? String(label.dropFirst(2)) : label
        case .aperture: label.hasPrefix("ƒ") ? String(label.dropFirst()) : label
        case .whiteBalance: label.hasSuffix("K") ? String(label.dropLast()) : label
        default: label
        }
    }
}

/// One mark on a ring; a nil label is a plain tick.
/// `label` stands over a major mark; any other mark shows its own only while it is under the index.
struct RingMark: Equatable { var at: Double; var label: String; var isMajor: Bool; var tint: Color? }

/// A ring of the lens barrel seen from the side: a cylinder with its scale and, below, its knurled grip, turned to `position` (in the
/// marks' own units). The amber index stands still at the middle.
struct RingFace: View, Animatable {
    var position: Double
    let marks: [RingMark]
    let look: RingLook
    var turned: Double = 0          // degrees the figures are turned to read upright
    var reading: String?            // stands under the index instead of the nearest mark's own
    var clear: CGFloat = 86         // kept free of figures for the ring's name

    /// The part of its height that is engraved; the rest is the grip.
    static let face: CGFloat = 0.78
    private nonisolated static func long(_ height: CGFloat) -> CGFloat { height < 50 ? 6 : 11 }
    /// The line the figures stand on, down a ring `height` tall; a coloured band under the marks (`banded`) lifts it.
    private nonisolated static func line(_ height: CGFloat, banded: Bool) -> CGFloat { (height * 0.78 - long(height) - (banded ? 5 : 0)) / 2 + 1 }
    /// From a ring's middle to that line: its name and its end key stand level with the figures.
    nonisolated static func lift(_ height: CGFloat, banded: Bool) -> CGFloat { line(height, banded: banded) - height / 2 }

    nonisolated var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        Canvas(rendersAsynchronously: false) { c, size in draw(c, size) }
            .accessibilityHidden(true)
    }

    private func draw(_ c: GraphicsContext, _ size: CGSize) {
        let W = size.width, H = size.height, R = W / 2, sideways = Int(turned) % 180 != 0
        let face = H * Self.face, ink = Barrel.paper
        func across(_ g: Gradient) -> GraphicsContext.Shading { .linearGradient(g, startPoint: .zero, endPoint: CGPoint(x: W, y: 0)) }
        c.fill(Path(CGRect(x: 0, y: 0, width: W, height: face)), with: across(Barrel.black))
        c.fill(Path(CGRect(x: 0, y: face, width: W, height: H - face)), with: across(Barrel.knurl))
        c.fill(Path(CGRect(x: 0, y: 0, width: W, height: 1)), with: .color(.white.opacity(0.2)))
        c.fill(Path(CGRect(x: 0, y: face - 1, width: W, height: 1)), with: .color(.black.opacity(0.6)))

        let sign = look.mirrored ? -1.0 : 1.0
        // The grip's ribs turn with the ring.
        let spin = (position * look.degrees * sign).truncatingRemainder(dividingBy: 5)
        for i in -17...17 {
            let t = (Double(i) * 5 - spin) * .pi / 180, k = cos(t)
            guard k > 0.05 else { continue }
            let x = R + R * sin(t), w = R * 0.052 * k
            c.fill(Path(CGRect(x: x - w / 2, y: face + 2, width: w, height: H - face - 3)), with: .color(.black.opacity(0.55)))
            c.fill(Path(CGRect(x: x + w / 2, y: face + 2, width: w * 0.28, height: H - face - 3)), with: .color(.white.opacity(0.34 * k)))
        }

        let long = Self.long(H), short: CGFloat = H < 50 ? 4 : 7
        var lastX = -CGFloat.infinity
        for m in (look.mirrored ? marks.reversed() : marks) {
            let t = (m.at - position) * look.degrees * sign * .pi / 180
            guard abs(t) < 1.45 else { continue }
            let k = cos(t), x = R + R * sin(t), tick = m.isMajor ? long : short, w = m.isMajor ? 1.6 : 1.0
            if let tint = m.tint {
                let next = R + R * sin(t + look.degrees * .pi / 180)
                c.fill(Path(CGRect(x: x, y: face - 7, width: max(1, next - x + 0.5), height: 7)), with: .color(tint.opacity(k)))
            }
            c.fill(Path(CGRect(x: x - w / 2, y: face - tick - (m.tint == nil ? 0 : 7), width: w, height: tick)), with: .color(ink.opacity(0.35 + 0.65 * k)))
            let near = reading == nil && abs(m.at - position) < 0.5
            // Clear of the ring's name at one end and its A at the other.
            guard near || m.isMajor && x > (sideways ? 64 : clear) && x < W - 58 else { continue }
            var pt: CGFloat = near ? (H < 50 ? 18 : 21) : (H < 50 ? 14 : 16)
            if sideways { pt = near ? (H < 50 ? 15 : 18) : (H < 50 ? 12 : 13); if m.label.count > 3 { pt *= 0.86 } }
            var text = c.resolve(Text(m.label).font(Barrel.din(pt)))
            text.shading = .color(ink.opacity(near ? 1 : 0.8 * (0.35 + 0.65 * k)))
            let box = text.measure(in: CGSize(width: 200, height: 60)), span = (sideways ? box.height : box.width) * k
            // The figure under the index always shows; one that would touch its neighbour does not.
            guard near || x - span / 2 > lastX + 3 else { continue }
            if !near, abs(x - R) < span / 2 + (reading.map { 8 + 5 * CGFloat($0.count) } ?? 24) { continue }
            lastX = x + span / 2
            var g = c
            g.translateBy(x: x, y: Self.line(H, banded: m.tint != nil))
            g.scaleBy(x: k, y: 1)
            g.rotate(by: .degrees(turned))
            g.draw(text, at: .zero, anchor: .center)
        }

        if let reading {
            var text = c.resolve(Text(reading).font(Barrel.din(21)))
            text.shading = .color(ink)
            c.draw(text, at: CGPoint(x: R, y: Self.line(H, banded: marks.contains { $0.tint != nil })), anchor: .center)
        }
        c.fill(Path(CGRect(x: R - 1.2, y: face - long, width: 2.4, height: H - face + long)), with: .color(Barrel.index))
        var tri = Path()
        tri.move(to: CGPoint(x: R - 6, y: 0)); tri.addLine(to: CGPoint(x: R + 6, y: 0)); tri.addLine(to: CGPoint(x: R, y: 7)); tri.closeSubpath()
        c.fill(tri, with: .color(.amber))
    }
}

/// A ring's title at its left end.
struct RingTitle: View {
    let look: RingLook
    @Environment(\.uprightDegrees) private var degrees
    var body: some View {
        Text(Int(degrees) % 180 == 0 ? look.title : look.unit)
            .font(.system(size: 12, weight: .medium)).foregroundStyle(ControlStyle.muted)
            .fixedSize().upright()
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// The round key at a ring's right end: its A, or the way home. It stands on the engraved face, level with the name and the figures,
/// not on the grip below, and in the same column on every ring.
struct RingEnd<Label: View>: View {
    var lit = false, banded = false
    let action: () -> Void
    @ViewBuilder var label: Label
    @Environment(\.accessibilityDifferentiateWithoutColor) private var noColour

    var body: some View {
        Button(action: action) {
            label.foregroundStyle(lit ? Color.amber : ControlStyle.muted)
                .frame(width: 24, height: 24)
                .overlay { if lit && noColour { Circle().strokeBorder(Color.amber, lineWidth: 1.5) } }
                .upright()
                .visualEffect { [banded] c, geo in c.offset(y: geo.bounds(of: .named("ringEnd")).map { RingFace.lift($0.height, banded: banded) } ?? 0) }
                .frame(width: 48).frame(maxHeight: .infinity).contentShape(.rect)
        }
        .coordinateSpace(.named("ringEnd"))
        .buttonStyle(.plain)
    }
}
