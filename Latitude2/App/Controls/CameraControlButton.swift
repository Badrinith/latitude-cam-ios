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
/// Given a deck as `set`, the button offers `buttonSet` instead: several pickers, one design's choice. The set's film steps go
/// through the deck, so the screen's refusals and the wall apply.
struct CameraControlButton: View {
    let model: ControlsModel
    let feed: CameraFeed?
    @Binding var lensTurns: Int       // bumped whenever a lens is chosen, here or on the screen: the camera is not observable
    var set: CameraDeck? = nil
    @State private var filmSettle = FilmSettle()

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: ladders, initial: true) { _, ladders in
                if let deck = set {
                    feed?.showOnButton(set: ladders.map { ($0, handler(for: $0.title, deck: deck)) },
                                       onInactive: { [filmSettle] in filmSettle.flush() })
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
        guard let deck = set else { return [ladder] }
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
            // Only the stock the slide rests on loads: each load mid-roll would start a roll. The step is measured at load time.
            return { [filmSettle] i in
                filmSettle.report(i, live: { FilmStock.all.firstIndex { $0.id == deck.liveFilm.id } ?? 0 }, load: deck.stepFilm)
            }
        case "Lens": return zooming
        default:
            guard let key = ControlKey.allCases.first(where: { ControlsModel.title(of: $0).title == title }) else {
                assertionFailure("No handler for the \(title) picker"); return { _ in }
            }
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

/// A film slide on the Camera Control reports every stock it passes. Only the one it rests on (about 0.4 s without a report, or the
/// overlay closing) is loaded, once, as a step from the film loaded at that moment, held within `FilmStock.all`.
@MainActor final class FilmSettle {
    private var pending: (target: Int, live: () -> Int, load: (Int) -> Void)?
    private var wait: Task<Void, Never>?
    private let quiet: Duration

    init(quiet: Duration = .milliseconds(400)) { self.quiet = quiet }

    func report(_ target: Int, live: @escaping () -> Int, load: @escaping (Int) -> Void) {
        pending = (target, live, load)
        wait?.cancel()
        wait = Task { [weak self, quiet] in
            try? await Task.sleep(for: quiet)
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    func flush() {
        wait?.cancel(); wait = nil
        guard let (target, live, load) = pending else { return }
        pending = nil
        let by = min(max(target, 0), FilmStock.all.count - 1) - live()
        if by != 0 { load(by) }
    }
}
