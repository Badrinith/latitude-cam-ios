import AVFoundation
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

/// One thing a slide on the Camera Control can change.
enum ButtonControl: String, CaseIterable {
    case zoom, exposure, film, shutter, aperture, iso, focus, white, tint, last

    /// Its hole in the film's edge; nil for the zoom and the control used last.
    var control: FilmControl? {
        switch self {
        case .zoom, .last: nil
        case .exposure: .exposure; case .film: .film; case .shutter: .shutter; case .aperture: .aperture; case .iso: .iso; case .focus: .focus; case .white: .white; case .tint: .tint
        }
    }
    var name: String { control?.name ?? (self == .zoom ? "Zoom" : "Last used") }
}

/// What the Camera Control offers, chosen in Settings.
enum ButtonMode: String, CaseIterable {
    case everyday, manual, zoom, own

    var title: String { switch self { case .everyday: "Everyday"; case .manual: "Manual"; case .zoom: "Zoom only"; case .own: "Your own" } }
    /// Nil for the person's own, which `Preferences.buttonOwn` holds.
    var controls: [ButtonControl]? {
        switch self {
        case .everyday: [.zoom, .exposure, .film, .last]
        case .manual: [.shutter, .iso, .focus, .white]
        case .zoom: [.zoom]
        case .own: nil
        }
    }
    /// The most iOS puts on the button.
    static let most = 4
    /// What can be picked for one's own. Not the one used last: it would change places with a picked one while that is being turned.
    static let picks = ButtonControl.allCases.filter { $0 != .last }
    /// This iPhone has the button. The simulator has none, and shows the page all the same.
    static let hasButton: Bool = {
        #if targetEnvironment(simulator)
        true
        #else
        AVCaptureSession().supportsControls
        #endif
    }()
}

/// What a picker on the Camera Control stands on, so that only a value it did not say itself is pushed to it.
struct ButtonEcho {
    var shows: Int                       // the stop it last reported or was given
    private var said: [Int] = []         // what it has reported and the model has not passed yet
    init(shows: Int) { self.shows = shows }
    mutating func heard(_ index: Int) { shows = index; said.append(index) }
    /// Whether the model's stop must be pushed to the picker.
    mutating func pushes(_ index: Int) -> Bool {
        if let i = said.firstIndex(of: index) { said.removeFirst(i); return false }
        guard index != shows else { return false }
        shows = index; said = []
        return true
    }
}

extension FilmDeck {
    /// The Camera Control's, in the order chosen.
    var buttonLadders: [ButtonLadder] {
        buttonControls.map { c in
            switch c {
            case .zoom:
                let back = backs
                return ButtonLadder(title: "Zoom", symbol: "plus.magnifyingglass", labels: back.map(\.label),
                                    selected: lens.flatMap { back.firstIndex(of: $0) } ?? back.firstIndex { $0.zoom == 1 } ?? 0)
            case .film: return ButtonLadder(title: "Film", symbol: "film.stack", labels: labels(.film), selected: index(.film))
            default: return controls.buttonLadder(c.control?.key ?? last)
            }
        }
    }
    func select(ladder: Int, stop: Int) {
        guard buttonControls.indices.contains(ladder) else { return }
        switch buttonControls[ladder] {
        case .zoom: if backs.indices.contains(stop) { choose(backs[stop]) }
        case .exposure:
            if open != nil, open != .exposure { fold() }
            controls.select(.exposure, index: stop)
        case .film: if stocks.indices.contains(stop) { go(to: stocks[stop]) }      // opened, their order may change
        case let c:
            let key = c.control?.key ?? last
            if let c = FilmControl(key) { controls.show(key); choose(c, stop); if open == nil { controls.finish() } }
        }
    }
}

/// Keeps what the Camera Control button offers on what the camera is set to, and makes its press do what lifting from the button does.
/// On the camera screen itself, not a view that takes no touches: iOS sends the press to its own Camera when nothing on screen hears it.
struct CameraControlButton: ViewModifier {
    let deck: FilmDeck
    let feed: CameraFeed?

    func body(content: Content) -> some View {
        let model = deck.controls
        content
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
