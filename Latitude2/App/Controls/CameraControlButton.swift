import AVKit
import LatitudeKit
import SwiftUI

/// What the iPhone's Camera Control button offers: the lit key's ladder, and the stop it is on.
struct ButtonLadder: Equatable { var title: String; var symbol: String; var labels: [String]; var selected: Int }

extension ButtonLadder {
    /// The picker's name for a stop.
    func pickerTitle(_ i: Int) -> String { labels.indices.contains(i) ? labels[i] : "" }
}

extension ControlsModel {
    /// A control's own ladder, and the stop it is on.
    func buttonLadder(_ key: ControlKey) -> ButtonLadder {
        let ladder = dial.ladders[key]
        let (title, symbol) = switch key {
        case .shutter: ("Shutter", "button.programmable")
        case .iso: ("ISO", "film")
        case .aperture: ("Aperture", "camera.aperture")
        case .focus: ("Focus", "dot.viewfinder")
        case .whiteBalance: ("White Balance", "thermometer.medium")
        case .tint: ("Tint", "paintpalette")
        case .exposure: ("Exposure", "plus.forwardslash.minus")
        }
        return ButtonLadder(title: title, symbol: symbol, labels: ladder?.stops.map(\.label) ?? [],
                            selected: dial.index[key] ?? ladder?.autoIndex ?? 0)
    }
}

extension FilmDeck {
    /// The Camera Control's four, in this order: zoom, exposure, film, and the control used last.
    var buttonLadders: [ButtonLadder] {
        let back = backs
        return [ButtonLadder(title: "Zoom", symbol: "plus.magnifyingglass", labels: back.map(\.label),
                             selected: lens.flatMap { back.firstIndex(of: $0) } ?? back.firstIndex { $0.zoom == 1 } ?? 0),
                controls.buttonLadder(.exposure),
                ButtonLadder(title: "Film", symbol: "film.stack", labels: labels(.film), selected: index(.film)),
                controls.buttonLadder(last)]
    }
    func select(ladder: Int, stop: Int) {
        switch ladder {
        case 0: if backs.indices.contains(stop) { choose(backs[stop]) }
        case 1:
            if open != nil, open != .exposure { fold() }
            controls.select(.exposure, index: stop)
        case 2: if open != .film { unfold(.film) }; choose(.film, stop)
        default: if let c = FilmControl(last) { controls.show(last); choose(c, stop); if open == nil { controls.finish() } }
        }
    }
}

/// Keeps the Camera Control button's four on what the camera is set to, and makes its press do what lifting from the button does.
/// Takes no touches and shows nothing; on a phone without the button the feed adds no control.
struct CameraControlButton: View {
    let deck: FilmDeck
    let feed: CameraFeed?

    var body: some View {
        let model = deck.controls
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: deck.buttonLadders, initial: true) { _, ladders in
                feed?.showOnButton(ladders, onSelect: { [weak deck = deck] in deck?.select(ladder: $0, stop: $1) })   // weak: the feed keeps it
            }
            // The press is the shutter: resting on it holds, letting go fires. The haptic is the app's own, so the system's sound is off.
            .onCameraCaptureEvent(defaultSoundDisabled: true) { event in
                switch event.phase {
                case .began: if deck.isWound { deck.settle(wind: 0) } else { model.lensRested() }   // wound back, it returns first
                case .ended: model.lensLifted(fired: true)
                case .cancelled: model.lensLifted(fired: false)
                @unknown default: break
                }
            }
    }
}
