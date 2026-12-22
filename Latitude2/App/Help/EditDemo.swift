import LatitudeKit
import SwiftUI

/// One tool of a lesson: the dial goes along `path`, and what it ends on stays for the tools after it.
struct LessonStep {
    enum Icon { case glyph(ToolGlyph.Kind, [Color] = []), mark(Mark) }
    let name: String, icon: Icon
    var range = -1.0...1.0
    let path: [Double]
    /// Drawn round the part the tool works on, in shares of the picture.
    var ring: CGRect?
    var read: @Sendable (Double) -> String = { "\($0 > 0.004 ? "+" : $0 < -0.004 ? "−" : "")\(Int((abs($0) * 100).rounded()))" }
    let turn: @Sendable (inout Recipe, Double) -> Void
}

/// What the guide shows being edited. Each is the engine at work on the guide's own photo.
enum Lesson: CaseIterable, Hashable {
    case first, films, light, colour, detail, frame, areas, repair

    var dusty: Bool { self == .repair }
    /// The photo before the lesson: crooked for Frame, so there is something to put right.
    var base: Recipe {
        var r = Recipe.neutral
        r.film.grain = 0
        if self == .frame { r.crop.straighten = Self.crooked }
        return r
    }
    static let crooked = 6.0
    private static let oval = UUID(), sky = UUID(), rest = UUID()
    private static let percent: @Sendable (Double) -> String = { "\(Int(($0 * 100).rounded()))%" }
    private static let stops: @Sendable (Double) -> String = { String(format: "%@%.1f", $0 > 0.04 ? "+" : $0 < -0.04 ? "−" : "", abs($0)) }

    private static func film(_ id: String, _ path: [Double]) -> LessonStep {
        let s = FilmStock.stock(id: id)
        return LessonStep(name: s.name, icon: .mark(.film), range: 0...1, path: path, read: percent) { r, v in let g = r.film.grain; r.film = .picking(s); r.film.grain = g; r.film.strength = v }
    }

