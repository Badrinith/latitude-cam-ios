import Foundation

/// The looks the camera screen can wear. The owner picks one in Settings; the camera reads it when settings closes.
enum CameraDesign: String, CaseIterable {
    case classic, pop, loaded, bare

    var title: String { rawValue.capitalized }

    /// One sentence for the settings row.
    var line: String {
        switch self {
        case .classic: "The dial and keys you know."
        case .pop: "A chunky toy camera: three big keys and a flap of wheels."
        case .loaded: "A loaded camera back: wind on, count frames, read the edge print."
        case .bare: "Nothing on screen but the picture: drag for light and film."
        }
    }

    /// The designs that are built; each later one is added here when it is drawn.
    static var offered: [CameraDesign] { [.classic] }
}
