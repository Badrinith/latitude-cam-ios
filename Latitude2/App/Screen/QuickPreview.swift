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

    /// The card's place: 72 pt square, in the lowest free spot (just above the controls), as far toward the thumb's side (the dial's, or
    /// the right upright) as it goes there, inside the safe area and clear of every control, the dial's disc, the film rail and anything
    /// in `avoid`; nil if there is none, when nothing is shown. It may cover the callout, which is passing.
    static let side: CGFloat = 72
    /// On the open Duo (a quarter dial and a fold down the screen) it stays in the dial's panel, just outside the ring.
    static func place(layout: CameraLayout, size: CGSize, safe: Insets, avoid: [CGRect], fold: CGRect? = nil) -> CGRect? {
        let r = layout.dialRadius, quarter = layout.dial == .quarter, c = layout.dialCentre
        let disc = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
        let blocked = layout.keys + layout.tools + avoid + [layout.lens, layout.status, layout.reading, layout.meter, layout.film] + (quarter ? [] : [disc])
        var left = safe.left + 12, right = size.width - safe.right - 12 - side
        if quarter {
            // The dial's half of the screen: the fold, or the middle while the open Duo reports none.
            let fold = fold.flatMap { $0.height > $0.width ? $0 : nil } ?? CGRect(x: size.width / 2 - 20, y: 0, width: 40, height: size.height)
            if c.x > fold.midX { left = max(left, fold.maxX + 12) } else { right = min(right, fold.minX - 12 - side) }
        }
        // The quarter ring is a circle: the card clears its rim by 8 pt, not its square.
        func onRing(_ card: CGRect) -> Bool {
            quarter && hypot(c.x - min(max(c.x, card.minX), card.maxX), c.y - min(max(c.y, card.minY), card.maxY)) < r + 8
        }
        guard right >= left else { return nil }
        var xs = Array(stride(from: right, through: left, by: -4)) + [left]
        if layout.dial == .quarter && layout.dialCentre.x < size.width / 2 { xs.reverse() }    // a left hand: from the left
        for y in stride(from: size.height - max(safe.bottom, 34) - 12 - side, through: safe.top + 12, by: -4) {
            for x in xs {
                let card = CGRect(x: x, y: y, width: side, height: side)
                if !onRing(card), !blocked.contains(where: { $0.height > 0 && $0.insetBy(dx: -8, dy: -8).intersects(card) }) { return card }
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
