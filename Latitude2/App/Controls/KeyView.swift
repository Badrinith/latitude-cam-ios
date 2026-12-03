import LatitudeKit
import SwiftUI

/// One of the five keys: its name over the value the camera is using, a mark in the corner when that value is not a set one,
/// lit amber while the dial turns it. A tap lights it.
struct KeyView: View {
    let face: KeyFace
    var scale: CGFloat = 1                    // the key's height over 44 pt: on a large dial the key, and its type, grow with the dial
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private static let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
    private static let ink = Color(hex: 0x1C1305)

    var body: some View {
        Button(action: action) { label }
            .buttonStyle(KeyPress())
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: face.isLit)
            .accessibilityLabel(ControlStyle.fullName(face.name))
            .accessibilityValue([ControlStyle.spoken(face.value, focus: face.name == "FOCUS"), ControlStyle.spoken(face.mark)].compactMap { $0 }.joined(separator: ", "))
            .accessibilityAddTraits(face.isLit ? .isSelected : [])
    }

    /// One layout for every key, mark or none: the name and value never move; the mark sits in the top-right corner above them.
    private var label: some View {
        let ink = face.isLit ? Self.ink : .white
        return VStack(spacing: 1) {
            Text(face.name)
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
        }
        .lineLimit(1)
        .padding(.horizontal, 6)
        .offset(y: 3.5 * scale)                                // the same on every key, mark or none: 3 pt clear under a corner mark
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) {
            // A lit fixed key leaves FIXED to the dial, which says it under the value.
            if let mark = ControlStyle.markText(for: face), !(face.isLit && face.mark == .fixed) {
                Text(mark)
                    .font(.system(size: 6.5 * scale, weight: .bold, design: .monospaced))
                    .tracking(0.6)
                    // Amber belongs to the lit key alone; under Increase Contrast the honesty marks go full strength.
                    .foregroundStyle(face.isLit ? Self.ink.opacity(contrast == .increased ? 1 : 0.6) : .white.opacity(contrast == .increased ? 1 : 0.55))
                    .padding(.top, 3)
                    .padding(.trailing, 9)
            }
        }
        .background { plate }
        .contentShape(Self.shape)
        .dynamicTypeSize(...DynamicTypeSize.large)   // the key is 44 pt tall: larger sizes would clip; the large content viewer reads it
        .accessibilityShowsLargeContentViewer { Text("\(face.name) \(face.value)") }
    }

    /// Lit from above: a bright top edge fading by mid-height, a dark lower bevel, and a tight contact shadow that shows on dark glass.
    /// Under Reduce Transparency the glass becomes a solid plate but the edges and rims stay.
    @ViewBuilder private var plate: some View {
        let shape = Self.shape
        let strong = contrast == .increased
        ZStack {
            if reduceTransparency {
                shape.fill(ControlStyle.plate)
            } else {
                Color.clear.glassEffect(.instrument, in: shape)
            }
            if face.isLit {
                shape.fill(LinearGradient(stops: [.init(color: Color(hex: 0xFFC98A), location: 0), .init(color: .amber, location: 0.4),
                                                 .init(color: .amberDeep, location: 1)], startPoint: .top, endPoint: .bottom))
            } else if !reduceTransparency {
                shape.fill(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom))
            }
            // The inner top highlight, and the lower bevel with a half-point shade under it.
            shape.inset(by: 1).stroke(LinearGradient(colors: [.white.opacity(face.isLit ? 0.75 : 0.55), .clear],
                                                     startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.45)), lineWidth: 1)
            if !strong {
                shape.inset(by: 1).stroke(LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: UnitPoint(x: 0.5, y: 0.6),
                                                         endPoint: .bottom), lineWidth: 1)
                shape.inset(by: 1.75).stroke(LinearGradient(colors: [.clear, .black.opacity(0.2)], startPoint: UnitPoint(x: 0.5, y: 0.75),
                                                            endPoint: .bottom), lineWidth: 0.5)
            }
            shape.strokeBorder(strong ? .white : face.isLit ? Color(hex: 0xFFE6C4).opacity(0.8) : .white.opacity(0.18), lineWidth: 1)
        }
        .outerShadow(shape, color: strong ? nil : face.isLit ? Color.amberDeep.opacity(0.45) : .black.opacity(0.55),
                     radius: face.isLit ? 13 : 6, y: face.isLit ? 8 : 3)
    }
}

/// Pressed: the key sinks to 92% on a firm spring, and comes back a little faster; with Reduce Motion it sinks without the spring.
private struct KeyPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(reduceMotion ? nil : configuration.isPressed ? .spring(response: 0.28, dampingFraction: 0.72)
                                                                    : .spring(response: 0.22, dampingFraction: 0.8),
                       value: configuration.isPressed)
    }
}
