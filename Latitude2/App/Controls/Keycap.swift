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

/// The film cartridge: the loaded film's box end, its speed on a band in the family's colour over its name. Swipe along it to
/// run through the films (each one shows in the viewfinder as it passes, named with its family above the cartridge, and loads when
/// the finger lifts); a tap opens the film sheet.
/// Raised on a side wall like the other keys, and sinks flush while the finger is down.
struct FilmCartridge: View {
    let stock: FilmStock                      // the loaded film
    let vertical: Bool                        // in a column (swipe up and down) or along a row (swipe left and right)
    let onDown: () -> Void                    // the finger lands
    let onStep: (FilmStock) -> Void           // the swipe reaches another film
    let onPick: (FilmStock) -> Void           // the finger lifts on a film other than the loaded one
    let onTap: () -> Void
    var onLift: () -> Void = {}               // the swipe ends, picked or not: the screen takes its film ribbon down

    @GestureState private var down = false
    @State private var passing: FilmStock?    // the film under the finger while swiping
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    static let stride: CGFloat = 26   // points of swipe per film

    var body: some View {
        let shown = passing ?? stock, shape = RoundedRectangle(cornerRadius: 10, style: .continuous), wall = ControlStyle.wall
        ZStack {
            Self.face(shown, vertical: vertical)
                .id(shown.id)
                .transition(reduceMotion ? .identity : .push(from: vertical ? .bottom : .trailing))
        }
        .clipShape(shape)
        .overlay { shape.inset(by: 0.5).stroke(LinearGradient(colors: [.white.opacity(0.5), .clear], startPoint: .top, endPoint: .center), lineWidth: 1) }
        .overlay { shape.strokeBorder(contrast == .increased ? .white : .black.opacity(0.5), lineWidth: 1) }
        .overlay { if down { shape.fill(.black.opacity(0.18)) } }
        .offset(y: down ? wall : 0)
        .background {
            shape.fill(LinearGradient(colors: [Color(hex: 0x2A2C31), Color(hex: 0x0B0C0E)], startPoint: .top, endPoint: .bottom))
                .offset(y: wall)
                .outerShadow(shape, color: contrast == .increased ? nil : .black.opacity(down ? 0.4 : 0.6), radius: down ? 1.5 : 5, y: wall + (down ? 0.5 : 2.5))
        }
        .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.75), value: down)
        .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: shown.id)
        .contentShape(shape)
        .gesture(DragGesture(minimumDistance: 0)
            .updating($down) { _, d, _ in d = true }
            .onChanged { v in
                let next = Self.film(from: stock, by: vertical ? -v.translation.height : -v.translation.width)
                if next.id != shown.id { passing = next; onStep(next) }
            }
            .onEnded { v in
                let moved = hypot(v.translation.width, v.translation.height)
                if moved < 8 { onTap() } else if let p = passing, p.id != stock.id { onPick(p) }
                passing = nil
                onLift()
            })
        .onChange(of: down) { _, d in if d { onDown() } }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Film")
        .accessibilityValue(stock.name)
        .accessibilityHint("Swipe up or down to change the film. Double-tap to choose it from the list.")
        .accessibilityAdjustableAction { d in onPick(Self.film(from: stock, by: d == .increment ? Self.stride : -Self.stride)) }
        .accessibilityAction { onTap() }
        .accessibilityShowsLargeContentViewer { Text(stock.name) }
    }

    /// The film a swipe of `distance` points lands on from `stock`, one film every `stride` points, round the list both ways.
    static func film(from stock: FilmStock, by distance: CGFloat) -> FilmStock {
        let all = FilmStock.all, at = all.firstIndex { $0.id == stock.id } ?? 0
        let steps = Int((distance / stride).rounded(.towardZero))
        return all[((at + steps) % all.count + all.count) % all.count]
    }

    /// The box end: the speed (the name's last word) on the family band, the rest of the name and the family under it, and a hint of the swipe.
    private static func face(_ stock: FilmStock, vertical: Bool) -> some View {
        let words = stock.name.uppercased().split(separator: " ").map(String.init)
        let (band, ink) = colours(stock.family)
        let speed = Text(words.last ?? "").font(.system(size: 20, weight: .heavy, design: .monospaced)).foregroundStyle(ink)
            .lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, 4)
        let name = Text(words.dropLast().joined(separator: " ")).font(.system(size: 10, weight: .heavy, design: .rounded)).tracking(0.4)
            .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.5)
        let family = Text(short(stock.family)).font(.system(size: 7, weight: .bold, design: .monospaced)).tracking(0.6)
            .foregroundStyle(band).lineLimit(1).minimumScaleFactor(0.7)
        let body = LinearGradient(colors: [Color(hex: 0x24262B), Color(hex: 0x111214)], startPoint: .top, endPoint: .bottom)
        let bandFill = LinearGradient(colors: [band, band.opacity(0.82)], startPoint: .top, endPoint: .bottom)
        return Group {
            if vertical {
                VStack(spacing: 0) {
                    speed.upright(fit: 0.9).frame(maxWidth: .infinity).frame(height: 40).background(bandFill)
                    Rectangle().fill(band.opacity(0.6)).frame(height: 2).padding(.top, 2)
                    VStack(spacing: 3) { name; family }.upright(fit: 0.9).padding(.horizontal, 4).frame(maxHeight: .infinity)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(.white.opacity(0.4))
                        .padding(.bottom, 6)
                }
            } else {
                HStack(spacing: 0) {
                    speed.upright(fit: 0.9).frame(width: 44).frame(maxHeight: .infinity).background(bandFill)
                    Rectangle().fill(band.opacity(0.6)).frame(width: 2).padding(.leading, 2)
                    VStack(spacing: 3) { name; family }.upright(fit: 0.65).padding(.horizontal, 4).frame(maxWidth: .infinity)
                    Image(systemName: "chevron.left.chevron.right").font(.system(size: 8, weight: .bold)).foregroundStyle(.white.opacity(0.4))
                        .padding(.trailing, 6)
                }
            }
        }
        .background(body)
    }

    /// The strip shown while swiping through the films, on the cartridge or across the picture: the film under the finger, its family
    /// on its band colour over its name, with the film before it and the one after it faded either side, in the swipe's direction.
    static func ribbon(_ stock: FilmStock, vertical: Bool) -> some View {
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
        let strip = vertical ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 16))
        return strip {
            neighbour(film(from: stock, by: -stride))
            current
            neighbour(film(from: stock, by: stride))
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .upright()
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.black.opacity(0.72)))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.15), lineWidth: 1))
        .accessibilityHidden(true)   // VoiceOver hears the film from the cartridge's value
    }

    /// The family as the box end says it.
    static func short(_ family: FilmFamily) -> String {
        switch family {
        case .negative: "NEGATIVE"
        case .cinema: "CINEMA"
        case .slide: "SLIDE"
        case .blackAndWhite: "B&W"
        case .instant: "INSTANT"
        }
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
