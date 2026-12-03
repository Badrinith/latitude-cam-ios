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

    private var label: some View {
        let ink = face.isLit ? Self.ink : .white
        return VStack(spacing: 1) {
            Text(face.name)
                .font(.system(size: 8, weight: .semibold, design: .monospaced))
                .tracking(0.4)
                .opacity(0.8)
            Text(face.value)
                .font(.system(size: 13, weight: .semibold, design: .monospaced).monospacedDigit())
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(.horizontal, 4)
        .padding(.top, face.mark == .none ? 0 : 7)    // room for the mark above the name
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) {
            if let mark = ControlStyle.markText(face.mark) {
                Text(mark)
                    .font(.system(size: 6, weight: .bold, design: .monospaced))
                    .foregroundStyle(face.isLit ? Self.ink.opacity(0.75) : Color.amber)
                    .tracking(0.3)
                    .padding(.top, 5)
                    .padding(.trailing, 11)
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
                                                 .init(color: .amberDeep, location: 1)], startPoint: .top, endPoint: .bottom)
                    .shadow(.inner(color: .white.opacity(0.75), radius: 0, y: 1)))
            } else if !reduceTransparency {
                shape.fill(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom)
                    .shadow(.inner(color: .white.opacity(0.4), radius: 0, y: 1)))
            }
            shape.strokeBorder(strong ? .white : face.isLit ? Color(hex: 0xFFE6C4).opacity(0.8) : .white.opacity(0.18), lineWidth: 1)
        }
        .outerShadow(shape, color: strong ? .clear : face.isLit ? Color.amberDeep.opacity(0.45) : .black.opacity(0.4),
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
