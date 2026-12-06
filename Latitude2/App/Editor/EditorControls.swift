import LatitudeKit
import SwiftUI
import UIKit

/// The editor's groups of tools, in the mockup's order. The mockup's later eight groups come in later phases.
enum EditorGroup: CaseIterable {
    case film, light, curve, colour, mixer, grade, detail, optics, crop, effects

    var title: String {
        switch self {
        case .film: "Film"
        case .light: "Light"
        case .curve: "Curve"
        case .colour: "Colour"
        case .mixer: "Mixer"
        case .grade: "Grade"
        case .detail: "Detail"
        case .optics: "Optics"
        case .crop: "Crop"
        case .effects: "Effects"
        }
    }
}

/// One slider's worth of a recipe.
struct Tool {
    let label: String
    let key: WritableKeyPath<Recipe, Double>
    let range: ClosedRange<Double>
    let step: Double
    /// VoiceOver: what the slider does, where the label alone cannot say.
    var hint: String?

    /// The group's sliders. Curve has none; Colour's temperature is drawn on its own above these, as it may be "as shot".
    static func tools(_ g: EditorGroup) -> [Tool] {
        func signed(_ label: String, _ key: WritableKeyPath<Recipe, Double>) -> Tool { Tool(label: label, key: key, range: -1...1, step: 0.01) }
        switch g {
        case .film:
            return [Tool(label: "Strength", key: \.film.strength, range: 0...1, step: 0.01),
                    Tool(label: "Grain", key: \.film.grain, range: 0...1, step: 0.01),
                    Tool(label: "Grain size", key: \.film.grainSize, range: 0...1, step: 0.01),
                    Tool(label: "Fade", key: \.film.fade, range: 0...1, step: 0.01),
                    Tool(label: "Push", key: \.film.push, range: -2...2, step: 1.0 / 3)]
        case .light:
            return [Tool(label: "Exposure", key: \.exposure, range: -3...3, step: 0.05),
                    signed("Contrast", \.contrast), signed("Highlights", \.highlights), signed("Shadows", \.shadows),
                    signed("Whites", \.whites), signed("Blacks", \.blacks)]
        case .curve, .mixer:
            return []
        case .colour:
            return [signed("Tint", \.tint), signed("Vibrance", \.vibrance), signed("Saturation", \.saturation)]
        case .grade:
            return [signed("Balance", \.grade.balance)]
        case .detail:
            return [Tool(label: "Sharpen", key: \.detail.sharpen, range: 0...1, step: 0.01),
                    signed("Clarity", \.detail.clarity), signed("Texture", \.detail.texture), signed("Dehaze", \.detail.dehaze),
                    Tool(label: "Noise reduction", key: \.detail.noise, range: 0...1, step: 0.01),
                    Tool(label: "Colour noise", key: \.detail.colourNoise, range: 0...1, step: 0.01)]
        case .optics:
            return [Tool(label: "Fringe removal", key: \.optics.fringe, range: 0...1, step: 0.01),
                    signed("Distortion", \.optics.distortion), signed("Vignette", \.optics.vignette),
                    Tool(label: "Midpoint", key: \.optics.midpoint, range: 0...1, step: 0.01)]
        case .crop:
            // The signs follow CropGeometry's perspective.
            return [Tool(label: "Straighten", key: \.crop.straighten, range: -45...45, step: 0.1),
                    Tool(label: "Vertical", key: \.crop.vertical, range: -1...1, step: 0.01, hint: "Higher widens the top."),
                    Tool(label: "Horizontal", key: \.crop.horizontal, range: -1...1, step: 0.01, hint: "Higher makes the right edge taller.")]
        case .effects:
            return [Tool(label: "Light leak", key: \.effects.leak, range: 0...1, step: 0.01),
                    Tool(label: "Dust and scratches", key: \.effects.dust, range: 0...1, step: 0.01),
                    Tool(label: "Glow", key: \.effects.glow, range: 0...1, step: 0.01)]
        }
    }

