import AVFoundation
import AVKit
import ExtensionKit
import LatitudeKit
import LockedCameraCapture
import os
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
    @State private var film: LockedFilm?
    @State private var filmName = ""
    private static let log = Logger(subsystem: "com.latitude.cam.two", category: "locked")
    @State private var shape = CGSize.zero           // the film's frames, for its layer
    private let red = Color(red: 0xF0 / 255, green: 0x32 / 255, blue: 0x2B / 255)

    var body: some View {
        VStack(spacing: 24) {
            Text(filmName.uppercased()).font(.custom("DINAlternate-Bold", fixedSize: 13)).padding(.bottom, -14)
            ZStack {
                if let camera { LockedPicture(camera: camera, film: film, shape: shape) }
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
        .onCameraCaptureEvent { event in
            Self.log.notice("press \(String(describing: event.phase), privacy: .public)")
            if event.phase == .ended { take() }
        }
        .onReceive(NotificationCenter.default.publisher(for: CaptureIntent.asked)) { _ in
            Self.log.notice("asked to open, running \(camera?.isRunning == true)")
            if camera?.isRunning == true { take() }        // not at launch: the camera is not up yet
        }
        // iOS takes the screen down and puts it back when it gives the button away. A photograph on its way is not cut off.
        .onReceive(NotificationCenter.default.publisher(for: UIScene.didActivateNotification)) { _ in if busy == 0 { camera?.renew() } }
        .sensoryFeedback(.impact(weight: .medium), trigger: taken)
        .sensoryFeedback(.error, trigger: refused)
        .onAppear(perform: begin)
        .onDisappear { camera?.stop() }
    }

    private func begin() {
        guard camera == nil else { camera?.start(); return }
        Task {
            let told = (try? await CaptureIntent.appContext) ?? nil       // nil until the app has been opened once
            guard camera == nil else { return }
            Self.log.notice("opened; film \(told?.film ?? "none", privacy: .public), controls \(told?.controls?.joined(separator: " ") ?? "none", privacy: .public)")
            if let told {
                let stock = FilmStock.stock(id: told.film)
                film = LockedFilm(stock) { shape = $0 }; filmName = stock.name
            }
            let made = LockedCamera(folder: session.sessionContentURL, film: film, loaded: told?.film, places: told?.places == true, controls: LockedControl.chosen(told?.controls),
                                    onFilm: { filmName = $0.name }) { kept in
                busy -= 1
                if kept { withAnimation { taken += 1 } } else { refused += 1; sentence = "The photograph could not be kept." }
            }
            camera = made
            // Asking also keeps iOS from closing the extension; a locked phone sends the person to the app to answer.
            guard await AVCaptureDevice.requestAccess(for: .video) else {
                Self.log.error("the camera is not allowed")
                sentence = "Open Film-Prograph to allow the camera."; return
            }
            made.start()
        }
    }

    private func take() {
        guard let camera else { Self.log.error("press before the camera was made"); sentence = "Getting ready."; return }
        guard busy < 3 else { Self.log.notice("press left out: three on their way"); return }     // a held button or a fast finger does not pile up shots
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
    let camera: LockedCamera, film: LockedFilm?, shape: CGSize
    final class Picture: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        weak var film: CAMetalLayer?
        var shape = CGSize.zero { didSet { if shape != oldValue { setNeedsLayout() } } }
        /// The film lies exactly over the plain picture, which fits its view the same way.
        override func layoutSubviews() {
            super.layoutSubviews()
            guard let film, shape.width > 0, !bounds.isEmpty else { return }
            let scale = window?.screen.scale ?? traitCollection.displayScale
            CATransaction.begin(); CATransaction.setDisableActions(true)
            film.frame = AVMakeRect(aspectRatio: shape, insideRect: bounds); film.contentsScale = scale
            film.drawableSize = CGSize(width: (film.frame.width * scale).rounded(), height: (film.frame.height * scale).rounded())
            CATransaction.commit()
        }
    }
    func makeUIView(context: Context) -> Picture {
        let view = Picture()
        view.preview.session = camera.session; view.preview.videoGravity = .resizeAspect
        if let film { view.preview.addSublayer(film.layer); view.film = film.layer }
        camera.follow(view.preview)
        return view
    }
    func updateUIView(_ view: Picture, context: Context) { view.shape = shape }
}
