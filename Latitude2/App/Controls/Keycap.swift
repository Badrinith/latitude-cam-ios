import LatitudeKit
import SwiftUI

/// A raised round button: glass on a dark side wall `ControlStyle.wall` deep, lit from above. Pressed, it sinks the wall's depth so it
/// sits flush, and `onPress` fires as the finger lands (the click is felt going down, as on a real key).
/// Reduce Motion sinks without the spring; Increase Contrast shows a white rim instead of shading.
struct Keycap: ButtonStyle {
    var lit = false
    var onPress: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed, strong = contrast == .increased, wall = ControlStyle.wall
        configuration.label
            .frame(width: 44, height: 44)
            .background {
                ZStack {
                    if reduceTransparency || lit {
                        Circle().fill(lit ? Color.white : ControlStyle.plate)
                    } else {
                        Color.clear.glassEffect(.instrument, in: .circle)
                        Circle().fill(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom))
                    }
                    Circle().inset(by: 1).stroke(LinearGradient(colors: [.white.opacity(0.6), .clear], startPoint: .top, endPoint: .center), lineWidth: 1)
                    Circle().strokeBorder(strong ? .white : .white.opacity(0.2), lineWidth: 1)
                }
            }
            .overlay { if pressed { PressedDepth(shape: Circle(), contact: nil, strong: strong) } }
            .offset(y: pressed ? wall : 0)
            .background {
                // The side wall, seen below the face; hidden under it when pressed.
                Circle().fill(LinearGradient(colors: [Color(hex: 0x2A2C31), Color(hex: 0x0B0C0E)], startPoint: .top, endPoint: .bottom))
                    .overlay(Circle().strokeBorder(.black.opacity(0.6), lineWidth: 0.5))
                    .offset(y: wall)
                    .outerShadow(Circle(), color: strong ? nil : .black.opacity(pressed ? 0.4 : 0.6), radius: pressed ? 1.5 : 5, y: wall + (pressed ? 0.5 : 2.5))
            }
            .scaleEffect(pressed ? 0.96 : 1)
            .animation(reduceMotion ? nil : pressed ? .spring(response: 0.2, dampingFraction: 0.7) : .spring(response: 0.24, dampingFraction: 0.8),
                       value: pressed)
            .onChange(of: pressed) { _, down in if down { onPress() } }
    }
}

/// The film key: the loaded film's name over its speed, like the end of a canister, with a rim in the family's colour.
/// A tap opens the film sheet.
struct FilmKey: View {
    let stock: FilmStock
    let onPress: () -> Void
    let action: () -> Void

    var body: some View {
        let words = stock.name.uppercased().split(separator: " ").map(String.init)
        Button(action: action) {
            VStack(spacing: 0) {
                Text(words.dropLast().joined(separator: " "))
                    .font(.system(size: 7.5, weight: .bold, design: .monospaced)).tracking(0.3)
                    .opacity(0.8)
                Text(words.last ?? "")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced)).monospacedDigit()
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            .padding(.horizontal, 5)
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .overlay { Circle().inset(by: 3).strokeBorder(Self.rim(stock.family).opacity(0.85), lineWidth: 2) }
        }
        .buttonStyle(Keycap(onPress: onPress))
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityLabel("Film")
        .accessibilityValue(stock.name)
        .accessibilityHint("Double-tap to choose the film.")
        .accessibilityShowsLargeContentViewer { Text(stock.name) }
    }

    /// The canister rim: one colour a family, so the family reads at a glance.
    static func rim(_ family: FilmFamily) -> Color {
        switch family {
        case .negative: .amber
        case .cinema: Color(hex: 0xE5484D)
        case .slide: Color(hex: 0x4C9AFF)
        case .blackAndWhite: .white
        case .instant: Color(hex: 0xF1E3C2)
        }
    }
}