    var steps: [LessonStep] {
        switch self {
        case .first: [
            Self.film("harvest-200", [0, 1]),
            LessonStep(name: "Exposure", icon: .glyph(.exposure), range: -3...3, path: [0, 1.3, -1.2, 0.3], read: Self.stops) { $0.exposure = $1 },
            LessonStep(name: "Temperature", icon: .glyph(.temperature), path: [0, -0.7, 0.8, 0.25], read: Self.kelvin) { $0.temperature = Self.warmth($1) },
            LessonStep(name: "Clarity", icon: .glyph(.clarity), path: [0, 1, 0.5]) { $0.detail.clarity = $1 }]
        case .films: [
            Self.film("harvest-200", [0, 1]), Self.film("neon-500", [0, 1]), Self.film("onyx-100", [0, 1]),
            LessonStep(name: "Grain", icon: .glyph(.grain), range: 0...1, path: [0, 1, 0.5]) { $0.film.grain = $1; $0.film.grainSize = 1; $0.film.roughness = 1 },
            LessonStep(name: "Halation", icon: .glyph(.halation), range: 0...1, path: [0, 1, 0.6]) { $0.film = .picking(FilmStock.stock(id: "neon-500")); $0.effects.halation = $1 }]
        case .light: [
            LessonStep(name: "Exposure", icon: .glyph(.exposure), range: -3...3, path: [0, 1.6, -1.6, 0], read: Self.stops) { $0.exposure = $1 },
            LessonStep(name: "Highlights", icon: .glyph(.highlights), path: [0, 1, -0.8]) { $0.highlights = $1 },
            LessonStep(name: "Shadows", icon: .glyph(.shadows), path: [0, -1, 0.7]) { $0.shadows = $1 },
            LessonStep(name: "Contrast", icon: .glyph(.contrast), path: [0, 0.9, 0.3]) { $0.contrast = $1 },
            LessonStep(name: "Curve", icon: .mark(.curve), range: 0...1, path: [0, 1, 0.5]) { $0.curve.all = [0, 0.25 - 0.13 * $1, 0.5, 0.75 + 0.12 * $1, 1] }]
        case .colour: [
            LessonStep(name: "Temperature", icon: .glyph(.temperature), path: [0, -0.8, 0.9, 0.2], read: Self.kelvin) { $0.temperature = Self.warmth($1) },
            LessonStep(name: "Saturation", icon: .glyph(.saturation), path: [0, -1, 0.6, 0.15]) { $0.saturation = $1 },
            LessonStep(name: "Blue, hue", icon: .glyph(.band, [.blue]), path: [0, 1, -1, 0]) { $0.mixer[.blue].hue = $1 },
            LessonStep(name: "Shadows, teal", icon: .glyph(.grading, [.teal, .gray, .orange]), range: 0...1, path: [0, 1, 0.5], read: Self.percent) { $0.grade.shadows.hue = 200; $0.grade.shadows.amount = $1 },
            LessonStep(name: "Black and white", icon: .glyph(.mono), range: 0...1, path: [0, 1], read: Self.percent) { $0.mono = $1 }]
        case .detail: [
            LessonStep(name: "Sharpen", icon: .glyph(.sharpen), range: 0...1, path: [0, 1, 0.5]) { $0.detail.sharpen = $1 },
            LessonStep(name: "Texture", icon: .glyph(.texture), path: [0, 1, -1, 0.3]) { $0.detail.texture = $1 },
            LessonStep(name: "Clarity", icon: .glyph(.clarity), path: [0, 1, -1, 0.3]) { $0.detail.clarity = $1 },
            LessonStep(name: "Dehaze", icon: .glyph(.dehaze), path: [0, 1, -0.8, 0.4]) { $0.detail.dehaze = $1 }]
        case .frame: [
            LessonStep(name: "Straighten", icon: .glyph(.straighten), range: -10...10, path: [Self.crooked, -2, 0], read: { String(format: "%.1f°", $0 == 0 ? 0 : $0) }) { $0.crop.straighten = $1 },
            LessonStep(name: "Shape", icon: .glyph(.shape), range: 0...1, path: [0, 1], read: { $0 > 0.98 ? "Square" : "Original" }) { $0.crop.rect = CGRect(x: 0.06 * $1, y: 0, width: 1 - $1 / 3, height: 1) },
            LessonStep(name: "Flip", icon: .mark(.flip), range: 0...1, path: [0, 1, 1, 0], read: { $0 > 0.5 ? "On" : "Off" }) { $0.crop.flipped = $1 > 0.5 },
            LessonStep(name: "Vignette", icon: .glyph(.vignette), path: [0, -1, -0.4]) { $0.optics.vignette = $1 },
            LessonStep(name: "Border", icon: .glyph(.border), range: 0...1, path: [0, 1, 1], read: { $0 > 0.5 ? "White" : "None" }) { $0.effects.border = $1 > 0.5 ? .white : .none }]
        case .areas: [
            LessonStep(name: "Oval, exposure", icon: .mark(.oval), range: -3...3, path: [0, 1.6, 0.9], ring: Self.ring, read: Self.stops) { r, v in Self.mask(&r, Self.oval, .radial, Self.around) { $0.local.exposure = v } },
            LessonStep(name: "Gradient, exposure", icon: .mark(.gradient), range: -3...3, path: [0, -1.8, -0.9], read: Self.stops) { r, v in Self.mask(&r, Self.sky, .linear, SIMD4(0.5, 0.05, 0.5, 0.5)) { $0.local.exposure = v } },
            LessonStep(name: "Inside out, saturation", icon: .mark(.invert), path: [0, -1], ring: Self.ring) { r, v in Self.mask(&r, Self.rest, .radial, Self.around) { $0.invert = true; $0.local.saturation = v } }]
        case .repair: [
            LessonStep(name: "Find dust", icon: .mark(.find), range: 0...3, path: [0, 3], read: { "\(Int($0)) healed" }) { r, v in for s in Studio.specks.prefix(Int(v)) { r.spots.append(RetouchSpot(x: s.x, y: s.y, sx: s.x + 0.07, sy: s.y, radius: s.z * 2)) } },
            LessonStep(name: "Heal the crumb", icon: .mark(.heal), range: 0...1, path: [0, 0, 1], ring: Self.crumb, read: { $0 > 0.6 ? "What crumb?" : "Tap it" }) { r, v in if v > 0.6 { let c = Studio.crumb; r.spots.append(RetouchSpot(x: c.x, y: c.y, sx: c.x + 0.09, sy: c.y, radius: c.z * 2.2)) } },
            LessonStep(name: "Clone Gerald", icon: .mark(.clone), range: 0...1, path: [0, 0, 1], ring: Self.twin, read: { $0 > 0.6 ? "Twins" : "Tap here" }) { r, v in if v > 0.6 { r.spots.append(RetouchSpot(kind: .clone, x: 0.7, y: 0.8, sx: Gerald.place.x, sy: Gerald.place.y, radius: 0.1)) } }]
        }
    }

