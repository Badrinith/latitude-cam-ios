import LatitudeKit
import SwiftUI
import UIKit

/// The tables of tools; the bar's six groups are put together from them (`EditorTab`).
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
    /// Its icon, which draws its value.
    var glyph: ToolGlyph.Kind? = nil

    enum Readout { case stops, percent, degrees, aperture }

    /// The group's tools. Curve, mixer and grade build theirs elsewhere; Colour's temperature is its own, as it may be "as shot".
    static func tools(_ g: EditorGroup) -> [Tool] {
        func signed(_ label: String, _ glyph: ToolGlyph.Kind, _ key: WritableKeyPath<Recipe, Double>, hint: String? = nil) -> Tool {
            Tool(label: label, key: key, range: -1...1, step: 0.01, hint: hint, glyph: glyph)
        }
        func unit(_ label: String, _ glyph: ToolGlyph.Kind, _ key: WritableKeyPath<Recipe, Double>, hint: String? = nil) -> Tool {
            Tool(label: label, key: key, range: 0...1, step: 0.01, hint: hint, glyph: glyph)
        }
        switch g {
        case .film:
            return [unit("Strength", .strength, \.film.strength),
                    Tool(label: "Push", key: \.film.push, range: -2...2, step: 1.0 / 3, hint: "Develops the film longer or shorter, in stops.", glyph: .push),
                    unit("Grain", .grain, \.film.grain), unit("Grain size", .grainSize, \.film.grainSize),
                    unit("Roughness", .roughness, \.film.roughness, hint: "How uneven the grain is."), unit("Fade", .fade, \.film.fade)]
        case .light:
            return [Tool(label: "Exposure", key: \.exposure, range: -3...3, step: 0.05, glyph: .exposure),
                    signed("Contrast", .contrast, \.contrast), signed("Brightness", .brightness, \.brightness, hint: "Moves the middle tones and leaves black and white alone."),
                    signed("Highlights", .highlights, \.highlights), signed("Shadows", .shadows, \.shadows),
                    signed("Whites", .whites, \.whites), signed("Blacks", .blacks, \.blacks)]
        case .curve, .mixer, .masks, .retouch:
            return []
        case .colour:
            return [signed("Tint", .tint, \.tint), signed("Vibrance", .vibrance, \.vibrance), signed("Saturation", .saturation, \.saturation),
                    Tool(label: "Black and white", key: \.mono, range: 0...1, step: 0.01, reads: .percent, glyph: .mono)]
        case .grade:
            return [signed("Balance", .grading, \.grade.balance, hint: "Gives more of the picture to the highlights' colour, or to the shadows'.")]
        case .detail:
            return [unit("Sharpen", .sharpen, \.detail.sharpen), signed("Texture", .texture, \.detail.texture),
                    signed("Clarity", .clarity, \.detail.clarity), signed("Dehaze", .dehaze, \.detail.dehaze),
                    unit("Noise", .noise, \.detail.noise), unit("Colour noise", .colourNoise, \.detail.colourNoise),
                    Tool(label: "Lens blur", key: \.detail.blur, range: 0...1, step: 0.01, hint: "Blurs what is nearer or farther than the focus.", reads: .aperture, glyph: .blur),
                    Tool(label: "Focus", key: \.detail.focus, range: 0...1, step: 0.01, hint: "What stays sharp, from far to near. Or tap the photo.", glyph: .blur)]
        case .optics:
            return [signed("Distortion", .distortion, \.optics.distortion), signed("Vignette", .vignette, \.optics.vignette),
                    unit("Vignette size", .vignetteSize, \.optics.midpoint), unit("Fringe", .fringe, \.optics.fringe, hint: "Takes the coloured edges off.")]
        case .crop:
            // The signs follow CropGeometry's perspective.
            return [Tool(label: "Straighten", key: \.crop.straighten, range: -45...45, step: 0.1, glyph: .straighten),
                    signed("Vertical", .vertical, \.crop.vertical, hint: "Higher widens the top."),
                    signed("Horizontal", .horizontal, \.crop.horizontal, hint: "Higher makes the right edge taller.")]
        case .effects:
            return [unit("Halation", .halation, \.effects.halation, hint: "The red glow round bright lights."), unit("Glow", .glow, \.effects.glow),
                    unit("Light leak", .leak, \.effects.leak), unit("Dust", .dust, \.effects.dust)]
        }
    }

    /// The mixer's three for one band.
    static func mixer(_ band: MixerBand) -> [Tool] {
        [Tool(label: "Hue", key: \.mixer[band].hue, range: -1...1, step: 0.01),
         Tool(label: "Saturation", key: \.mixer[band].saturation, range: -1...1, step: 0.01),
         Tool(label: "Brightness", key: \.mixer[band].brightness, range: -1...1, step: 0.01)]
    }

    @MainActor static let tones: [(name: String, key: WritableKeyPath<Recipe, GradeWheel>)] = [
        ("Shadows", \.grade.shadows), ("Midtones", \.grade.midtones), ("Highlights", \.grade.highlights),
    ]
    /// The grading's three for one tone.
    static func grade(_ tone: WritableKeyPath<Recipe, GradeWheel>) -> [Tool] {
        [Tool(label: "Hue", key: tone.appending(path: \.hue), range: 0...360, step: 1, reads: .degrees),
         Tool(label: "Strength", key: tone.appending(path: \.amount), range: 0...1, step: 0.01),
         Tool(label: "Brightness", key: tone.appending(path: \.brightness), range: -1...1, step: 0.01)]
    }

    /// Said when a dial that only shapes another setting is turned while that one is at nothing: the photo would not change.
    @MainActor static func needs(_ t: Tool, in r: Recipe) -> String? {
        switch t.key {
        case \.film.strength: r.film.stockID == Recipe.neutral.film.stockID ? "This is the clean base. Pick another film to see its strength." : nil
        case \.film.grainSize, \.film.roughness: r.film.grain == 0 ? "Turn up Grain to see it." : nil
        case \.optics.midpoint: r.optics.vignette == 0 ? "Turn Vignette to see it." : nil
        case \.grade.balance: tones.allSatisfy { r[keyPath: $0.key].amount == 0 } ? "Turn up a tone's Strength to see it." : nil
        default: nil
        }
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
        case .aperture?: return v < t.step / 2 ? "Off" : String(format: "ƒ%.1f", 16 * pow(1.4 / 16, v))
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

/// A round key of a page's row (the recipes, a roll): the camera's 52 pt key with a glyph. Not a
/// `BarGlyph`, which on the Duo would leave the row for the side strip.
struct RoundKey: View {
    let symbol: Mark, label: String
    var hint = ""
    let action: () -> Void
    @Environment(\.feel) private var feel

    var body: some View {
        Button { feel(.keyClick); action() } label: { BarGlyph.face(symbol) }
            .buttonStyle(PressStyle())
            .foregroundStyle(ControlStyle.text)
            .keyMetal(in: .circle, interactive: true)
            .accessibilityLabel(label)
            .accessibilityHint(hint)
    }
}

// MARK: Curve

/// One channel's five-point curve, large, over the photo itself. Each point moves only up and down; a drag picks the point nearest where it
/// starts, so the whole square is its hit area. A double tap puts the channel back to a straight line.
struct CurvePlate: View {
    let points: [Double]
    let colour: Color
    let channel: String
    /// The point the dial turns, in red.
    @Binding var focus: Int
    let begin: () -> Void
    let move: (Int, Double) -> Void
    let end: () -> Void
    let reset: () -> Void
    /// VoiceOver: point `i` one step up (+1) or down (−1).
    let adjust: (Int, Int) -> Void

    @State private var held = false
    /// Clears itself when the touch ends or is cancelled; onEnded is not called on cancel.
    @GestureState private var touching = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.feel) private var feel

    static let pointNames = ["Blacks", "Shadows", "Midtones", "Highlights", "Whites"]
    private static let pad: CGFloat = 22

    private static func x(_ i: Int, _ w: CGFloat) -> CGFloat { pad + CGFloat(i) * (w - 2 * pad) / 4 }
    private static func y(_ v: Double, _ h: CGFloat) -> CGFloat { h - pad - CGFloat(v) * (h - 2 * pad) }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                Path { $0.move(to: CGPoint(x: Self.pad, y: Self.y(0, h))); $0.addLine(to: CGPoint(x: w - Self.pad, y: Self.y(1, h))) }
                    .stroke(.white.opacity(0.4), lineWidth: 1)
                CurveLine(values: AnimatableCurve(points)).stroke(colour, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                    .padding(Self.pad)
                ForEach(0..<5, id: \.self) { i in
                    Circle().fill(i == focus ? Color.accent : .white).frame(width: i == focus ? 18 : 12, height: i == focus ? 18 : 12)
                        .scaleEffect(held && i == focus && !reduceMotion ? 1.35 : 1)
                        .position(x: Self.x(i, w), y: Self.y(points[i], h))
                }
            }
            .shadow(color: .black.opacity(0.6), radius: 3)
            .animation(Motion.of(Motion.key, reduceMotion), value: held).animation(Motion.of(Motion.key, reduceMotion), value: focus)
            .animation(held ? nil : Motion.of(Motion.settle, reduceMotion), value: points)
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 1)
                .updating($touching) { _, t, _ in t = true }
                .onChanged { g in
                    if !held {
                        held = true
                        focus = (0..<5).min { abs(Self.x($0, w) - g.startLocation.x) < abs(Self.x($1, w) - g.startLocation.x) } ?? focus
                        feel(.lockBump)
                        begin()
                    }
                    guard h > 2 * Self.pad else { return }
                    let v = min(1, max(0, Double((h - Self.pad - g.location.y) / (h - 2 * Self.pad))))
                    if let f = EditorFeel.curve(focus, from: points[focus], to: v) { feel(f) }
                    move(focus, v)
                }
            )
            .onChange(of: touching) { _, t in if !t, held { held = false; end() } }
            .onDisappear { if held { held = false; end() } }
            .onTapGesture(count: 2) { feel(.autoStop); reset() }
        }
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