    /// The mixer's three sliders for one band; the panel builds them as the band changes.
    static func mixer(_ band: MixerBand) -> [Tool] {
        [Tool(label: "Hue", key: \.mixer[band].hue, range: -1...1, step: 0.01),
         Tool(label: "Saturation", key: \.mixer[band].saturation, range: -1...1, step: 0.01),
         Tool(label: "Brightness", key: \.mixer[band].brightness, range: -1...1, step: 0.01)]
    }

    /// Exposure in stops ("+0.35"), push in thirds of a stop ("+1⅓"), strength and fade in percent ("100%"), the rest out of
    /// 100 ("+12", "18").
    static func readout(_ v: Double, _ t: Tool) -> String {
        let v = min(max(v, t.range.lowerBound), t.range.upperBound)   // a recipe file may hold any finite value; Int() traps on a huge one
        if t.key == \Recipe.exposure {
            let r = (v * 100).rounded() / 100
            return sign(r) + String(format: "%.2f", abs(r))
        }
        if t.key == \Recipe.film.push {
            let thirds = Int((v * 3).rounded()), whole = abs(thirds) / 3
            let s = (whole > 0 ? "\(whole)" : "") + ["", "⅓", "⅔"][abs(thirds) % 3]
            return thirds == 0 ? "0" : sign(Double(thirds)) + s
        }
        if t.key == \Recipe.crop.straighten {
            let r = (v * 10).rounded() / 10
            return sign(r) + String(format: "%.1f", abs(r)) + "°"
        }
        let n = Int((v * 100).rounded())
        if t.key == \Recipe.film.strength || t.key == \Recipe.film.fade { return "\(n)%" }
        return t.range.lowerBound < 0 ? sign(Double(n)) + "\(abs(n))" : "\(n)"
    }

    static func readout(kelvin: Double) -> String { "\(Int((min(max(kelvin, 0), 1e6) / 50).rounded() * 50)) K" }   // clamped: Int() traps on a huge value

    /// On the tool's step and within its range; divided by a whole count so 0.35 stays 0.35, not 0.35000000000000003.
    static func snap(_ v: Double, _ t: Tool) -> Double {
        let perUnit = (1 / t.step).rounded()
        return min(t.range.upperBound, max(t.range.lowerBound, (v * perUnit).rounded() / perUnit))
    }

    private static func sign(_ v: Double) -> String { v > 0 ? "+" : v < 0 ? "\u{2212}" : "" }

    // Temperature: linear in mireds from 2000 K (left) to 12000 K (right), rounded to 50 K.
    private static let warmest = 1e6 / 2000, coolest = 1e6 / 12000

    static func kelvin(slider s: Double) -> Double {
        let k = 1e6 / (warmest + (coolest - warmest) * min(1, max(0, s)))
        return (k / 50).rounded() * 50
    }

    static func slider(kelvin k: Double) -> Double {
        min(1, max(0, (warmest - 1e6 / max(k, 1)) / (warmest - coolest)))
    }
}

// MARK: Keys

/// The Crop group's keys besides the aspects.
enum CropKey: String, CaseIterable { case turn = "Turn", rotate = "Rotate", flip = "Flip" }

/// A glass key with a word on it, amber when chosen, as the mockup's keys.
struct GlassKey: View {
    let title: String
    var on = false
    var size: CGFloat = 14
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: size, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                .foregroundStyle(on ? SettingsStyle.onAmber : .white)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background { if on { SettingsStyle.lit(.capsule) } }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.instrument.interactive(), in: .capsule)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: Slider

/// The mockup's slider: label and amber readout above a 4 pt track, an amber fill from `origin` and a 26 pt white thumb.
/// A sideways drag moves it and a vertical one is left to the panel's scroll; a double tap puts it back.
struct ToolSlider: View {
    let label: String
    let readout: String
    /// Where the thumb is, 0...1 along the track.
    let position: Double
    /// Where the fill starts: the centre for −100…+100 tools, the left for 0…100 ones. A tick marks it unless it is the left end.
    let origin: Double
    let begin: () -> Void
    let move: (Double) -> Void
    let end: () -> Void
    let reset: () -> Void
    /// VoiceOver: one step up (+1) or down (−1).
    let adjust: (Int) -> Void
    var hint: String?

