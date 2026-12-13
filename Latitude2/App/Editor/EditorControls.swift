import LatitudeKit
import SwiftUI
import UIKit

/// The editor's groups of tools, in the mockup's order. The mockup's later eight groups come in later phases.
enum EditorGroup: CaseIterable {
    case film, light, curve, colour, mixer, grade, detail, optics, crop, masks, effects, retouch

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
        case .masks: "Masks"
        case .effects: "Effects"
        case .retouch: "Retouch"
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
    /// How the reading is written, where the key path alone cannot say (a mask's).
    var reads: Readout? = nil
    /// Where a double tap puts it, where that is not the neutral recipe's value (a Depth mask starts on the near half).
    var resetsTo: Double? = nil

    enum Readout { case stops, percent, degrees }

    /// The group's sliders. Curve has none; Colour's temperature is drawn on its own above these, as it may be "as shot".
    static func tools(_ g: EditorGroup) -> [Tool] {
        func signed(_ label: String, _ key: WritableKeyPath<Recipe, Double>) -> Tool { Tool(label: label, key: key, range: -1...1, step: 0.01) }
        switch g {
        case .film:
            return [Tool(label: "Strength", key: \.film.strength, range: 0...1, step: 0.01),
                    Tool(label: "Grain", key: \.film.grain, range: 0...1, step: 0.01),
                    Tool(label: "Grain size", key: \.film.grainSize, range: 0...1, step: 0.01),
                    Tool(label: "Fade", key: \.film.fade, range: 0...1, step: 0.01),
                    Tool(label: "Push / pull", key: \.film.push, range: -2...2, step: 1.0 / 3)]
        case .light:
            return [Tool(label: "Exposure", key: \.exposure, range: -3...3, step: 0.05),
                    signed("Contrast", \.contrast), signed("Highlights", \.highlights), signed("Shadows", \.shadows),
                    signed("Whites", \.whites), signed("Blacks", \.blacks)]
        case .curve, .mixer, .masks, .retouch:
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
        // A recipe file may hold any value; Int() traps on a huge one or NaN.
        let v = v.isFinite ? min(max(v, t.range.lowerBound), t.range.upperBound) : 0
        switch t.reads {
        case .stops?: return stops(v)
        case .percent?: return "\(Int((v * 100).rounded()))%"
        case .degrees?: return "\(Int(v.rounded()))°"
        case nil: break
        }
        if t.key == \Recipe.exposure { return stops(v) }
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

    private static func stops(_ v: Double) -> String {
        let r = (v * 100).rounded() / 100
        return sign(r) + String(format: "%.2f", abs(r))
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

/// A glass capsule with a word on it, its glass lit amber when chosen. `fill` stretches it across its row; otherwise it is as
/// wide as its word, as the mockup's chips are. `quiet` greys the word while it is off (the group row).
struct GlassKey: View {
    let title: String
    var on = false
    var size: CGFloat = 15
    var fill = false
    var quiet = false
    let action: () -> Void
    @Environment(\.feel) private var feel

    var body: some View {
        Button { feel(.keyClick); action() } label: {
            Text(title).font(.system(size: size, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                .foregroundStyle(on ? SettingsStyle.onAmber : quiet ? ControlStyle.muted : ControlStyle.text)
                .padding(.horizontal, fill ? 6 : 14)
                .frame(maxWidth: fill ? .infinity : nil, minHeight: 44)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .instrumentGlass(in: .capsule, interactive: true, lit: on)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// One round key of the editor's bottom row (Recipes, Copy, Paste, Reset): the camera's 52 pt glass key with a glyph. Not a
/// `BarGlyph`, which on the Duo would leave the row for the side strip.
struct RoundKey: View {
    let symbol: String, label: String
    var hint = ""
    let action: () -> Void
    @Environment(\.feel) private var feel

    var body: some View {
        Button { feel(.keyClick); action() } label: { BarGlyph.face(symbol) }
            .buttonStyle(.plain)
            .foregroundStyle(ControlStyle.text)
            .instrumentGlass(in: .circle, interactive: true)
            .accessibilityLabel(label)
            .accessibilityHint(hint)
    }
}

/// A glyph over a small caps word (the Crop group's Flip, Rotate, Turn, Perspective); amber while its state is on.
struct LabelledGlyph: View {
    let symbol: String, title: String
    var on = false
    let action: () -> Void
    @Environment(\.feel) private var feel

    var body: some View {
        Button { feel(.keyClick); action() } label: {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 18))
                    .foregroundStyle(on ? Color.amberText : ControlStyle.text)
                Text(title.uppercased()).galleryLabel(on ? Color.amberText : ControlStyle.text)
            }
            .frame(maxWidth: .infinity, minHeight: 48).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: Slider

/// How a slider's track is drawn.
enum TrackStyle {
    /// An 8 pt track with an amber fill from the zero point, and a glass thumb.
    case fill
    /// The track coloured as the value runs (the Mixer's hue, saturation and brightness), no fill.
    case gradient([Color])
    /// A ruler of ticks with an amber needle (Straighten).
    case ruler
}

/// The mockup's slider: a monospaced caps label and its reading above the track, an amber fill from `origin` and a 24 pt glass
/// thumb. A sideways drag moves it and a vertical one is left to the panel's scroll; a double tap puts it back.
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
    var style: TrackStyle = .fill

    @State private var dragging = false
    @State private var width: CGFloat = 0
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.isEnabled) private var enabled

    private static let inset: CGFloat = 12   // half the thumb: its centre reaches both ends of the track

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(label.uppercased()).galleryLabel()
                Spacer(minLength: 8)
                Text(readout).font(.system(size: 14, weight: .semibold, design: .monospaced)).monospacedDigit()
                    .foregroundStyle(ControlStyle.text)
            }
            .frame(minHeight: 20)
            track.frame(height: 28)
        }
        .padding(.bottom, 6)
        .frame(minHeight: 56)
        .opacity(enabled ? 1 : 0.38)
        .contentShape(.rect)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .gesture(SidewaysPan(began: { x in dragging = true; begin(); move(at: x) },
                             moved: { x in move(at: x) },
                             ended: { dragging = false; end() }))
        .onDisappear { if dragging { dragging = false; end() } }   // removed mid-drag: UIKit may never send .cancelled
        .onTapGesture(count: 2) { feel(.autoStop); reset() }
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
        let p = min(1, max(0, Double((x - Self.inset) / span)))
        if let f = EditorFeel.slider(from: position, to: p, origin: origin) { feel(f) }
        move(p)
    }

    private var track: some View {
        GeometryReader { geo in
            let span = geo.size.width - 2 * Self.inset, y = geo.size.height / 2
            let x = Self.inset + span * position, o = Self.inset + span * origin
            switch style {
            case .ruler:
                ZStack {
                    Canvas { ctx, size in
                        // A short tick every 2.5 % of the run, a long one every 12.5 %.
                        for i in 0...40 {
                            let tx = Self.inset + span * CGFloat(i) / 40, long = i % 5 == 0
                            let p = Path(CGRect(x: tx - (long ? 0.75 : 0.5), y: size.height - (long ? 18 : 9) - 2,
                                                width: long ? 1.5 : 1, height: long ? 18 : 9))
                            ctx.fill(p, with: .color(long ? ControlStyle.text : ControlStyle.muted))
                        }
                    }
                    Capsule().fill(Color.amber).frame(width: 3, height: 28).position(x: x, y: y)
                }
            case .fill, .gradient:
                ZStack {
                    if case .gradient(let colours) = style {
                        Capsule().fill(LinearGradient(colors: colours, startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(0, span + 8), height: 8).position(x: geo.size.width / 2, y: y)
                    } else {
                        // The track; the amber runs from the zero point to the value.
                        Capsule().fill(ControlStyle.plateRaised).frame(width: max(0, span + 8), height: 8).position(x: geo.size.width / 2, y: y)
                        Capsule().fill(Color.amber)
                            .frame(width: abs(x - o) + (x == o ? 0 : 8), height: 8)
                            .position(x: (x + o) / 2, y: y)
                            .opacity(x == o ? 0 : 1)
                    }
                    thumb.position(x: x, y: y)
                }
            }
        }
    }

    /// A light glass thumb; a plain disc under Reduce Transparency.
    private var thumb: some View {
        Group {
            if reduceTransparency {
                Circle().fill(ControlStyle.text)
            } else {
                Color.clear.glassEffect(.regular.tint(Color.white.opacity(0.75)), in: .circle)
            }
        }
        .frame(width: 24, height: 24)
        .overlay(Circle().strokeBorder(ControlStyle.hairline, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.35), radius: 4, y: 1)
        .scaleEffect(dragging && !reduceMotion ? 1.22 : 1)
        .animation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.3, dampingFraction: 0.55), value: dragging)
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
    /// The point last touched, amber and read out under the plate; the midtones until one is.
    @State private var focus = 2
    /// Clears itself when the touch ends or is cancelled; onEnded is not called on cancel.
    @GestureState private var touching = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    @Environment(\.feel) private var feel

    static let pointNames = ["Blacks", "Shadows", "Midtones", "Highlights", "Whites"]
    private static let pad: CGFloat = 14

    private static func x(_ i: Int, _ w: CGFloat) -> CGFloat { pad + CGFloat(i) * (w - 2 * pad) / 4 }
    private static func y(_ v: Double, _ h: CGFloat) -> CGFloat { h - pad - CGFloat(v) * (h - 2 * pad) }

    /// The caption under the plate: "Midtone point · in 128 · out 152", in 0–255 steps.
    static func caption(_ i: Int, _ points: [Double]) -> String {
        let names = ["Black", "Shadow", "Midtone", "Highlight", "White"]
        let out = Int((min(max(points[i], 0), 1) * 255).rounded())
        return "\(names[i]) point · in \(Int((Double(i) / 4 * 255).rounded())) · out \(out)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            graph
            Text(Self.caption(focus, points).uppercased()).galleryLabel().accessibilityHidden(true)
        }
    }

    private var graph: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            Canvas { ctx, size in
                var grid = Path()
                for i in 1..<3 {
                    let gx = size.width * CGFloat(i) / 3, gy = size.height * CGFloat(i) / 3
                    grid.move(to: CGPoint(x: gx, y: 0)); grid.addLine(to: CGPoint(x: gx, y: size.height))
                    grid.move(to: CGPoint(x: 0, y: gy)); grid.addLine(to: CGPoint(x: size.width, y: gy))
                }
                ctx.stroke(grid, with: .color(ControlStyle.hairline), lineWidth: 1)
                // The straight line the curve starts from, dashed.
                var straight = Path()
                straight.move(to: CGPoint(x: Self.pad, y: Self.y(0, size.height)))
                straight.addLine(to: CGPoint(x: size.width - Self.pad, y: Self.y(1, size.height)))
                ctx.stroke(straight, with: .color(ControlStyle.muted.opacity(0.7)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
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
                    Circle().fill(i == focus ? Color.amber : ControlStyle.text)
                        .overlay(Circle().strokeBorder(i == focus ? Color.clear : ControlStyle.plate, lineWidth: 2))
                        .frame(width: 16, height: 16)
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
                        focus = held ?? focus
                        feel(.lockBump)
                        begin()
                    }
                    guard let i = held, h > 2 * Self.pad else { return }
                    let v = min(1, max(0, Double((h - Self.pad - g.location.y) / (h - 2 * Self.pad))))
                    if let f = EditorFeel.curve(i, from: points[i], to: v) { feel(f) }
                    move(i, v)
                }
            )
            .onChange(of: touching) { _, t in if !t, held != nil { held = nil; end() } }
            .onDisappear { if held != nil { held = nil; end() } }
            .onTapGesture(count: 2) { feel(.autoStop); reset() }
        }
        .plate(.rect(cornerRadius: 22))          // a solid plate, not glass, so the curve reads clearly
        .clipShape(.rect(cornerRadius: 22))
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