    /// The recipe with the lesson's tools up to `step` left where they end, and that one at `value`.
    func recipe(_ step: Int, _ value: Double) -> Recipe {
        var r = base
        for (i, s) in steps.prefix(step + 1).enumerated() { s.turn(&r, i == step ? value : s.path.last ?? 0) }
        return r
    }

    private static let around = SIMD4(Double(Gerald.place.x), Double(Gerald.place.y), 0.13, 0.2)
    private static let ring = CGRect(x: around.x - around.z, y: around.y - around.w, width: around.z * 2, height: around.w * 2)
    private static let crumb = CGRect(x: Studio.crumb.x - 0.04, y: Studio.crumb.y - 0.06, width: 0.08, height: 0.12)
    private static let twin = CGRect(x: 0.6, y: 0.65, width: 0.2, height: 0.3)
    private static func warmth(_ v: Double) -> Double { 6500 * pow(1.55, v) }
    private static let kelvin: @Sendable (Double) -> String = { "\(Int((warmth($0) / 50).rounded() * 50)) K" }
    private static func mask(_ r: inout Recipe, _ id: UUID, _ kind: MaskKind, _ shape: SIMD4<Double>, _ set: (inout Mask) -> Void) {
        var m = Mask.newShape(kind, id: id); m.shape = shape; set(&m); r.masks.append(m)
    }
}

/// A lesson playing: the photo, the tools it goes through and the dial. A finger on the dial or a tool takes it over.
struct EditDemo: View {
    let lesson: Lesson, u: CGFloat
    @State private var step = 0
    @State private var value: Double
    @State private var picture: CGImage?
    @State private var held: Double?          // where the dial stood when the finger came down
    @State private var taken = false
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let steps: [LessonStep]

    init(lesson: Lesson, u: CGFloat) {
        self.lesson = lesson; self.u = u; steps = lesson.steps
        _value = State(initialValue: lesson.steps[0].path[0])
    }

    private struct Turn: Equatable { let step: Int, value: Double }
    private var now: LessonStep { steps[step] }
    private func place(_ v: Double) -> Double { (v - now.range.lowerBound) / (now.range.upperBound - now.range.lowerBound) }

