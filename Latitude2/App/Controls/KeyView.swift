import LatitudeKit
import SwiftUI

/// One of the five keys: its name over the value the camera is using, a mark in the corner when that value is not a set one,
/// lit amber while the dial turns it. A tap lights it.
struct KeyView: View {
    let face: KeyFace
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
            .accessibilityValue([ControlStyle.spoken(face.value), ControlStyle.spoken(face.mark)].compactMap { $0 }.joined(separator: ", "))
            .accessibilityAddTraits(face.isLit ? .isSelected : [])
    }

    /// One layout for every key, mark or none: the name and value never move; the mark sits in the top-right corner above them.
    private var label: some View {
        let ink = face.isLit ? Self.ink : .white
        return VStack(spacing: 1) {
            Text(face.name)
                .font(.system(size: 8, weight: .semibold, design: .monospaced))
                .tracking(0.4)
                .opacity(0.8)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, -2)              // the name may use 4 pt margins; "APERTURE" on a 44 pt key needs them
            // Shrinks to 80%, then (white balance) loses its "K", rather than running edge to edge.
            ViewThatFits(in: .horizontal) {
                ForEach([13, 11.7, 10.4], id: \.self) { size in
                    Text(face.value).font(.system(size: size, weight: .semibold, design: .monospaced).monospacedDigit())
                }
                Text(face.value.hasSuffix("K") ? String(face.value.dropLast()) : face.value)
                    .font(.system(size: 10.4, weight: .semibold, design: .monospaced).monospacedDigit())
                    .minimumScaleFactor(0.8)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 6)
        .offset(y: 2)
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) {
            if let mark = ControlStyle.markText(for: face) {
                Text(mark)
                    .font(.system(size: 6, weight: .bold, design: .monospaced))
                    .tracking(0.3)
                    .foregroundStyle(face.isLit ? Self.ink.opacity(0.75) : Color.amber)
                    .padding(.top, 3.5)
                    .padding(.trailing, 10)
            }
        }
        .background { plate }
        .contentShape(Self.shape)
        .dynamicTypeSize(...DynamicTypeSize.large)   // the key is 44 pt tall: larger sizes would clip; the large content viewer reads it
        .accessibilityShowsLargeContentViewer { Text("\(face.name) \(face.value)") }
    }

    @ViewBuilder private var plate: some View {
        let shape = Self.shape
        let strong = contrast == .increased
        ZStack {
            if reduceTransparency {
                shape.fill(ControlStyle.plate)
            } else {
                Color.clear.glassEffect(.smoked, in: shape)
            }
            if face.isLit {
                shape.fill(LinearGradient(stops: [.init(color: Color(hex: 0xFFC98A), location: 0), .init(color: .amber, location: 0.4),
                                                 .init(color: .amberDeep, location: 1)], startPoint: .top, endPoint: .bottom))
            } else if !reduceTransparency {
                shape.fill(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom))
            }
            if face.isLit || !reduceTransparency {
                // The inner top highlight: a 1 pt line just inside the rim, fading out down the sides.
                shape.inset(by: 1).stroke(LinearGradient(colors: [.white.opacity(face.isLit ? 0.75 : 0.4), .clear],
                                                         startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.3)), lineWidth: 1)
            }
            shape.strokeBorder(strong ? .white : face.isLit ? Color(hex: 0xFFE6C4).opacity(0.8) : .white.opacity(0.18), lineWidth: 1)
        }
        .outerShadow(shape, color: strong ? nil : face.isLit ? Color.amberDeep.opacity(0.45) : .black.opacity(0.4),
                     radius: face.isLit ? 13 : 10, y: 8)
    }
}

/// Pressed: the key sinks to 92% on a lively spring; with Reduce Motion it sinks without the spring.
private struct KeyPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.55), value: configuration.isPressed)
    }
}
