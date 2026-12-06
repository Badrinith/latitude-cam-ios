import LatitudeKit
import SwiftUI

/// One of the five keys: its name over the value the camera is using, a mark in the corner when that value is not a set one,
/// its state mark under the value, lit amber glass while the dial turns it. A tap lights it.
struct KeyView: View {
    let face: KeyFace
    var scale: CGFloat = 1                    // the key's height over 44 pt: on a large dial the key, and its type, grow with the dial
    let action: () -> Void
    var adjust: (Int) -> Void = { _ in }      // VoiceOver's swipe up or down: lights the key and turns it a stop

    @Environment(\.uprightDegrees) private var degrees
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    /// Where the finger is on the key while it is down, for the contact light; nil when no finger is down.
    @GestureState private var contact: CGPoint?

    fileprivate static let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)   // a capsule at 44 tall, as the mockup draws the keys

    var body: some View {
        Button(action: action) { label }
            .buttonStyle(KeyPress(contact: contact))
            .simultaneousGesture(DragGesture(minimumDistance: 0).updating($contact) { value, contact, _ in contact = value.location })
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: face.isLit)
            .accessibilityLabel(ControlStyle.fullName(face.name))
            .accessibilityValue([ControlStyle.spoken(face.value, focus: face.name == "FOCUS"), ControlStyle.spoken(face.mark)].compactMap { $0 }.joined(separator: ", "))
            .accessibilityAddTraits(face.isLit ? .isSelected : [])
            .accessibilityHint("Swipe up or down to change it.")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: adjust(1)
                case .decrement: adjust(-1)
                @unknown default: break
                }
            }
            .contentShape(Circle())
    }

    /// One layout for every key, mark or none: the name, the value, and the state mark (AUTO, HELD, FIXED, CARD) in small caps under it.
    /// The mark line is always laid out, so the name and value never move.
    private var label: some View {
        let lit = face.isLit, strong = contrast == .increased
        let ink: Color = lit ? .onAmber : ControlStyle.text
        let quiet: Color = lit ? Color.onAmber.opacity(strong ? 1 : 0.7) : strong ? ControlStyle.text : ControlStyle.muted
        // A lit fixed key leaves FIXED to the dial, which says it under the value.
        let mark = lit && face.mark == .fixed ? nil : ControlStyle.markText(for: face)
        return VStack(spacing: 1) {
            Text(["SHUTTER": "SPEED", "APERTURE": "ƒ"][face.name] ?? face.name)   // as the mockup prints them
                .font(.system(size: 8 * scale, weight: .semibold, design: .monospaced))
                .tracking(0.4)
                .opacity(0.8)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, -2)              // the name may use 4 pt margins; "APERTURE" on a 44 pt key needs them
            // Shrinks to 80% rather than running edge to edge; white balance keeps its small "K", as the dial does.
            ViewThatFits(in: .horizontal) {
                ForEach([13, 11.7, 10.4], id: \.self) { size in
                    ControlStyle.valueText(face.value, size: size * scale, weight: .semibold)
                }
                ControlStyle.valueText(face.value, size: 10.4 * scale, weight: .semibold).minimumScaleFactor(0.7)
            }
            .foregroundStyle(face.mark == .fixed && !lit ? quiet : ink)    // a fixed value is not set here: muted
            HStack(spacing: 1.5) {
                if face.mark == .held { Image(systemName: "lock.fill").font(.system(size: 5 * scale, weight: .bold)) }
                Text(mark ?? " ").font(.system(size: 6.5 * scale, weight: .bold, design: .monospaced)).tracking(0.6)
            }
            .foregroundStyle(quiet)
            .opacity(mark == nil ? 0 : 1)
        }
        .lineLimit(1)
        .upright(fit: 0.8)                                     // name, value and mark turn together; on its side 0.8 keeps "APERTURE" inside the key
        .padding(.horizontal, 6)
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { KeyPlate(isLit: face.isLit) }
        .contentShape(Circle())                                // on the corner dial the keys' square frames overlap; the touch goes to the key under the finger
        .dynamicTypeSize(...DynamicTypeSize.large)   // the key is 44 pt tall: larger sizes would clip; the large content viewer reads it
        .accessibilityShowsLargeContentViewer { Text("\(face.name) \(face.value)") }
    }
}

