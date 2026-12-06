import LatitudeKit
import SwiftUI

/// A raised round button: glass on a dark side wall `ControlStyle.wall` deep, lit from above. Pressed, it sinks the wall's depth so it
/// sits flush, and `onPress` fires as the finger lands (the click is felt going down, as on a real key).
/// Reduce Motion sinks without the spring; Increase Contrast shows a white rim instead of shading.
struct Keycap: ButtonStyle {
    var lit = false
    var size: CGFloat = 44              // the tools are 52
    var onPress: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed, strong = contrast == .increased, wall = ControlStyle.wall
        configuration.label
            .frame(width: size, height: size)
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
            .scaleEffect(pressed ? ControlStyle.engagedKey : 1)
            .contentShape(Circle())
            .animation(reduceMotion ? nil : pressed ? ControlStyle.press : .spring(response: 0.24, dampingFraction: 0.8),
                       value: pressed)
            .onChange(of: pressed) { _, down in if down { onPress() } }
    }
}

/// The film rail over the readout: the loaded film (or the one under a swipe) between its faded neighbours, on a slim glass capsule
/// drawn 36 pt in its 44 pt touch. A swipe along it, or across the picture, steps through the films with a detent each; a tap on the
/// centre opens the film sheet, on a neighbour steps to it. VoiceOver: an adjustable "Film".
struct FilmRail: View {
    let stock: FilmStock
    var swiping = false                 // films stepping under a swipe, along the rail or across the picture
    var snapshot: () async -> CGImage? = { nil }   // the viewfinder's next frame, developed with the film it is showing
    var previewBelow = false            // the card under the rail, not over it: half open, the fold is just above the rail, so over it the card would straddle it
    let open: () -> Void
    let swipe: (CGFloat?) -> Void       // the drag's width so far, nil when it lifts
    let step: (Int) -> Void

    @Environment(\.uprightDegrees) private var degrees
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var held = false     // a finger on the rail: it grows a little until it lifts
    @State private var stepped = false         // a film just stepped to by a tap: its preview shows for a moment
    @State private var seen: String?           // the film last shown, so the first one does not flash a preview
    @State private var live: CGImage?          // the latest frame for the preview card, while it is up

    private var engaged: Bool { held || swiping || stepped }

    var body: some View {
        let (before, after) = FilmCartridge.neighbours(stock), (band, _) = FilmCartridge.colours(stock.family)
        let sideways = Int(degrees) % 180 != 0
        GeometryReader { geo in
            HStack(spacing: 10) {
                if !sideways { neighbour(before).frame(maxWidth: .infinity, alignment: .leading) }
                HStack(spacing: 6) {
                    Circle().fill(band).frame(width: 7, height: 7)
                    Text(stock.name.uppercased()).font(.system(size: 13, weight: .bold, design: .monospaced)).tracking(0.4)
                        .foregroundStyle(ControlStyle.text).lineLimit(1).minimumScaleFactor(0.6)
                }
                .layoutPriority(1)                                  // the neighbours give way first
                .upright(fit: sideways ? min(0.9, 30 / (8 * CGFloat(max(1, stock.name.count)))) : 1)
                if !sideways { neighbour(after).frame(maxWidth: .infinity, alignment: .trailing) }
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity).frame(height: 36)
            .instrumentGlass(in: .capsule)
            .dynamicTypeSize(...DynamicTypeSize.large)   // one line in a fixed rail; the large content viewer has the name
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
            .onTapGesture(coordinateSpace: .local) { at in
                let third = geo.size.width / 3
                if sideways || (third...(2 * third)).contains(at.x) { open() } else { step(at.x < third ? -1 : 1) }
            }
            .gesture(DragGesture(minimumDistance: 12).onChanged { swipe($0.translation.width) }.onEnded { _ in swipe(nil) })
            .simultaneousGesture(DragGesture(minimumDistance: 0).updating($held) { _, h, _ in h = true })
            .animation(reduceMotion ? nil : ControlStyle.engage) { $0.scaleEffect(engaged ? ControlStyle.engagedRail : 1) }
        }
        // While engaged, the film's look on a card over the rail; the viewfinder behind shows it live.
        .overlay(alignment: previewBelow ? .top : .bottom) {
            if engaged {
                FilmPreviewCard(stock: stock, live: live, compact: previewBelow)
                    .offset(y: previewBelow ? 56 : -56)     // clear of the rail, grown
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.8, anchor: previewBelow ? .top : .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : ControlStyle.engage, value: engaged)
        .task(id: engaged) {
            // While the card is up, about ten fresh frames a second from the viewfinder, each in the film it is showing.
            guard engaged else { live = nil; return }
            while !Task.isCancelled {
                if let frame = await snapshot() { live = frame }
                try? await Task.sleep(for: .milliseconds(90))
            }
        }
        .task(id: stock.id) {
            defer { seen = stock.id }
            guard seen != nil, seen != stock.id, !held, !swiping else { return }
            stepped = true
            try? await Task.sleep(for: .milliseconds(1300))
            stepped = false
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Film")
        .accessibilityValue(stock.name)
        .accessibilityHint("Swipe up or down to change the film. Double-tap to see every film.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open() }
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: step(1)
            case .decrement: step(-1)
            @unknown default: break
            }
        }
        .accessibilityShowsLargeContentViewer { Text(stock.name) }
    }

    private func neighbour(_ s: FilmStock) -> some View {
        Text(s.name.uppercased()).font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundStyle(ControlStyle.muted.opacity(0.7)).lineLimit(1).minimumScaleFactor(0.6)
    }
}

/// The film under a finger on the rail: its look on the drawn scene, its name on its family's band and what it is like. Not touchable.
struct FilmPreviewCard: View {
    let stock: FilmStock
    var live: CGImage? = nil            // the viewfinder's scene in this film; the drawn sample until the first frame comes

