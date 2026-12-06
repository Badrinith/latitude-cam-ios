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
        let key = dial.lit
        let ladder = dial.ladders[key]
        let (title, symbol) = switch key {
        case .shutter: ("Shutter", "timer")
        case .iso: ("ISO", "camera.aperture")
        case .aperture: ("Aperture", "f.cursive")
        case .focus: ("Focus", "scope")
        case .whiteBalance: ("White Balance", "thermometer.medium")
        }
        return ButtonLadder(title: title, symbol: symbol, labels: ladder?.stops.map(\.label) ?? [],
                            selected: dial.index[key] ?? ladder?.autoIndex ?? 0)
    }
}

/// Keeps the Camera Control button on the lit key, and makes its press do what lifting from the lens does.
/// Takes no touches and shows nothing; on a phone without the button the feed adds no control.
struct CameraControlButton: View {
    let model: ControlsModel
    let feed: CameraFeed?

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: model.buttonLadder, initial: true) { _, ladder in
                feed?.showOnButton(ladder, onSelect: Self.selecting(on: model))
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

    /// Weak: the feed keeps the callback, and the model keeps the feed.
    private static func selecting(on model: ControlsModel) -> @MainActor @Sendable (Int) -> Void {
        { [weak model] in model?.select(index: $0) }
    }
}
