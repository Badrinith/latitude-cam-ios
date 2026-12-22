import LatitudeKit
import SwiftUI

/// The tools that work inside a mask, in four sections (builder's call 1).
enum LocalSection: CaseIterable {
    case light, colour, curve, detail

    var title: String {
        switch self {
        case .light: "Light"
        case .colour: "Colour"
        case .curve: "Curve"
        case .detail: "Detail"
        }
    }
}

extension Tool {
    /// What a mask of `kind` picks, and how much of its changes apply.
    static func selection(_ id: UUID, _ kind: MaskKind) -> [Tool] {
        let feather = Tool(label: "Feather", key: \.[mask: id].feather, range: 0...1, step: 0.01, hint: "How softly the edge of the selection fades.")
        let amount = Tool(label: "Amount", key: \.[mask: id].amount, range: 0...1, step: 0.01, hint: "How much of the mask's changes apply.", reads: .percent)
        switch kind {
        case .brightness:
            return [Tool(label: "Darkest", key: \.[mask: id].low, range: 0...1, step: 0.01, hint: "The darkest tone the mask picks."),
                    Tool(label: "Brightest", key: \.[mask: id].high, range: 0...1, step: 0.01, hint: "The brightest tone the mask picks."),
                    feather, amount]
        case .colour:
            return [Tool(label: "Hue", key: \.[mask: id].hue, range: 0...360, step: 1, hint: "The colour the mask picks.", reads: .degrees),
                    Tool(label: "Range", key: \.[mask: id].range, range: 1...90, step: 1, hint: "How far from that colour the mask reaches.", reads: .degrees),
                    feather, amount]
        case .depth:
            return [Tool(label: "Far edge", key: \.[mask: id].low, range: 0...1, step: 0.01, hint: "The farthest distance the mask picks.", resetsTo: 0.5),
                    Tool(label: "Near edge", key: \.[mask: id].high, range: 0...1, step: 0.01, hint: "The nearest distance the mask picks.", resetsTo: 1),
                    feather, amount]
        case .brush, .subject:
            return [amount]
        }
    }

    /// One section's sliders for the mask. Curve has none: the panel shows the mask's curve plate.
    static func local(_ id: UUID, _ s: LocalSection) -> [Tool] {
        func signed(_ label: String, _ key: WritableKeyPath<Recipe, Double>, hint: String? = nil) -> Tool {
            Tool(label: label, key: key, range: -1...1, step: 0.01, hint: hint)
        }
        switch s {
        case .light:
            return [Tool(label: "Exposure", key: \.[mask: id].local.exposure, range: -3...3, step: 0.05, reads: .stops),
                    signed("Contrast", \.[mask: id].local.contrast), signed("Highlights", \.[mask: id].local.highlights),
                    signed("Shadows", \.[mask: id].local.shadows), signed("Whites", \.[mask: id].local.whites),
                    signed("Blacks", \.[mask: id].local.blacks)]
        case .colour:
            return [signed("Temperature", \.[mask: id].local.temperature, hint: "Warmer or cooler than the rest of the picture."),
                    signed("Tint", \.[mask: id].local.tint), signed("Vibrance", \.[mask: id].local.vibrance),
                    signed("Saturation", \.[mask: id].local.saturation)]
        case .curve:
            return []
        case .detail:
            return [signed("Clarity", \.[mask: id].local.clarity), signed("Texture", \.[mask: id].local.texture),
                    signed("Dehaze", \.[mask: id].local.dehaze),
                    Tool(label: "Sharpen", key: \.[mask: id].local.sharpen, range: 0...1, step: 0.01)]
        }
    }
}

/// How the brush paints. Editor state, not saved, as Crop's perspective switch is.
struct BrushSettings: Equatable {
    var size = 0.3, feather = 0.5, flow = 1.0, erase = false
    /// A fraction of the source's long edge.
    var radius: Double { 0.01 + 0.24 * size }
}

/// The Masks group: the masks as keys, the keys that add one, and for the chosen mask its selection and its local tools.
/// Sliders and the curve come from the screen, so they begin, end, reset and adjust as every other group's.
struct MaskPanel: View {
    let model: EditorModel
    /// What the editor's renderer knows of the frame: it has a depth matte, and where the subject search stands.
    let hasDepth: Bool
    let subject: EditorRenderer.Subject
    @Binding var chosen: UUID?
    @Binding var overlay: Bool
    @Binding var brush: BrushSettings
    let slider: (Tool) -> ToolRing
    let curve: (WritableKeyPath<Recipe, ToneCurves>) -> AnyView
    @State private var section = LocalSection.light
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tool = ""                    // the cell the ring turns; none yet is the first

