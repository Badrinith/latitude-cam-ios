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
                    if reduceTransparency {
                        Circle().fill(lit ? Color.amber : ControlStyle.plate)
                    } else if lit {
                        Color.clear.glassEffect(.lit, in: .circle)        // the glass itself tinted amber
                    } else {
                        Color.clear.glassEffect(.instrument, in: .circle)
                        Circle().fill(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom))
                    }
                    Circle().inset(by: 1).stroke(LinearGradient(colors: [.white.opacity(0.6), .clear], startPoint: .top, endPoint: .center), lineWidth: 1)
                    Circle().strokeBorder(strong ? ControlStyle.text : .white.opacity(0.2), lineWidth: strong ? ControlStyle.contrastEdge : 1)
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
            .contentShape(Circle())
            .animation(reduceMotion ? nil : pressed ? ControlStyle.press : .spring(response: 0.24, dampingFraction: 0.8),
                       value: pressed)
            .onChange(of: pressed) { _, down in if down { onPress() } }
    }
}

/// The films in order, for the sideways swipe across the picture: which film a swipe lands on, and the ribbon shown while it runs.
/// (The cartridge that once stood with the tools is gone: the film changes from the pill or by swiping the picture.)
enum FilmCartridge {
    static let stride: CGFloat = 26   // points of swipe per film

    /// The film a swipe of `distance` points lands on from `stock`, one film every `stride` points, round the list both ways.
    static func film(from stock: FilmStock, by distance: CGFloat) -> FilmStock {
        let all = FilmStock.all, at = all.firstIndex { $0.id == stock.id } ?? 0
        let steps = Int((distance / stride).rounded(.towardZero))
        return all[((at + steps) % all.count + all.count) % all.count]
    }

    /// The strip shown while swiping through the films, across the picture: the film under the finger, its family
    /// on its band colour over its name, with the film before it and the one after it faded either side.
    @MainActor static func ribbon(_ stock: FilmStock) -> some View {
        let (band, ink) = colours(stock.family)
        let neighbour = { (s: FilmStock) in
            Text(s.name.uppercased()).font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(.white)
                .lineLimit(1).fixedSize().opacity(0.35)
        }
        let current = VStack(spacing: 4) {
            Text(stock.family.rawValue.uppercased()).font(.system(size: 9, weight: .heavy, design: .monospaced)).tracking(0.8)
                .foregroundStyle(ink).padding(.horizontal, 7).padding(.vertical, 3).background(Capsule().fill(band))
            Text(stock.name.uppercased()).font(.system(size: 15, weight: .bold, design: .monospaced)).foregroundStyle(.white)
        }
        .fixedSize()
        return HStack(spacing: 16) {
            neighbour(film(from: stock, by: -stride))
            current
            neighbour(film(from: stock, by: stride))
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .upright()
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.black.opacity(0.72)))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.15), lineWidth: 1))
        .accessibilityHidden(true)   // VoiceOver hears the film from the pill's value
    }

    /// The band colour a family, and the ink that reads on it.
    static func colours(_ family: FilmFamily) -> (Color, Color) {
        switch family {
        case .negative: (.amber, .black)
        case .cinema: (Color(hex: 0xE5484D), .white)
        case .slide: (Color(hex: 0x3D7FE0), .white)
        case .blackAndWhite: (Color(hex: 0xF2F2F2), .black)
        case .instant: (Color(hex: 0xF1E3C2), .black)
        }
    }
}
