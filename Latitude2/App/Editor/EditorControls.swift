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
                    Tool(label: "Noise", key: \.detail.noise, range: 0...1, step: 0.01),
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
                    Tool(label: "Dust", key: \.effects.dust, range: 0...1, step: 0.01),
                    Tool(label: "Glow", key: \.effects.glow, range: 0...1, step: 0.01)]
        }
    }

    /// The mixer's three sliders for one band; the panel builds them as the band changes.
    static func mixer(_ band: MixerBand) -> [Tool] {
        [Tool(label: "Hue", key: \.mixer[band].hue, range: -1...1, step: 0.01),
         Tool(label: "Saturation", key: \.mixer[band].saturation, range: -1...1, step: 0.01),
         Tool(label: "Brightness", key: \.mixer[band].brightness, range: -1...1, step: 0.01)]
    }

    /// What its ring is engraved with.
    var scale: RingScale {
        if key == \Recipe.film.push { return .push }
        if key == \Recipe.crop.straighten { return .straighten }
        if range == -3...3 { return .stops }
        if range == 0...360 { return .hues }
        return range == -1...1 ? .signed : range == 0...1 ? .hundred : .plain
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
        .keyMetal(in: .capsule, interactive: true, lit: on)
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
            .keyMetal(in: .circle, interactive: true)
            .accessibilityLabel(label)
            .accessibilityHint(hint)
    }
}

/// An action's cell: a glyph over its word, amber while its state is on.
struct LabelledGlyph: View {
    let symbol: String, title: String
    var on = false
    let action: () -> Void
    var body: some View { ActionCell(cell: CellAction(title: title, symbol: symbol, on: on, action: action)) }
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

    /// The caption under the plate: "Midtone point, 128 to 152", in 0–255 steps.
    static func caption(_ i: Int, _ points: [Double]) -> String {
        let names = ["Black", "Shadow", "Midtone", "Highlight", "White"]
        let out = Int((min(max(points[i], 0), 1) * 255).rounded())
        return "\(names[i]) point, \(Int((Double(i) / 4 * 255).rounded())) to \(out)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            graph
            Text(Self.caption(focus, points)).galleryLabel().accessibilityHidden(true)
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
                        .animation(reduceMotion ? nil : Motion.key, value: held)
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
