import LatitudeKit
import Observation
import SwiftUI

/// The picture of the shot just taken, shown for a moment on the camera screen. One at a time: a new shot replaces it.
@MainActor @Observable final class QuickPreviewModel {
    private(set) var shot: CaptureModel.Preview?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private let seconds: Double
    @ObservationIgnored private let enabled: () -> Bool

    init(seconds: Double = 2, enabled: @escaping () -> Bool = { Preferences.quickPreview }) {
        self.seconds = seconds; self.enabled = enabled
    }

    /// The camera's newest preview, or nil when a shot has just fired (or failed). Shown only while the setting is on.
    func offer(_ new: CaptureModel.Preview?) {
        timer?.cancel()
        guard let new, enabled() else { shot = nil; return }
        shot = new
        timer = Task { [seconds] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self.shot = nil
        }
    }

    func dismiss() { offer(nil) }

    /// The card's place: 72 pt square, in the first spot from the bottom (just above the controls), at the screen's left or right edge, clear
    /// of every control, the dial's disc and anything in `avoid`; nil if there is none, when nothing is shown.
    static let side: CGFloat = 72
    static func place(layout: CameraLayout, size: CGSize, safe: Insets, avoid: [CGRect]) -> CGRect? {
        let r = layout.dialRadius
        let blocked = layout.keys + layout.tools + avoid + [layout.lens, layout.film, layout.status, layout.reading, layout.meter,
                                                              CGRect(x: layout.dialCentre.x - r, y: layout.dialCentre.y - r, width: 2 * r, height: 2 * r)]
        let xs = [safe.left + 12, size.width - safe.right - 12 - side]
        for y in stride(from: size.height - safe.bottom - 12 - side, through: safe.top + 12, by: -12) {
            for x in xs {
                let card = CGRect(x: x, y: y, width: side, height: side)
                if !blocked.contains(where: { $0.height > 0 && $0.insetBy(dx: -8, dy: -8).intersects(card) }) { return card }
            }
        }
        return nil
    }
}

/// The card: the picture, tapped to open the gallery on it.
struct QuickPreviewCard: View {
    let shot: CaptureModel.Preview
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Image(decorative: shot.image, scale: 1)
                .resizable().interpolation(.medium).scaledToFill()
                .frame(width: QuickPreviewModel.side, height: QuickPreviewModel.side)
                .clipShape(.rect(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.6), lineWidth: 1) }
                .upright()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Last photo")
        .accessibilityHint("Opens it in the gallery")
    }
}