/// Five values that move together.
struct AnimatableCurve: VectorArithmetic {
    var v: SIMD8<Double>
    init(_ p: [Double]) { v = .zero; for (i, x) in p.prefix(5).enumerated() { v[i] = x } }
    private init(v: SIMD8<Double>) { self.v = v }
    var points: [Double] { (0..<5).map { v[$0] } }
    static var zero: Self { Self(v: .zero) }
    static func + (a: Self, b: Self) -> Self { Self(v: a.v + b.v) }
    static func - (a: Self, b: Self) -> Self { Self(v: a.v - b.v) }
    mutating func scale(by s: Double) { v *= s }
    var magnitudeSquared: Double { (v * v).sum() }
}

/// The line the picture follows: the same Catmull-Rom table the render graph uses.
struct CurveLine: Shape {
    var values: AnimatableCurve
    var animatableData: AnimatableCurve { get { values } set { values = newValue } }
    nonisolated func path(in r: CGRect) -> Path {
        var line = Path()
        let lut = ToneCurve.lut(values.points, size: 65)
        for (i, v) in lut.enumerated() {
            let p = CGPoint(x: r.minX + r.width * CGFloat(i) / CGFloat(lut.count - 1), y: r.maxY - CGFloat(v) * r.height)
            if i == 0 { line.move(to: p) } else { line.addLine(to: p) }
        }
        return line
    }
}
