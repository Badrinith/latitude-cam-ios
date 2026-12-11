import SwiftUI

/// A design's first-use card: its name, what it does, and how to put it away. Shown once per design; a tap, or VoiceOver's
/// escape, dismisses it and records that it was seen.
struct DesignHint: View {
    let design: CameraDesign
    let onDismiss: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: dismiss) {
            VStack(alignment: .leading, spacing: 6) {
                Text(design.title).font(.headline)
                Text(design.line).font(.subheadline).foregroundStyle(.secondary)
                Text("Tap to start.").font(.footnote).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: 320, alignment: .leading)   // grows downward with Dynamic Type, never clipped
            .padding(16)
            .frame(minWidth: 44, minHeight: 44)
            .glassEffect(.regular, in: .rect(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Closes this hint.")
        .accessibilityAction(.escape, dismiss)
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96)))
    }

    private func dismiss() {
        Preferences.sawHint(design)
        onDismiss()
    }
}
