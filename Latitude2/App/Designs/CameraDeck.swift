import SwiftUI
import LatitudeKit

/// What a design is given to draw: the live picture, the one shared controls model and what it needs of the screen. Every design
/// acts through these closures, so the gallery, settings, the film sheet and the lens behave as they do in Classic.
@MainActor struct CameraDeck {
    let picture: AnyView                 // the viewfinder with its focus tap
    let controls: ControlsModel          // one for the screen, whatever design is up: exposure compensation survives a switch
    let capture: CaptureModel?
    let film: FilmStock
    let size: CGSize
    let safe: Insets
    let hand: Hand
    let openGallery: () -> Void
    let openSettings: () -> Void
    let openFilmSheet: () -> Void
    let onStepFilm: (Int) -> Void
    let onStepLens: (Int) -> Void
    let onSetPro: (Bool) -> Void

    /// The screen's own film step (Classic's rail), shared, so the ends behave as Classic's: the list wraps round.
    func stepFilm(_ by: Int) { onStepFilm(by) }
    func stepLens(_ by: Int) { onStepLens(by) }
    func setPro(_ on: Bool) { onSetPro(on) }

    /// A design's drawing. Classic is drawn by the screen itself; each later design adds its case here.
    @ViewBuilder static func view(for design: CameraDesign, deck: CameraDeck) -> some View {
        switch design {
        case .classic, .pop, .loaded, .bare: deck.picture
        }
    }
}
