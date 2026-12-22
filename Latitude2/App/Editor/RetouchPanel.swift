import LatitudeKit
import SwiftUI

/// What a tap on the picture adds. Editor state, not saved, as `BrushSettings` is.
struct RetouchSettings: Equatable {
    var kind: SpotKind = .heal
    var radius = 0.02
}

/// The Retouch group: Heal and Clone, Find dust, Brush size, and for the selected spot Delete and a heal/clone switch. Tapping the picture is the pad's.
struct RetouchPanel: View {
    let model: EditorModel
    @Binding var settings: RetouchSettings
    /// The picture as luminance for the finders, or nil when it could not be read.
    let luma: () async -> LumaImage?
    @State private var finding = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var result: Found?

    /// How the last Find dust ended, and the spot count it left, so the note goes when the spots change.
    struct Found: Equatable { var spots: Int, added: Int, failed = false }

    static let radii = 0.004...0.1
    static let tap = "Tap the picture to heal a spot."
    static let found = "Found by measuring the picture. Nothing is generated."
    static let noDust = "No dust found."
    static let full = "A photo keeps at most 100 spots."
    static let unreadable = "The picture could not be measured."

    static func note(spots: Int, result: Found?) -> String? {
        if spots >= RetouchSpot.limit { return full }
        if let r = result, r.spots == spots { return r.failed ? unreadable : r.added > 0 ? found : noDust }
        return spots == 0 ? tap : nil
    }

    private var spot: RetouchSpot? { model.selectedSpot }
    private var full: Bool { model.recipe.spots.count >= RetouchSpot.limit }
    private var radius: Double { spot?.radius ?? settings.radius }

    var body: some View {
        Deck(ring: sizeRing) {
            HStack(spacing: 6) {
                GlassKey(title: "Heal", on: settings.kind == .heal, fill: true) { settings.kind = .heal }
                    .accessibilityHint("A tap on the picture heals a spot.")
                GlassKey(title: "Clone", on: settings.kind == .clone, fill: true) { settings.kind = .clone }
                    .accessibilityHint("A tap on the picture clones a spot.")
                GlassKey(title: "Find dust", fill: true, action: findDust)
                    .opacity(full || finding ? 0.38 : 1).disabled(full || finding)
                    .accessibilityHint(full ? Self.full : finding ? "Looking for dust." : "Adds a heal spot on each speck of dust it measures.")
            }
            if let s = spot {
                HStack(spacing: 6) {
                    LabelledGlyph(symbol: .bin, title: "Delete spot") { model.deleteSpot(s.id) }
                        .accessibilityHint("Undo brings it back.")
                    LabelledGlyph(symbol: s.kind == .heal ? .clone : .heal, title: s.kind == .heal ? "Switch to clone" : "Switch to heal") {
                        model.endGesture(); model.setSpot(s.id) { $0.kind = $0.kind == .heal ? .clone : .heal }
                    }
                    .accessibilityHint("Changes the selected spot.")
                }
                .transition(reduceMotion ? .opacity : .rail(from: .trailing))
            }
            if let line = Self.note(spots: model.recipe.spots.count, result: result) {
                Text(line).font(.system(size: 14)).foregroundStyle(ControlStyle.muted).frame(minHeight: 44, alignment: .leading)
            }
        }
        .animation(Motion.of(Motion.slide, reduceMotion), value: spot == nil)
    }

    private var sizeRing: ToolRing {
        let v = radius, lo = Self.radii.lowerBound, span = Self.radii.upperBound - lo
        func set(_ x: Double) {
            let r = min(Self.radii.upperBound, max(lo, (x * 1000).rounded() / 1000))
            settings.radius = r
            if let id = model.selectedSpotID { model.setSpot(id) { $0.radius = r } }
        }
        return ToolRing(label: "Brush size", readout: String(format: "%.1f%%", v * 100), position: min(1, max(0, (v - lo) / span)), origin: 0,
                          begin: model.beginGesture, move: { set(lo + $0 * span) }, end: model.endGesture,
                          reset: { model.endGesture(); set(RetouchSettings().radius) }, adjust: { set(v + 0.001 * Double($0)) },
                          hint: "How big the next spot is, and the size of the selected one.",
                        scale: .plain, changed: v != RetouchSettings().radius, isLive: { model.gesturing })
    }

    /// The measuring runs off the main actor: slow in a debug build, and the rest of the editor stays usable meanwhile.
    private func findDust() {
        guard !finding, !full else { return }
        finding = true
        Task {
            var line = Self.unreadable, added = 0, failed = true
            if let l = await luma() {
                let specks = await Task.detached(priority: .userInitiated) { RetouchFinder.dust(in: l) }.value
                added = model.addSpots(specks, in: l); failed = false
                line = added > 0 ? Self.found : Self.noDust
            }
            result = Found(spots: model.recipe.spots.count, added: added, failed: failed)
            finding = false
            AccessibilityNotification.Announcement(line).post()
        }
    }
}
