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

extension EnvironmentValues {
    /// The space in which one page grows out of a thing on another; nil leaves the system's own slide.
    @Entry var pages: Namespace.ID? = nil
}

extension View {
    /// What the page named `id` grows out of, and shrinks back into.
    func opens(_ id: some Hashable) -> some View { modifier(Opens(id: id)) }
    /// A page that grows out of whatever `opens` it. A swipe down or from the edge takes it back, unless `held`: an editor may hold unsaved work.
    func grows(from id: some Hashable, held: Bool = false) -> some View { modifier(Grows(id: id, held: held)) }
    /// Comes in from `way` once its page is there.
    func arrives(_ here: Bool, from way: CGSize) -> some View { modifier(Arrives(here: here, way: way)) }
}

private struct Opens<ID: Hashable>: ViewModifier {
    let id: ID
    @Environment(\.pages) private var pages
    func body(content: Content) -> some View { if let pages { content.matchedTransitionSource(id: id, in: pages) } else { content } }
}

private struct Grows<ID: Hashable>: ViewModifier {
    let id: ID, held: Bool
    @Environment(\.pages) private var pages
    func body(content: Content) -> some View {
        if let pages { content.navigationTransition(.zoom(sourceID: id, in: pages)).interactiveDismissDisabled(held) } else { content }
    }
}

private struct Arrives: ViewModifier {
    let here: Bool, way: CGSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.offset(here || reduceMotion ? .zero : way).opacity(here ? 1 : 0).animation(Motion.of(Liquid.arrive, reduceMotion), value: here)
    }
}

/// A picture that is turned or mirrored swings round to its new place instead of jumping there. For the picture centred in its whole room.
struct Swing: ViewModifier {
    /// Quarter turns clockwise, and whether the picture is mirrored, as on screen; `aspect` is its shape now.
    let turns: Int, mirrored: Bool, aspect: CGFloat
    @State private var to = Swung.Way.zero
    @State private var at = Swung.Way.zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private struct Pose: Equatable { let turns: Int, mirrored: Bool }

    func body(content: Content) -> some View {
        content.modifier(Swung(at: at, to: to, aspect: aspect))
            .onChange(of: Pose(turns: turns, mirrored: mirrored)) { was, now in
                guard !reduceMotion else { return }
                if was.mirrored != now.mirrored { to.second += 180 } else { to.first += 90 * Self.quarters(from: was.turns, to: now.turns) }
                withAnimation(Liquid.frame) { at = to }
            }
    }
    /// The short way round: one back rather than three on.
    static func quarters(from a: Int, to b: Int) -> Double { let d = ((b - a) % 4 + 4) % 4; return Double(d == 3 ? -1 : d) }
}

/// `at` runs after `to`: what is between them is the swing still to go. On the way the picture stays as large as the room allows.
struct Swung: GeometryEffect {
    typealias Way = AnimatablePair<Double, Double>
    var at: Way
    let to: Way, aspect: CGFloat
    var animatableData: Way { get { at } set { at = newValue } }

    func effectValue(size: CGSize) -> ProjectionTransform {
        let turn = (at.first - to.first) * .pi / 180, flip = (at.second - to.second) * .pi / 180
        guard abs(turn) > 0.0001 || abs(flip) > 0.0001, size.width > 0, size.height > 0, aspect > 0 else { return ProjectionTransform() }
        let s = Self.fit(aspect, turned: turn, in: size)
        var t = CATransform3DMakeTranslation(size.width / 2, size.height / 2, 0), lens = CATransform3DIdentity
        lens.m34 = -1 / (3 * max(size.width, size.height))
        t = CATransform3DConcat(CATransform3DConcat(CATransform3DMakeRotation(flip, 0, 1, 0), lens), t)
        t = CATransform3DConcat(CATransform3DMakeRotation(turn, 0, 0, 1), t)
        t = CATransform3DConcat(CATransform3DMakeScale(s, s, 1), t)
        return ProjectionTransform(CATransform3DConcat(CATransform3DMakeTranslation(-size.width / 2, -size.height / 2, 0), t))
    }
    /// The scale at which a picture of shape `aspect`, turned by `a`, just fits a room it fits unturned at scale 1.
    static func fit(_ aspect: CGFloat, turned a: Double, in room: CGSize) -> CGFloat {
        let c = abs(cos(a)), s = abs(sin(a))
        return min(room.width / (aspect * c + s), room.height / (aspect * s + c)) / min(room.width / aspect, room.height)
    }
}

extension AnyTransition {
    /// One part pushes the last along a rail: in from `edge`, out at the other. For a view whose own frame is clipped. No fade.
    static func rail(from edge: Edge) -> AnyTransition {
        let out: Edge = switch edge { case .top: .bottom; case .bottom: .top; case .leading: .trailing; case .trailing: .leading }
        return .asymmetric(insertion: .move(edge: edge), removal: .move(edge: out))
    }
}