    /// The picture's height on the 188 pt card: the frame's own shape, held between 110 and 220 pt.
    static func pictureHeight(_ image: CGImage?) -> CGFloat {
        guard let image, image.width > 0 else { return 128 }
        return min(220, max(110, 188 * CGFloat(image.height) / CGFloat(image.width)))
    }

    private var picture: some View {
        Group {
            if let live { Image(decorative: live, scale: 1).resizable().aspectRatio(contentMode: .fill) } else { FilmSwatch(stock: stock) }
        }
        .frame(width: compact ? 150 : 188, height: compact ? 104 : Self.pictureHeight(live)).clipShape(.rect(cornerRadius: 12, style: .continuous))
        .overlay(alignment: .topLeading) {
            Text(live == nil ? "SAMPLE" : "LIVE").font(.system(size: 9, weight: .bold, design: .monospaced)).tracking(0.6)
                .foregroundStyle(.black).padding(.horizontal, 6).padding(.vertical, 3)
                .background(Color.amber, in: .capsule).padding(8)
        }
    }

    @ViewBuilder private var words: some View {
        let (band, _) = FilmCartridge.colours(stock.family)
        HStack(spacing: 6) {
            Circle().fill(band).frame(width: 8, height: 8)
            Text(stock.name.uppercased()).font(.system(size: 14, weight: .bold, design: .monospaced)).tracking(0.4)
                .foregroundStyle(ControlStyle.text).lineLimit(1).minimumScaleFactor(0.6)
        }
        Text(stock.character).font(.caption).foregroundStyle(ControlStyle.muted).lineLimit(compact ? 4 : 2)
            .fixedSize(horizontal: false, vertical: true)
    }

    var compact = false                 // half open, under the rail: picture beside the words, short enough to stay off the dial

    var body: some View {
        let layout = compact ? AnyLayout(HStackLayout(alignment: .center, spacing: 10)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
        layout {
            picture
            VStack(alignment: .leading, spacing: 6) { words }
                .frame(width: compact ? 150 : 188, alignment: .leading)
        }
        .padding(10)
        .instrumentGlass(in: .rect(cornerRadius: 20))
        .dynamicTypeSize(...DynamicTypeSize.large)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The films in order, for the sideways swipe along the film rail or across the picture: which film a swipe lands on, and its neighbours.
enum FilmCartridge {
    static let stride: CGFloat = 26   // points of swipe per film

    /// The film a swipe of `distance` points lands on from `stock`, one film every `stride` points, round the list both ways.
    static func film(from stock: FilmStock, by distance: CGFloat) -> FilmStock {
        let all = FilmStock.all, at = all.firstIndex { $0.id == stock.id } ?? 0
        let steps = Int((distance / stride).rounded(.towardZero))
        return all[((at + steps) % all.count + all.count) % all.count]
    }

    /// The neighbours the film rail shows either side of a film: the one before it and the one after it.
    static func neighbours(_ stock: FilmStock) -> (FilmStock, FilmStock) { (film(from: stock, by: -stride), film(from: stock, by: stride)) }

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