    var body: some View {
        VStack(spacing: 12 * u) {
            ZStack {
                if let picture { Image(decorative: picture, scale: 1).resizable().scaledToFit().clipShape(.rect(cornerRadius: 6)) } else { Color.white.opacity(0.05).aspectRatio(1.5, contentMode: .fit).clipShape(.rect(cornerRadius: 6)) }
                if let r = now.ring {
                    GeometryReader { g in
                        Ellipse().strokeBorder(.white, style: .init(lineWidth: 1.5, dash: [5, 4])).shadow(color: .black, radius: 1)
                            .frame(width: r.width * g.size.width, height: r.height * g.size.height).offset(x: r.minX * g.size.width, y: r.minY * g.size.height)
                    }
                    .transition(.opacity)
                }
            }
            .frame(width: 270 * u, height: 180 * u)
            HStack(spacing: 0) {
                ForEach(steps.indices, id: \.self) { i in
                    icon(steps[i], on: i == step).frame(width: 48 * u, height: 34 * u).contentShape(.rect)
                        .onTapGesture { taken = true; feel(.keyClick); go(i, steps[i].path.last ?? 0) }
                }
            }
            ZStack {
                DialFace(position: place(value), lift: 0, dial: dial, gap: 58)
                VStack(spacing: 0) {
                    Text(now.read(value)).font(Barrel.din(17)).foregroundStyle(ControlStyle.text).monospacedDigit()
                    Text(now.name).font(.system(size: 11, weight: .medium)).foregroundStyle(ControlStyle.muted)
                }
                .lineLimit(1).fixedSize().padding(.horizontal, 10).background(Capsule().fill(Color(hex: 0x161616)))
            }
            .frame(width: 300 * u, height: 50 * u).background(Capsule().fill(Color(hex: 0x161616))).clipShape(.capsule)
            .contentShape(.capsule)
            .gesture(DragGesture(minimumDistance: 6)
                .onChanged { g in
                    guard abs(g.translation.width) > abs(g.translation.height) || held != nil else { return }
                    if held == nil { held = place(value); taken = true; feel(.keyClick) }
                    let at = min(1, max(0, held! - Double(g.translation.width / dial.run)))
                    value = now.range.lowerBound + at * (now.range.upperBound - now.range.lowerBound)
                }
                .onEnded { _ in held = nil })
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: Turn(step: step, value: value)) { if let p = await Studio.shared.picture(lesson.recipe(step, value), dusty: lesson.dusty) { picture = p } }
        .task(id: taken || reduceMotion) { if reduceMotion, !taken { value = now.path.last ?? 0 } else if !taken { await play() } }
    }

    private var dial: Dial {
        Dial(label: now.name, readout: "", position: place(value), origin: place(min(now.range.upperBound, max(now.range.lowerBound, 0))), begin: {}, move: { _ in }, end: {}, reset: {}, adjust: { _ in }, run: 300 * u, marks: 60)
    }

    private func icon(_ s: LessonStep, on: Bool) -> some View {
        Group {
            switch s.icon {
            case .glyph(let k, let tints): ToolGlyph(kind: k, v: on ? value / max(abs(s.range.lowerBound), abs(s.range.upperBound)) : 0, tints: tints, side: 24 * u)
            case .mark(let m): CameraMark(m, size: 24 * u)
            }
        }
        .foregroundStyle(on ? Color.accent : .white.opacity(0.6))
    }

    private func go(_ i: Int, _ v: Double) { withAnimation(Motion.of(Motion.key, reduceMotion)) { step = i }; value = v }

    /// Along each tool's path in turn, easing in and out of every leg, and round again.
    private func play() async {
        try? await Task.sleep(for: .seconds(0.6))
        while !Task.isCancelled {
            for i in steps.indices {
                go(i, steps[i].path[0])
                for (from, to) in zip(steps[i].path, steps[i].path.dropFirst()) {
                    for f in 1...26 {
                        try? await Task.sleep(for: .milliseconds(34)); if Task.isCancelled { return }
                        let t = Double(f) / 26
                        value = from + (to - from) * t * t * (3 - 2 * t)
                    }
                }
                try? await Task.sleep(for: .seconds(0.7)); if Task.isCancelled { return }
            }
            try? await Task.sleep(for: .seconds(0.9))
        }
    }
}