    /// "Brush 2": the kind and its place in the recipe's masks, counted from 1.
    static func title(_ r: Recipe, _ id: UUID) -> String {
        guard let i = r.masks.firstIndex(where: { $0.id == id }) else { return "" }
        return "\(r.masks[i].kind.title) \(i + 1)"
    }

    /// The masks row's value: the chosen mask's title, and for a brush its stroke count ("Brush 2, 3 strokes").
    static func value(_ m: Mask, _ r: Recipe) -> String {
        let n = m.strokes.count
        return title(r, m.id) + (m.kind == .brush ? ", \(n) stroke\(n == 1 ? "" : "s")" : "")
    }

    static let noDepth = "This photo has no depth. Depth is saved with 12 MP HEIF and JPEG shots on the 1× lens."

    static func addHint(count: Int) -> String { count >= Mask.limit ? "Eight masks is the most. Delete one to add another." : "" }

    static func symbol(_ k: MaskKind) -> Mark {
        switch k {
        case .brightness: .light
        case .colour: .drop
        case .brush: .brush
        case .subject: .subject
        case .depth: .depth
        }
    }

    /// The line shown under a Subject mask while it is found or when nothing is; VoiceOver hears it when the search changes.
    static func subjectLine(_ s: EditorRenderer.Subject) -> String? {
        switch s {
        case .finding: "Finding the subject…"
        case .none: "No subject found."
        case .notAsked, .ready: nil
        }
    }

    /// The chosen mask while the recipe still holds it (an undo or a reset may take it away).
    private var mask: Mask? { chosen.flatMap { id in model.recipe.masks.first { $0.id == id } } }

    /// What the chosen mask picks (with the brush's own), then the open section's tools.
    private func picking(_ m: Mask) -> [ToolRing] { (m.kind == .brush ? brushRings : []) + Tool.selection(m.id, m.kind).map(slider) }
    private func local(_ m: Mask) -> [ToolRing] { Tool.local(m.id, section).map(slider) }
    private var ring: ToolRing? {
        guard let m = mask else { return nil }
        let all = picking(m) + local(m)
        return all.first { $0.label == tool } ?? all.first
    }

    var body: some View {
        Deck(ring: ring) {
            masksRow
            addRow
            if let m = mask { controls(m).id(m.id).transition(reduceMotion ? .opacity : .rail(from: .trailing)) }    // a drag held across a change of mask ends there
        }
        .onChange(of: subject) { _, s in
            if model.recipe.masks.contains(where: { $0.kind == .subject }), let line = Self.subjectLine(s) {
                AccessibilityNotification.Announcement(line).post()
            }
        }
        .onChange(of: section) { model.endGesture() }
        .onChange(of: tool) { model.endGesture() }
    }