/// The key's glass. Lit from above: a bright top edge fading by mid-height, a dark lower bevel, and a tight contact shadow that shows
/// on dark glass. Pressed, the key sits on the surface, so the shadow collapses to a 1 pt contact line.
/// Under Reduce Transparency the glass becomes a solid plate but the edges and rims stay.
private struct KeyPlate: View {
    let isLit: Bool

    @Environment(\.keyIsPressed) private var pressed
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = KeyView.shape
        let strong = contrast == .increased
        ZStack {
            // The side wall, seen below the face while the key is up; the pressed key has sunk onto it.
            shape.fill(LinearGradient(colors: [isLit ? Color.amberDeep : Color(hex: 0x2A2C31), isLit ? Color(hex: 0x5A3208) : Color(hex: 0x0B0C0E)],
                                      startPoint: .top, endPoint: .bottom))
                .offset(y: pressed ? 0 : ControlStyle.wall)
            // Lit, the glass itself is tinted amber, not a fill under it; Reduce Transparency makes either a solid plate.
            if reduceTransparency {
                shape.fill(isLit ? Color.amber : ControlStyle.plate)
            } else {
                Color.clear.glassEffect(isLit ? .lit : .instrument, in: shape)
            }
            if !isLit && !reduceTransparency {
                shape.fill(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom))
            }
            // The inner top highlight, and the lower bevel with a half-point shade under it.
            shape.inset(by: 1).stroke(LinearGradient(colors: [.white.opacity(isLit ? 0.75 : 0.55), .clear],
                                                     startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.45)), lineWidth: 1)
            if !strong {
                shape.inset(by: 1).stroke(LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: UnitPoint(x: 0.5, y: 0.6),
                                                         endPoint: .bottom), lineWidth: 1)
                shape.inset(by: 1.75).stroke(LinearGradient(colors: [.clear, .black.opacity(0.2)], startPoint: UnitPoint(x: 0.5, y: 0.75),
                                                            endPoint: .bottom), lineWidth: 0.5)
            }
            if strong {
                shape.strokeBorder(ControlStyle.text, lineWidth: ControlStyle.contrastEdge)
            } else if isLit && scheme == .light {
                shape.strokeBorder(ControlStyle.text, lineWidth: ControlStyle.edge)     // amber glass on a light page is only 1.55:1
            } else {
                shape.strokeBorder(isLit ? Color(hex: 0xFFE6C4).opacity(0.8) : .white.opacity(0.18), lineWidth: 1)
            }
        }
        .outerShadow(shape, color: strong ? nil : pressed ? .black.opacity(0.5) : isLit ? Color.amberDeep.opacity(0.45) : .black.opacity(0.55),
                     radius: pressed ? 1 : isLit ? 13 : 6, y: pressed ? 1 : isLit ? 8 : 3)
    }
}

/// Pressed: the key sinks its 3 pt side wall into the surface and to 92% on a firm spring, and comes back a little faster; with Reduce Motion it
/// sinks without the spring. While down its bevel turns inward (dark at the top inside, an inner shadow from above) and a soft light
/// sits under the finger. Increase Contrast says pressed with a 2 pt white inner rim instead.
private struct KeyPress: ButtonStyle {
    let contact: CGPoint?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .environment(\.keyIsPressed, pressed)
            .overlay { if pressed { PressedDepth(shape: KeyView.shape, contact: contact, strong: contrast == .increased) } }
            .scaleEffect(pressed ? ControlStyle.engagedKey : 1)          // held, the key rises a little to meet the finger
            .offset(y: pressed ? ControlStyle.pressDepth : 0)
            .animation(reduceMotion ? nil : pressed ? ControlStyle.press : .spring(response: 0.22, dampingFraction: 0.8),
                       value: pressed)
    }
}

extension EnvironmentValues {
    /// True while a key's button is held down, so its plate can collapse its shadow.
    @Entry fileprivate var keyIsPressed = false
}
