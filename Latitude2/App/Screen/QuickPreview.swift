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
}
