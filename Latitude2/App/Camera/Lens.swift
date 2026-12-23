import Foundation

/// One of the phone's cameras: a back lens by its zoom relative to the wide (0.5, 1, 3), or the front camera.
/// `id` is the device's unique ID (stable across launches), or a made-up one for the synthetic feed.
struct Lens: Hashable, Sendable {
    var id: String
    var zoom: Double
    var front = false

    /// A crop of a 48 MP sensor at its full-quality zoom (the main's 2×, the telephoto's 8×) is the camera's ID, "@", and the zoom
    /// on that camera: "<id>@2". `device` is the camera to run, `crop` the zoom to set on it.
    var device: String { String(id.split(separator: "@", maxSplits: 1).first ?? "") }
    var crop: Double { id.split(separator: "@").dropFirst().first.flatMap { Double($0) } ?? 1 }

    /// The zoom as the system camera writes it: "0.5", "1", "3", "2.5".
    var number: String { zoom.rounded() == zoom ? String(Int(zoom)) : String(format: "%g", (zoom * 10).rounded() / 10) }
    /// On the button: "0.5" (no room for the sign), "1×", "3×"; empty for the front camera, which shows a glyph.
    var label: String { front ? "" : zoom < 1 ? number : number + "×" }
    /// What VoiceOver says for it, and the menu's line.
    var spoken: String {
        if front { return "Front" }
        let kind = zoom < 1 ? "Ultra wide" : zoom == 1 ? "Wide" : crop > 1 ? "Crop" : "Telephoto"
        return "\(kind) \(number)×"
    }

    /// The back lenses in zoom order, then the front.
    static func sorted(_ lenses: [Lens]) -> [Lens] {
        lenses.sorted { ($0.front ? 1 : 0, $0.zoom) < ($1.front ? 1 : 0, $1.zoom) }
    }

    /// The next back lens, round the list; from the front camera, the wide (or the first back lens).
    static func nextBack(after lens: Lens?, in lenses: [Lens]) -> Lens? {
        let back = sorted(lenses).filter { !$0.front }
        guard let lens, !lens.front, let at = back.firstIndex(of: lens) else { return back.first { $0.zoom == 1 } ?? back.first }
        return back[(at + 1) % back.count]
    }

    /// The camera to run for a zoom, as a lens with its crop, and the lens of `back` it counts as.
    static func at(_ zoom: Double, in back: [Lens], running: String?, settled: Bool) -> (run: Lens, counts: Lens)? {
        let cameras = back.filter { $0.crop == 1 }
        guard let counts = back.last(where: { $0.zoom <= zoom * 1.001 }) ?? back.first,
              let best = cameras.last(where: { $0.zoom <= zoom * 1.001 }) ?? cameras.first else { return nil }
        let now = cameras.first { $0.device == running }, camera = !settled && now.map { $0.zoom <= zoom * 1.001 } == true ? now! : best
        let crop = max(1, zoom / camera.zoom)
        return (Lens(id: crop < 1.001 ? camera.id : "\(camera.id)@\(crop)", zoom: zoom), counts)
    }

    /// The remembered lens where this phone has it, else the wide, else whatever there is.
    static func chosen(id: String?, in lenses: [Lens]) -> Lens? {
        lenses.first { $0.id == id } ?? lenses.first { !$0.front && $0.zoom == 1 } ?? sorted(lenses).first
    }

    static let syntheticMacro = Lens(id: "synthetic.0.5@2", zoom: 1)
    /// The fake set the synthetic feed offers, so the picker can be shown and tested in the simulator.
    static let synthetic = [Lens(id: "synthetic.0.5", zoom: 0.5), Lens(id: "synthetic.1", zoom: 1), Lens(id: "synthetic.1@2", zoom: 2),
                            Lens(id: "synthetic.4", zoom: 4), Lens(id: "synthetic.4@2", zoom: 8), Lens(id: "synthetic.front", zoom: 1, front: true)]
}

/// A camera whose lens can be chosen. The choice is remembered in Preferences.
@MainActor protocol LensCamera: AnyObject {
    var lenses: [Lens] { get }
    var lens: Lens? { get }
    /// The device in use, whichever lens the zoom counts as.
    var runs: String? { get }
    /// The ultra wide at the wide's field, focusing as near as it can; nil where it has no focus of its own. Not one of `lenses`.
    var macro: Lens? { get }
    func choose(_ lens: Lens)
    /// Any zoom among the back lenses. While a finger slides (`settled` false) the camera that is running is kept where it can show it.
    func zoom(to zoom: Double, settled: Bool)
}
