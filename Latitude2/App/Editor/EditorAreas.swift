import LatitudeKit
import SwiftUI

/// The tools that work inside a part of the picture (builder's call 1).
enum LocalSection: CaseIterable { case light, colour, curve, detail }

extension Tool {
    /// What an area of `kind` picks, and how much of its changes apply.
    static func selection(_ id: UUID, _ kind: MaskKind) -> [Tool] {
        let feather = Tool(label: "Softness", key: \.[mask: id].feather, range: 0...1, step: 0.01, hint: "How softly the edge of the area fades.",
                           resetsTo: Mask.newShape(kind).feather)
        let amount = Tool(label: "Amount", key: \.[mask: id].amount, range: 0...1, step: 0.01, hint: "How much of the area's changes apply.", reads: .percent)
        switch kind {
        case .brightness:
            return [amount, Tool(label: "Darkest", key: \.[mask: id].low, range: 0...1, step: 0.01, hint: "The darkest tone the area picks."),
                    Tool(label: "Brightest", key: \.[mask: id].high, range: 0...1, step: 0.01, hint: "The brightest tone the area picks."), feather]
        case .colour:
            return [amount, Tool(label: "Colour", key: \.[mask: id].hue, range: 0...360, step: 1, hint: "The colour the area picks.", reads: .degrees),
                    Tool(label: "Reach", key: \.[mask: id].range, range: 1...90, step: 1, hint: "How far from that colour the area reaches.", reads: .degrees), feather]
        case .depth:
            return [amount, Tool(label: "Far edge", key: \.[mask: id].low, range: 0...1, step: 0.01, hint: "The farthest distance the area picks.", resetsTo: 0.5),
                    Tool(label: "Near edge", key: \.[mask: id].high, range: 0...1, step: 0.01, hint: "The nearest distance the area picks.", resetsTo: 1), feather]
        case .radial: return [amount, feather]
        case .linear, .brush, .subject: return [amount]        // a gradient fades from one of its ends to the other
        }
    }

    /// One section's tools inside an area. Curve has none: its points are built with the picture's.
    static func local(_ id: UUID, _ s: LocalSection) -> [Tool] {
        func signed(_ label: String, _ glyph: ToolGlyph.Kind, _ key: WritableKeyPath<Recipe, Double>, hint: String? = nil) -> Tool {
            Tool(label: label, key: key, range: -1...1, step: 0.01, hint: hint, glyph: glyph)
        }
        switch s {
        case .light:
            return [Tool(label: "Exposure", key: \.[mask: id].local.exposure, range: -3...3, step: 0.05, reads: .stops, glyph: .exposure),
                    signed("Contrast", .contrast, \.[mask: id].local.contrast), signed("Brightness", .brightness, \.[mask: id].local.brightness),
                    signed("Highlights", .highlights, \.[mask: id].local.highlights), signed("Shadows", .shadows, \.[mask: id].local.shadows),
                    signed("Whites", .whites, \.[mask: id].local.whites), signed("Blacks", .blacks, \.[mask: id].local.blacks)]
        case .colour:
            return [signed("Temperature", .temperature, \.[mask: id].local.temperature, hint: "Warmer or cooler than the rest of the picture."),
                    signed("Tint", .tint, \.[mask: id].local.tint), signed("Vibrance", .vibrance, \.[mask: id].local.vibrance),
                    signed("Saturation", .saturation, \.[mask: id].local.saturation)]
        case .curve: return []
        case .detail:
            return [Tool(label: "Sharpen", key: \.[mask: id].local.sharpen, range: 0...1, step: 0.01, glyph: .sharpen),
                    signed("Texture", .texture, \.[mask: id].local.texture), signed("Clarity", .clarity, \.[mask: id].local.clarity),
                    signed("Dehaze", .dehaze, \.[mask: id].local.dehaze)]
        }
    }
}

/// How the brush paints. Editor state, not saved.
struct BrushSettings: Equatable {
    var size = 0.3, feather = 0.5, flow = 1.0, erase = false
    /// A fraction of the source's long edge.
    var radius: Double { 0.01 + 0.24 * size }
}

/// What a tap on the picture adds. Editor state, not saved.
struct RetouchSettings: Equatable {
    var kind: SpotKind = .heal
    var radius = 0.02, opacity = 1.0
    static let radii = 0.004...0.1
}

/// The words for areas: their names, and why one cannot be had.
enum AreaWords {
    static let noDepth = "This photo has no depth. Depth is saved with 12 MP HEIF and JPEG shots on the 1× lens."
    static let kinds: [MaskKind] = [.subject, .linear, .radial, .brush, .depth, .brightness, .colour]

    static func name(_ k: MaskKind) -> String {
        switch k {
        case .brightness: "Bright parts"
        case .colour: "One colour"
        default: k.title
        }
    }

    /// "Brush", or "Brush 2" for the second of its kind.
    static func title(_ r: Recipe, _ id: UUID) -> String {
        guard let m = r.masks.first(where: { $0.id == id }) else { return "" }
        let same = r.masks.filter { $0.kind == m.kind }, i = same.firstIndex { $0.id == id } ?? 0
        return name(m.kind) + (i > 0 ? " \(i + 1)" : "")
    }

    static func addHint(count: Int) -> String { count >= Mask.limit ? "Eight areas is the most. Remove one to add another." : "" }

    static func symbol(_ k: MaskKind) -> Mark {
        switch k {
        case .brightness: .light
        case .colour: .drop
        case .brush: .brush
        case .subject: .subject
        case .depth: .depth
        case .linear: .gradient
        case .radial: .oval
        }
    }

    /// Said while a Subject area is found, or when nothing is.
    static func subjectLine(_ s: EditorRenderer.Subject) -> String? {
        switch s {
        case .finding: "Finding the subject…"
        case .none: "No subject found."
        case .notAsked, .ready: nil
        }
    }
}
