import AVFoundation
import AVKit
import ExtensionKit
import LockedCameraCapture
import SwiftUI

/// Film-Prograph on a locked phone, opened by the Camera Control, the Lock Screen button or the Action button. iOS closes it soon after
/// launch unless a live picture is up and the capture buttons are heard.
@main
struct LockedCameraExtension: LockedCameraCaptureExtension {
    var body: some LockedCameraCaptureExtensionScene {
        LockedCameraCaptureUIScene { session in LockedCameraScreen(session: session) }
    }
}

struct LockedCameraScreen: View {
    let session: LockedCameraCaptureSession
    @State private var camera: LockedCamera?
    @State private var taken = 0
    @State private var refused = 0
    @State private var busy = 0
    @State private var blink = false
    @State private var sentence: String?
    private let red = Color(red: 0xF0 / 255, green: 0x32 / 255, blue: 0x2B / 255)

    var body: some View {
        VStack(spacing: 24) {
            ZStack {
                if let camera { LockedPicture(camera: camera) }
                Color.black.opacity(blink ? 1 : 0)
                if let sentence {
                    Text(sentence).font(.callout.weight(.semibold)).multilineTextAlignment(.center).padding(20)
                        .background(.black.opacity(0.7), in: .rect(cornerRadius: 14)).padding(24)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack {
                Text(taken == 0 ? "" : "\(taken)").font(.title3.weight(.semibold)).monospacedDigit().contentTransition(.numericText())
                    .frame(width: 72, height: 44).accessibilityLabel(taken == 0 ? "" : "\(taken) taken")
                Spacer()
                Button(action: take) { Circle().fill(red).frame(width: 78, height: 78) }
                    .buttonStyle(.plain).accessibilityLabel("Take photograph")
                Spacer()
                Button("Open", action: open).font(.system(size: 15, weight: .semibold)).buttonStyle(.plain)
                    .frame(width: 72, height: 44).glassEffect(.regular.interactive(), in: .capsule)
                    .accessibilityLabel("Open Film-Prograph")
            }
            .padding(.horizontal, 28).padding(.bottom, 12)
        }
        .foregroundStyle(.white)
        .background(.black)
        .environment(\.colorScheme, .dark)
        .onCameraCaptureEvent { if $0.phase == .ended { take() } }
        .sensoryFeedback(.impact(weight: .medium), trigger: taken)
        .sensoryFeedback(.error, trigger: refused)
        .onAppear(perform: begin)
        .onDisappear { camera?.stop() }
    }

    private func begin() {
        guard camera == nil else { camera?.start(); return }
        let made = LockedCamera(folder: session.sessionContentURL) { kept in
            busy -= 1
            if kept { withAnimation { taken += 1 } } else { refused += 1; sentence = "The photograph could not be kept." }
        }
        camera = made
        Task {
            // Asking also keeps iOS from closing the extension; a locked phone sends the person to the app to answer.
            guard await AVCaptureDevice.requestAccess(for: .video) else { sentence = "Open Film-Prograph to allow the camera."; return }
            made.start()
        }
    }

    private func take() {
        guard let camera, busy < 3 else { return }           // a held button or a fast finger does not pile up shots
        busy += 1; sentence = nil; blink = true
        camera.take()
        Task { try? await Task.sleep(for: .milliseconds(90)); blink = false }
    }

    private func open() {
        Task {
            do { try await session.openApplication(for: NSUserActivity(activityType: NSUserActivityTypeLockedCameraCapture)) }
            catch { sentence = "Unlock the iPhone to open Film-Prograph." }
        }
    }
}

/// The live picture, whole, as the app's viewfinder shows it.
private struct LockedPicture: UIViewRepresentable {
    let camera: LockedCamera
    final class Picture: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
    func makeUIView(context: Context) -> Picture {
        let view = Picture()
        view.preview.session = camera.session; view.preview.videoGravity = .resizeAspect
        camera.follow(view.preview)
        return view
    }
    func updateUIView(_ view: Picture, context: Context) {}
}