    @ViewBuilder private var masksRow: some View {
        let masks = model.recipe.masks
        if masks.isEmpty {
            Text("Add a mask to change part of the picture.")
                .font(.system(size: 14)).foregroundStyle(ControlStyle.muted)
                .frame(minHeight: 44, alignment: .leading)
        } else {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(masks) { m in
                        GlassKey(title: Self.title(model.recipe, m.id), on: m.id == mask?.id) { withAnimation(Motion.of(Motion.slide, reduceMotion)) { chosen = chosen == m.id ? nil : m.id } }
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Masks")
            .accessibilityValue(mask.map { Self.value($0, model.recipe) } ?? "None")
            .accessibilityAdjustableAction { d in
                switch d {
                case .increment: step(1)
                case .decrement: step(-1)
                @unknown default: break
                }
            }
        }
    }

    /// VoiceOver: the next mask (+1) or the one before (−1), with None before the first.
    private func step(_ by: Int) {
        let ids: [UUID?] = [nil] + model.recipe.masks.map(\.id)
        let i = ids.firstIndex(of: mask?.id) ?? 0
        chosen = ids[min(ids.count - 1, max(0, i + by))]
    }

    private var addRow: some View {
        let count = model.recipe.masks.count, full = count >= Mask.limit
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                ForEach([MaskKind.brightness, .colour, .brush, .subject, .depth], id: \.self) { k in
                    let off = full || (k == .depth && !hasDepth)
                    LabelledGlyph(symbol: Self.symbol(k), title: k.title) {
                        withAnimation(Motion.of(Motion.slide, reduceMotion)) { if let id = model.addMask(k) { chosen = id; overlay = true } }
                    }
                    .opacity(off ? 0.38 : 1).disabled(off)
                    .accessibilityHint(full ? Self.addHint(count: count) : off ? Self.noDepth : "Adds a \(k.title.lowercased()) mask.")
                }
            }
            if full {
                Text(Self.addHint(count: count)).font(.system(size: 14)).foregroundStyle(ControlStyle.muted)
            } else if !hasDepth {
                note(Self.noDepth)
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 14)).foregroundStyle(ControlStyle.muted).frame(minHeight: 44, alignment: .leading)
    }

    /// What a Subject or Depth mask is made from, and for a Subject how the search stands.
    @ViewBuilder private func source(_ m: Mask) -> some View {
        if m.kind == .subject {
            note("Found by Apple's on-device recognition. Nothing is generated.")
            if let line = Self.subjectLine(subject) { note(line) }
        } else if m.kind == .depth {
            note("From the depth the camera saved.")
        }
    }

    /// Paint or erase, Clear, and the brush's three sliders. They change the next stroke, not the recipe.
    @ViewBuilder private func brushControls(_ m: Mask) -> some View {
        HStack(spacing: 6) {
            LabelledGlyph(symbol: .erase, title: "Erase", on: brush.erase) { brush.erase.toggle() }
                .accessibilityHint("Strokes take the mask away instead of painting it.")
            LabelledGlyph(symbol: .clear, title: "Clear") { model.clearStrokes(m.id) }
                .opacity(m.strokes.isEmpty ? 0.38 : 1).disabled(m.strokes.isEmpty)
                .accessibilityHint("Removes every stroke. Undo brings them back.")
        }
    }

    private var brushRings: [ToolRing] {
        [brushSlider("Size", \.size, hint: "How wide the brush is."), brushSlider("Feather", \.feather, hint: "How softly the brush's edge fades."),
         brushSlider("Flow", \.flow, hint: "How much each stroke paints.")]
    }

    private func brushSlider(_ label: String, _ key: WritableKeyPath<BrushSettings, Double>, hint: String) -> ToolRing {
        let v = brush[keyPath: key]
        func set(_ x: Double) { brush[keyPath: key] = min(1, max(0, (x * 100).rounded() / 100)) }
        return ToolRing(label: label, readout: "\(Int((v * 100).rounded()))", position: v, origin: 0, begin: {}, move: set, end: {},
                          reset: { brush[keyPath: key] = BrushSettings()[keyPath: key] }, adjust: { set(v + 0.01 * Double($0)) }, hint: hint,
                        changed: v != BrushSettings()[keyPath: key])
    }

    private func controls(_ m: Mask) -> some View {
        let current = Binding(get: { ring?.label ?? "" }, set: { tool = $0 })
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                LabelledGlyph(symbol: .invert, title: "Invert", on: m.invert) {
                    model.endGesture(); model.change { $0[mask: m.id].invert.toggle() }
                }
                .accessibilityHint("Picks the rest of the picture instead.")
                LabelledGlyph(symbol: .eye, title: "Show mask", on: overlay) { overlay.toggle() }
                    .accessibilityHint("Tints what the mask picks red.")
                LabelledGlyph(symbol: .bin, title: "Delete") { withAnimation(Motion.of(Motion.slide, reduceMotion)) { model.deleteMask(m.id); chosen = nil } }
                    .accessibilityHint("Undo brings it back.")
            }
            source(m)
            if m.kind == .brush { brushControls(m) }
            ToolCells(tools: picking(m), chosen: current)
            HStack(spacing: 8) {
                ForEach(LocalSection.allCases, id: \.self) { s in
                    GlassKey(title: s.title, on: s == section, fill: true) { withAnimation(Motion.of(Motion.slide, reduceMotion)) { section = s } }
                }
            }
            Group {
                if section == .curve { curve(\.[mask: m.id].local.curve) } else { ToolCells(tools: local(m), chosen: current).id(section) }
            }
            .transition(reduceMotion ? .opacity : .rail(from: .trailing))
        }
    }
}
