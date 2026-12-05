import AVFoundation
import SwiftUI

/// Shown once to a new user, before the camera permission prompt. The camera screen holds the feed until it closes.
struct FirstRunScreen: View {
    static let headingWhite = "Turn the ring."
    static let headingAmber = "Press the lens."
    static let steps = ["The ring sets whichever control is lit.",
                        "The lens magnifies the centre, so you can check focus.",
                        "Every frame keeps an untouched negative."]
    static let key = "Allow the camera"
    static let note = "Photos stay on this phone"

    /// Only a new user whose camera has not been asked; an update from the old app has been asked already.
    static func shouldShow(done: Bool, camera: AVAuthorizationStatus) -> Bool { !done && camera == .notDetermined }

    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 28) {
            Spacer()
            illustration.accessibilityHidden(true)
            VStack(spacing: 2) {
                Text(Self.headingWhite).foregroundStyle(.white)
                Text(Self.headingAmber).foregroundStyle(Color.amber)
            }
            .font(.system(size: 34, weight: .bold)).multilineTextAlignment(.center)
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(Self.steps.enumerated()), id: \.offset) { i, text in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(i + 1)").font(.system(size: 13, weight: .semibold, design: .monospaced)).foregroundStyle(Color.amber)
                        Text(text).foregroundStyle(.white.opacity(0.85))
                    }
                }
            }
            .font(.system(size: 16))
            .padding(24)
            .instrumentGlass(in: .rect(cornerRadius: 22))    // one glass card
            .padding(.horizontal, 20)
            Spacer()
            Button(action: allow) {
                Text(Self.key).font(.system(size: 18, weight: .semibold)).foregroundStyle(SettingsStyle.onAmber)
                    .frame(maxWidth: .infinity).padding(.vertical, 16)
                    .background(SettingsStyle.lit(Capsule()))
            }
            .padding(.horizontal, 32)
            Text(Self.note).font(.system(size: 12, design: .monospaced)).foregroundStyle(.white.opacity(0.55)).padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
        .environment(\.colorScheme, .dark)   // it opens onto the viewfinder, which stays dark
    }

    /// A glass half-ring, a lens circle and an amber pointer.
    private var illustration: some View {
        ZStack {
            Circle().trim(from: 0.5, to: 1).stroke(.white.opacity(0.35), lineWidth: 14).frame(width: 150, height: 150).offset(y: 40)
            Circle().fill(Color(white: 0.12)).overlay(Circle().stroke(.white.opacity(0.5), lineWidth: 2)).frame(width: 64, height: 64).offset(y: 40)
            Capsule().fill(Color.amber).frame(width: 5, height: 22).offset(y: -45)
        }
        .frame(height: 130)
    }

    /// Asked whatever the answer; the feed's own states handle allowed and refused.
    private func allow() {
        AVCaptureDevice.requestAccess(for: .video) { _ in
            DispatchQueue.main.async { Preferences.firstRunDone = true; onDone() }
        }
    }
}
