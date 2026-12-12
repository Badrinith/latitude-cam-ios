import CoreGraphics
import LatitudeKit

/// The looks the camera screen can wear. The owner picks one in Settings; the camera reads it when settings closes.
enum CameraDesign: String, CaseIterable {
    case classic, pop, loaded, sheet, edge, strata

    var title: String { self == .edge ? "Edge & Island" : rawValue.capitalized }

    /// One sentence for the settings row.
    var line: String {
        switch self {
        case .classic: "The dial and keys you know."
        case .pop: "A chunky toy camera: three big keys and a flap of wheels."
        case .loaded: "A loaded camera back: wind on, count frames, read the edge print."
        case .sheet: "The roll is the camera: the next empty frame is the shutter."
        case .edge: "Hands on the Camera Control, eyes on the island."
        case .strata: "Light, through glass, onto film: three sheets to lift."
        }
    }

    /// The first-use card's words: the settings row's line, then what the design's own controls do not show.
    var hint: String {
        switch self {
        case .classic: line
        case .pop: line + " Tap LIGHT to open the wheels, then roll them."
        case .loaded: line + " Stroke the lever to wind on, or let it wind for you in Settings."
        case .sheet: line + " Touch a setting under the frame to turn the strip into its ruler."
        case .edge: line + " Drag across the island to set it, tap it for the next setting in Pro, pull it down for the roll."
        case .strata: line + " Lift a sheet's edge at the foot to reach its controls."
        }
    }

    /// The designs that are built; each later one is added here when it is drawn.
    static var offered: [CameraDesign] { [.classic, .pop, .loaded, .sheet, .edge, .strata] }
}

extension CameraDesign {
    /// What the screen draws: the chosen design only on an upright phone, with no fold and no hinge; Classic everywhere else.
    static func shown(chosen: CameraDesign, wide: Bool, fold: CGRect?, hinge: Hinge) -> CameraDesign {
        wide || fold != nil || hinge != .none ? .classic : chosen
    }

    /// Settings closed with `now` chosen where `was` was: whether what is drawn (`shown`, before the change) stays as it is. Only then
    /// may the walkthrough start at once; otherwise the change of what is drawn starts it when Classic comes up.
    static func shownStays(was: CameraDesign, now: CameraDesign, shown: CameraDesign) -> Bool { now == was || shown != was }
}
