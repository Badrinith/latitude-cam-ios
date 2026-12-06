import SwiftUI

enum CameraStyleID: String, CaseIterable { case rollei, hood, thumbArc, drums, instrument, signal, leverSlide, lensRings, safelight, filmBox }

enum ValueControl { case knob, fixedDial, wheel, drum, slide, tab }   // rings are a style flag
enum WindControl { case crank, lever, strip }
enum MeterKind { case needle, ladder }

/// Surfaces are AnyShapeStyle where the prototype CSS uses a gradient.
struct StyleMaterials {
    let body: AnyShapeStyle
    let knurl: Color
    let cap: AnyShapeStyle
    let ink: Color
    let muted: Color
    let accent: Color
    let meterFace: AnyShapeStyle
    let meterTick: Color
    let needle: Color
    let release: AnyShapeStyle
    let releaseSide: Color
    /// Knob engraving where ink would vanish on a light cap.
    var engraving: Color? = nil
    /// Signal's colour-coded encoders; nil elsewhere.
    var focusColor: (face: Color, edge: Color)? = nil
    var shutterColor: (face: Color, edge: Color)? = nil
    var apertureColor: (face: Color, edge: Color)? = nil
    /// Crank base, loupe and release ring where they aren't the knob cap (Lever & Slide's chrome).
    var plate: AnyShapeStyle? = nil
    /// Crank arm, hub, handle and wind ring where the chrome crank doesn't fit the style.
    var crank: (arm: Color, hub: Color, handle: Color, ring: Color)? = nil
    /// Knob knurl: tooth count, the tooth's share of its pitch, and its colour over `knurl`.
    var teeth: (count: Int, duty: Double, color: Color) = (72, 0.5, .black.opacity(0.45))
    /// A printed ring on the knob cap (Film Box's paper disc).
    var capRing: Color? = nil
    /// The needle meter's bezel and pivot (Instrument's brass).
    var meterBezel: Color? = nil
    /// Light instead of material (Safelight): outline knobs, glowing arm and release, no sheen.
    var glow = false
}

struct CameraStyle: Identifiable {
    let id: CameraStyleID
    let name: String
    let line: String
    let materials: StyleMaterials
    let focus: ValueControl
    let shutter: ValueControl
    let aperture: ValueControl
    let wind: WindControl
    let meter: MeterKind
    let tall: PanelArrangement?
    let wide: PanelArrangement?
    let rings: Bool
    let arc: Bool
    let hood: Bool
    let color: Bool

    /// Arc, else tall when w/h <= 1.15, else wide; wide falls back to tall if a control would be under 44 pt.
    func frames(in panel: CGSize) -> [PanelArea: CGRect] {
        guard !arc, let tall, let wide else { return ArcPlacement.frames(in: panel) }
        if panel.width / panel.height > 1.15 {
            let f = wide.frames(in: panel)
            let fits = f.allSatisfy { $0.key == .meter || $0.key == .roll || min($0.value.width, $0.value.height) >= 44 }
            if fits { return f }
        }
        return tall.frames(in: panel)
    }

    static var all: [CameraStyle] { CameraStyles.all }
    static func named(_ raw: String) -> CameraStyle {
        all.first { $0.id.rawValue == raw } ?? all.first { $0.id == .thumbArc }!
    }
}
