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
    var lens: Lens? = nil                 // the lens in use, read afresh whenever a lens is chosen
    var lenses: [Lens] = []               // every lens, in the wheel's order (`Lens.wheel`)
    var preview: QuickPreviewModel? = nil // the last shot, for a design that draws its own quick preview
    var openShot: (CaptureModel.Preview) -> Void = { _ in }   // the gallery, on that shot
    var winder: Winder? = nil              // Loaded's wind lever, while Loaded is shown

    /// A film `by` places along `FilmStock.all`. Past the first or last stock nothing changes and the end stop is felt; otherwise the
    /// screen's own step (Classic's rail) loads it, with its refusals and detent. Classic's rail itself still wraps round.
    func stepFilm(_ by: Int) {
        guard by != 0 else { return }
        let at = FilmStock.all.firstIndex { $0.id == liveFilm.id } ?? 0
        guard FilmStock.all.indices.contains(at + by) else { return controls.wall() }
        onStepFilm(by)
    }
    /// The film loaded now, as the screen reads it; `film` is the one this deck was drawn with.
    var liveFilm: FilmStock { capture.map { FilmStock.stock(id: $0.roll?.stockID ?? CaptureModel.firstStock) } ?? film }
    /// A lens `by` places along every lens (the front camera first, then the back by zoom), round the list.
    func stepLens(_ by: Int) { onStepLens(by) }
    /// `to`, as the lens step reaches it: the places between it and the lens in use, along the wheel.
    func chooseLens(_ to: Lens) {
        guard let at = lenses.firstIndex(where: { $0 == lens }), let there = lenses.firstIndex(of: to), there != at else { return }
        stepLens(there - at)
    }
    func setPro(_ on: Bool) { onSetPro(on) }

    /// The frame size a design fits to: the newest `seen` at once when it keeps the `held` size's orientation (another camera's
    /// aspect), else the held one (a flip's frames are dropped by the renderer until the screen turns).
    nonisolated static func fitSize(seen: CGSize?, held: CGSize?) -> CGSize? {
        guard let seen, let held, (seen.width > seen.height) == (held.width > held.height) else { return held }
        return seen
    }

    /// Where a `frame`-shaped picture sits in a design's rect of `size`: as large as fits, centred, so it is never stretched or
    /// cropped (what is seen is what is saved) and the design's own ground shows round it. With no frame size yet, the whole rect.
    nonisolated static func fit(_ frame: CGSize, in size: CGSize) -> CGRect {
        guard frame.width > 0, frame.height > 0 else { return CGRect(origin: .zero, size: size) }
        let scale = min(size.width / frame.width, size.height / frame.height)
        let w = frame.width * scale, h = frame.height * scale
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }

    /// A design's drawing. Classic is drawn by the screen itself; each later design adds its case here.
    @ViewBuilder static func view(for design: CameraDesign, deck: CameraDeck) -> some View {
        switch design {
        case .pop: PopScreen(deck: deck)
        case .loaded: LoadedScreen(deck: deck)
        case .sheet: SheetScreen(deck: deck)
        case .strata: StrataScreen(deck: deck)
        case .wellglass: WellglassScreen(deck: deck)
        case .drop: DropScreen(deck: deck)
        case .classic: deck.picture
        }
    }
}

/// Draws `content` as a view of its own: what it reads of the controls model (Pro's keys move with every exposure reading) redraws
/// only it, not the design around it.
struct Leaf<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View { content() }
}