    @State private var dragging = false
    @State private var width: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled

    private static let inset: CGFloat = 13   // half the thumb: its centre reaches both ends of the track

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(label).font(.system(size: 13)).foregroundStyle(.white)
                Spacer(minLength: 8)
                Text(readout).font(.system(size: 12, weight: .semibold, design: .monospaced)).monospacedDigit()
                    .foregroundStyle(Color.amber)
            }
            .padding(.top, 6)
            track.frame(height: 30)
        }
        .frame(minHeight: 52)
        .opacity(enabled ? 1 : 0.38)
        .contentShape(.rect)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .gesture(SidewaysPan(began: { x in dragging = true; begin(); move(at: x) },
                             moved: { x in move(at: x) },
                             ended: { dragging = false; end() }))
        .onDisappear { if dragging { dragging = false; end() } }   // removed mid-drag: UIKit may never send .cancelled
        .onTapGesture(count: 2, perform: reset)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(readout)
        .accessibilityHint(hint ?? "")
        .accessibilityAdjustableAction { d in
            switch d {
            case .increment: adjust(1)
            case .decrement: adjust(-1)
            @unknown default: break
            }
        }
        .accessibilityAction(named: "Reset", reset)
    }

    private func move(at x: CGFloat) {
        let span = width - 2 * Self.inset
        guard span > 0 else { return }
        move(min(1, max(0, Double((x - Self.inset) / span))))
    }

    private var track: some View {
        GeometryReader { geo in
            let span = geo.size.width - 2 * Self.inset, y = geo.size.height / 2 + 1
            let x = Self.inset + span * position, o = Self.inset + span * origin
            ZStack {
                Capsule().fill(.white.opacity(0.16)).frame(width: max(0, span), height: 4).position(x: geo.size.width / 2, y: y)
                if origin > 0 {
                    Rectangle().fill(.white.opacity(0.35)).frame(width: 1, height: 10).position(x: o, y: y)
                }
                Capsule()
                    .fill(LinearGradient(colors: [.amberDeep, .amber], startPoint: .leading, endPoint: .trailing))
                    .frame(width: abs(x - o), height: 4)
                    .position(x: (x + o) / 2, y: y)
                Circle().fill(.white)
                    .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.5), radius: 5, y: 3)
                    .frame(width: 26, height: 26)
                    .scaleEffect(dragging && !reduceMotion ? 1.22 : 1)
                    .animation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.3, dampingFraction: 0.55), value: dragging)
                    .position(x: x, y: y)
            }
        }
    }
}

/// A pan that starts only when it moves more sideways than up or down, so the panel around it still scrolls; the panel's own
/// pan waits for it to fail. Reports the finger's x in the view it is attached to.
struct SidewaysPan: UIGestureRecognizerRepresentable {
    let began: (CGFloat) -> Void
    let moved: (CGFloat) -> Void
    let ended: () -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let pan = g as? UIPanGestureRecognizer else { return true }
            let v = pan.velocity(in: pan.view)
            return abs(v.x) > abs(v.y)
        }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other.view is UIScrollView
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let g = UIPanGestureRecognizer()
        g.delegate = context.coordinator
        g.maximumNumberOfTouches = 1
        return g
    }

    func handleUIGestureRecognizerAction(_ g: UIPanGestureRecognizer, context: Context) {
        switch g.state {
        case .began: began(context.converter.localLocation.x)
        case .changed: moved(context.converter.localLocation.x)
        case .ended, .cancelled, .failed: ended()
        default: break
        }
    }
}

// MARK: Curve

