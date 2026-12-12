import AVKit
import LatitudeKit
import SwiftUI

/// What the iPhone's Camera Control button offers: the lit key's ladder, and the stop it is on.
struct ButtonLadder: Equatable { var title: String; var symbol: String; var labels: [String]; var selected: Int }

extension ButtonLadder {
    /// The picker's name for a stop. Only focus leaves stops unnamed; its stop i is position i on the 1–19 scale between NEAR and FAR,
    /// as the key and the dial show it.
    func pickerTitle(_ i: Int) -> String {
        guard labels.indices.contains(i) else { return "" }
        return labels[i].isEmpty ? "\(i)" : labels[i]
    }
}

extension ControlsModel {
    /// Nothing to offer with Pro off: an empty ladder takes the picker away.
    var buttonLadder: ButtonLadder {
        guard isPro else { return ButtonLadder(title: "", symbol: "", labels: [], selected: 0) }
        return ladder(for: dial.lit)
    }

    static func title(of key: ControlKey) -> (title: String, symbol: String) {
        switch key {
        case .shutter: ("Shutter", "timer")
        case .iso: ("ISO", "camera.aperture")
        case .aperture: ("Aperture", "f.cursive")
        case .focus: ("Focus", "scope")
        case .whiteBalance: ("White Balance", "thermometer.medium")
        }
    }

    func ladder(for key: ControlKey) -> ButtonLadder {
        let ladder = dial.ladders[key], (title, symbol) = Self.title(of: key)
        return ButtonLadder(title: title, symbol: symbol, labels: ladder?.stops.map(\.label) ?? [],
                            selected: dial.index[key] ?? ladder?.autoIndex ?? 0)
    }

    /// The set one design puts on the Camera Control: exposure compensation, with Pro on the keys, then the film and the lens.
    /// A ladder with nothing to choose (no stops, or one) is left out.
    func buttonSet(film: FilmStock, lenses: [Lens], lens: Lens?) -> [ButtonLadder] {
        let thirds = Int((bias * 3).rounded())
        let exposure = ButtonLadder(title: "Exposure", symbol: "plusminus.circle", labels: (-9...9).map(Self.biasNumber), selected: thirds + 9)
        let keys: [ControlKey] = isPro ? [.shutter, .iso, .focus, .whiteBalance] : []
        let films = ButtonLadder(title: "Film", symbol: "film", labels: FilmStock.all.map(\.name),
                                 selected: FilmStock.all.firstIndex { $0.id == film.id } ?? 0)
        var zoom = ButtonLadder.zoom(lenses, at: lens)
        zoom.title = "Lens"
        return ([exposure] + keys.map(ladder(for:)) + [films, zoom]).filter { $0.labels.count > 1 }
    }
}

extension ButtonLadder {
    /// The back lenses as a zoom ("0.5", "1×", "2×", ...), as in Apple's Camera; on the wide when the lens is the front or unknown.
    static func zoom(_ lenses: [Lens], at lens: Lens?) -> ButtonLadder {
        let back = Lens.sorted(lenses).filter { !$0.front }
        return ButtonLadder(title: "Zoom", symbol: "plus.magnifyingglass", labels: back.map(\.label),
                            selected: lens.flatMap { back.firstIndex(of: $0) } ?? back.firstIndex { $0.zoom == 1 } ?? 0)
    }
}

/// Keeps the Camera Control button on the lit key, and makes its press do what lifting from the lens does.
/// Takes no touches and shows nothing; on a phone without the button the feed adds no control.
/// With `set` (and a deck), the button offers `buttonSet` instead: several pickers, one design's choice.
struct CameraControlButton: View {
    let model: ControlsModel
    let feed: CameraFeed?
    @Binding var lensTurns: Int       // bumped whenever a lens is chosen, here or on the screen: the camera is not observable
    var set = false
    var deck: CameraDeck? = nil       // the set's film steps go through it, so the screen's refusals and the wall apply

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: ladders, initial: true) { _, ladders in
                if let deck, set {
                    feed?.showOnButton(set: ladders.map { ($0, handler(for: $0.title, deck: deck)) })
                } else if let ladder = ladders.first {
                    feed?.showOnButton(ladder, onSelect: model.isPro ? Self.selecting(on: model) : zooming)
                }
            }
            // The press is the lens: resting on it holds, letting go fires. The haptic is the app's own, so the system's sound is off.
            .onCameraCaptureEvent(defaultSoundDisabled: true) { event in
                switch event.phase {
                case .began: model.lensRested()
                case .ended: model.lensLifted(fired: true)
                case .cancelled: model.lensLifted(fired: false)
                @unknown default: break
                }
            }
    }

    /// The set, or today's single ladder.
    private var ladders: [ButtonLadder] {
        guard set, let deck else { return [ladder] }
        _ = lensTurns
        return model.buttonSet(film: deck.film, lenses: feed?.lenses ?? [], lens: feed?.lens)
    }

    /// With Pro on, the lit key's ladder; with it off, the back lenses as a zoom ("0.5", "1×", "2×", ...), as in Apple's Camera.
    /// `lensTurns` follows a lens chosen on the screen, so the picker's stop moves with it.
    private var ladder: ButtonLadder {
        _ = lensTurns
        guard !model.isPro, let feed else { return model.buttonLadder }
        return ButtonLadder.zoom(feed.lenses, at: feed.lens)
    }

    /// What a slide on one of the set's pickers does: the bias by thirds, a key lit and turned, a film stepped, a lens chosen.
    private func handler(for title: String, deck: CameraDeck) -> @MainActor @Sendable (Int) -> Void {
        switch title {
        case "Exposure": return { [weak model] i in
            guard let model else { return }
            model.nudgeBias(i - 9 - Int((model.bias * 3).rounded()))
        }
        case "Film":
            let at = FilmStock.all.firstIndex { $0.id == deck.film.id } ?? 0, step = deck.stepFilm
            return { i in step(i - at) }
        case "Lens": return zooming
        default:
            guard let key = ControlKey.allCases.first(where: { ControlsModel.title(of: $0).title == title }) else { return { _ in } }
            return { [weak model] i in model?.light(key); model?.select(index: i) }
        }
    }

    private static func back(_ feed: CameraFeed) -> [Lens] { Lens.sorted(feed.lenses).filter { !$0.front } }

    private var zooming: @MainActor @Sendable (Int) -> Void {
        { [weak feed, lensTurns = $lensTurns] i in
            guard let feed else { return }
            let back = Self.back(feed)
            guard back.indices.contains(i) else { return }
            feed.choose(back[i])
            lensTurns.wrappedValue += 1
        }
    }

    /// Weak: the feed keeps the callback, and the model keeps the feed.
    private static func selecting(on model: ControlsModel) -> @MainActor @Sendable (Int) -> Void {
        { [weak model] in model?.select(index: $0) }
    }
}