/// One channel's five-point curve on a dark plate with a quarter grid. Each point moves only up and down; a drag picks the
/// point nearest where it starts, so the whole plate is its hit area. A double tap puts the channel back to a straight line.
struct CurvePlate: View {
    let points: [Double]
    let colour: Color
    let channel: String
    let begin: () -> Void
    let move: (Int, Double) -> Void
    let end: () -> Void
    let reset: () -> Void
    /// VoiceOver: point `i` one step up (+1) or down (−1).
    let adjust: (Int, Int) -> Void

    @State private var held: Int?
    /// Clears itself when the touch ends or is cancelled; onEnded is not called on cancel.
    @GestureState private var touching = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled

    static let pointNames = ["Blacks", "Shadows", "Midtones", "Highlights", "Whites"]
    private static let pad: CGFloat = 14

    private static func x(_ i: Int, _ w: CGFloat) -> CGFloat { pad + CGFloat(i) * (w - 2 * pad) / 4 }
    private static func y(_ v: Double, _ h: CGFloat) -> CGFloat { h - pad - CGFloat(v) * (h - 2 * pad) }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            Canvas { ctx, size in
                var grid = Path()
                for i in 1..<4 {
                    let gx = size.width * CGFloat(i) / 4, gy = size.height * CGFloat(i) / 4
                    grid.move(to: CGPoint(x: gx, y: 0)); grid.addLine(to: CGPoint(x: gx, y: size.height))
                    grid.move(to: CGPoint(x: 0, y: gy)); grid.addLine(to: CGPoint(x: size.width, y: gy))
                }
                ctx.stroke(grid, with: .color(.white.opacity(0.12)), lineWidth: 1)
                // The line the picture follows: the same Catmull-Rom table the render graph uses.
                let lut = ToneCurve.lut(points, size: 129)
                var line = Path()
                for (i, v) in lut.enumerated() {
                    let t = CGFloat(i) / CGFloat(lut.count - 1)
                    let p = CGPoint(x: Self.pad + t * (size.width - 2 * Self.pad), y: Self.y(Double(v), size.height))
                    if i == 0 { line.move(to: p) } else { line.addLine(to: p) }
                }
                ctx.stroke(line, with: .color(colour), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            }
            .overlay {
                ForEach(0..<5, id: \.self) { i in
                    Circle().fill(.white)
                        .shadow(color: .black.opacity(0.5), radius: 4, y: 2)
                        .frame(width: 14, height: 14)
                        .scaleEffect(held == i && !reduceMotion ? 1.3 : 1)
                        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.6), value: held)
                        .position(x: Self.x(i, w), y: Self.y(points[i], h))
                }
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 1)
                .updating($touching) { _, t, _ in t = true }
                .onChanged { g in
                    if held == nil {
                        held = (0..<5).min { abs(Self.x($0, w) - g.startLocation.x) < abs(Self.x($1, w) - g.startLocation.x) }
                        begin()
                    }
                    guard let i = held, h > 2 * Self.pad else { return }
                    move(i, min(1, max(0, Double((h - Self.pad - g.location.y) / (h - 2 * Self.pad)))))
                }
            )
            .onChange(of: touching) { _, t in if !t, held != nil { held = nil; end() } }
            .onDisappear { if held != nil { held = nil; end() } }
            .onTapGesture(count: 2, perform: reset)
        }
        .background(RoundedRectangle(cornerRadius: 14).fill(GalleryStyle.plate))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.08)))
        .clipShape(.rect(cornerRadius: 14))
        .opacity(enabled ? 1 : 0.38)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(channel) curve")
        .accessibilityChildren {
            HStack {
                ForEach(0..<5, id: \.self) { i in
                    Rectangle()
                        .accessibilityLabel("\(channel) curve, \(Self.pointNames[i])")
                        .accessibilityValue("\(Int((min(max(points[i], 0), 1) * 100).rounded()))")
                        .accessibilityAdjustableAction { d in
                            switch d {
                            case .increment: adjust(i, 1)
                            case .decrement: adjust(i, -1)
                            @unknown default: break
                            }
                        }
                }
            }
        }
    }
}
