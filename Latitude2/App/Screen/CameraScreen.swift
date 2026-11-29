import CoreImage
import LatitudeKit
import Synchronization
import SwiftUI

/// Every sentence the screen can show, in one place, so they can be tested.
enum ScreenText {
    static let look = "NEUTRAL 200 · LIVE"
    static let openSettings = "Open Settings"

    /// "nothing lost" below a tenth of a percent; otherwise a whole percentage, never "0% lost".
    static func reading(lost: Double) -> String {
        lost < 0.001 ? "nothing lost" : "\(max(1, Int((lost * 100).rounded())))% lost"
    }

    static func status(_ s: FeedStatus) -> String? {
        switch s {
        case .running: nil
        case .starting: "Starting the camera"
        case .refused: "Latitude can't use the camera. Allow it in Settings."
        case .noCamera: "This device has no camera Latitude can use."
        case .paused(let reason): reason
        case .failed(let message): message
        }
    }
}

/// The hand that holds the phone, remembered between launches.
enum HandPreference {
    private static let key = "latitude2.hand"
    static var current: Hand {
        get { UserDefaults.standard.string(forKey: key).flatMap(Hand.init(rawValue:)) ?? .right }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }
}

/// The camera screen: the live picture at the layout's frame, with the meter, the reading, the status and the places of the controls.
struct CameraScreen: View {
    private let renderer: ViewfinderRenderer
    @State private var tap: AmbientTap
    @State private var status: FeedStatus
    @State private var ambient: CGImage?
    @State private var hand = HandPreference.current
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL

    init(source: FrameSource, renderer: ViewfinderRenderer) {
        self.renderer = renderer
        _tap = State(initialValue: AmbientTap(source))
        _status = State(initialValue: source.status)
    }

    var body: some View {
        // The insets come from a reader inside the safe area: one that ignores it reports zeros.
        GeometryReader { outer in
            let e = outer.safeAreaInsets
            GeometryReader { geo in
                let (fold, cutouts) = reserved(geo)
                let layout = CameraLayout.resolve(size: geo.size, safe: Insets(top: e.top, left: e.leading, bottom: e.bottom, right: e.trailing),
                                                  fold: fold, cutouts: cutouts, hand: hand)
                screen(layout, geo.size)
                    .animation(reduceMotion ? nil : .smooth, value: layout)
            }
            .ignoresSafeArea()
        }
        .background(.black)
        .onGeometryChange(for: CGSize.self, of: \.size) { _ in turn() }
        .onAppear {
            tap.onStatus = { status = $0 }
            tap.onAmbient = { ambient = $0 }
            turn()
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active: tap.start()          // CameraFeed checks permission again, so allowing it in Settings takes effect here
            case .background: tap.stop()
            default: break
            }
        }
    }

    private func screen(_ layout: CameraLayout, _ size: CGSize) -> some View {
        let away = layout.reading.midX > size.width / 2   // the reading sits on the right when the dial is on the left
        return ZStack(alignment: .topLeading) {
            ambientLayer(size)
            ViewfinderView(renderer: renderer, source: tap)
                .overlay { message }
                .clipShape(.rect(cornerRadius: layout.dial == .half ? 8 : 0))
                .place(layout.frame)
            TimelineView(.periodic(from: .now, by: 1.0 / 15)) { _ in
                let reading = renderer.reading     // never waits: the last finished reading
                ZStack(alignment: .topLeading) {
                    MeterView(reading: reading).place(layout.meter)
                    readingBlock(reading, trailing: away).place(layout.reading)
                }
            }
            statusPill.place(layout.status)
            ControlPlaceholders(layout: layout, screen: size)
            if let swap = layout.swap {
                Button {
                    hand = hand == .right ? .left : .right
                    HandPreference.current = hand
                } label: {
                    Image(systemName: "arrow.left.arrow.right").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44)
                }
                .foregroundStyle(.white)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("Move the controls to the other side")
                .place(swap)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    /// A dimmed, heavily blurred copy of the picture behind everything, refreshed twice a second.
    @ViewBuilder private func ambientLayer(_ size: CGSize) -> some View {
        if let ambient {
            Image(decorative: ambient, scale: 1)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .blur(radius: 26)
                .saturation(1.2)
                .colorMultiply(Color(white: 0.45))
                .scaleEffect(1.25)
                .clipped()
                .accessibilityHidden(true)
        }
    }

    /// What the camera is doing, in the frame's centre, while it is not running.
    @ViewBuilder private var message: some View {
        if let text = ScreenText.status(status) {
            VStack(spacing: 16) {
                Text(text)
                    .font(.callout.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)
                if status == .refused, let settings = URL(string: UIApplication.openSettingsURLString) {
                    Button(ScreenText.openSettings) { openURL(settings) }
                        .buttonStyle(.glassProminent)
                        .tint(.amberDeep)
                        .frame(minHeight: 44)
                }
            }
            .padding(24)
        }
    }

    private func readingBlock(_ reading: MeterReading, trailing: Bool) -> some View {
        VStack(alignment: trailing ? .trailing : .leading, spacing: 2) {
            Text("0.0")      // exposure is automatic until phase 2B
                .font(.system(size: 44, weight: .semibold).monospacedDigit())
                .tracking(-1)
            Text(ScreenText.reading(lost: reading.lost).uppercased())
                .font(.caption2.weight(.semibold).monospaced())
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.9), radius: 3)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)   // the block is 64 pt tall: larger sizes would clip
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: trailing ? .topTrailing : .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Exposure")
        .accessibilityValue("On the meter, \(ScreenText.reading(lost: reading.lost))")
    }

    private var statusPill: some View {
        HStack(spacing: 6) {
            Circle().fill(Color.amber).frame(width: 7, height: 7)
            Text(ScreenText.look)
                .font(.caption2.weight(.semibold).monospaced())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)   // the pill is 120 pt wide: larger sizes would clip
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassEffect(.regular, in: .capsule)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Look")
        .accessibilityValue("Neutral 200, live")
    }

    private func reserved(_ geo: GeometryProxy) -> (CGRect?, [CGRect]) {
        if #available(iOS 27.1, *) {
            return (geo.reservedRegions(kind: .division).first?.frame, geo.reservedRegions(kind: .occlusion).map(\.frame))
        }
        return (nil, [])
    }

    /// Tells the source how far the window is turned from portrait, so its frames come upright and the right shape.
    private func turn() {
        let scene = UIApplication.shared.connectedScenes.first { $0 is UIWindowScene } as? UIWindowScene
        let degrees: Double = switch scene?.effectiveGeometry.interfaceOrientation ?? .portrait {
        case .landscapeLeft: 90
        case .portraitUpsideDown: 180
        case .landscapeRight: 270
        default: 0
        }
        tap.setInterfaceRotation(degreesFromPortrait: degrees)
    }
}

/// Passes a source through unchanged, keeping a small copy of one frame every half second for the ambient layer.
@MainActor final class AmbientTap: FrameSource {
    private let inner: FrameSource
    private let sampler = Sampler()
    var onAmbient: (@MainActor (CGImage) -> Void)? {
        didSet { sampler.deliver.withLock { $0 = onAmbient } }
    }

    init(_ inner: FrameSource) { self.inner = inner }

    var status: FeedStatus { inner.status }
    var onStatus: (@MainActor (FeedStatus) -> Void)? {
        get { inner.onStatus }
        set { inner.onStatus = newValue }
    }
    var onFrame: (@Sendable (CameraFrame) -> Void)? {
        get { inner.onFrame }
        set {
            guard let draw = newValue else { inner.onFrame = nil; return }
            let sampler = sampler
            inner.onFrame = { frame in
                draw(frame)
                sampler.offer(frame)
            }
        }
    }
    func start() { inner.start() }
    func stop() { inner.stop() }
    func setInterfaceRotation(degreesFromPortrait: Double) { inner.setInterfaceRotation(degreesFromPortrait: degreesFromPortrait) }
}

/// Shrinks a frame to 64 pixels wide off the camera's queue, at most twice a second.
private final class Sampler: Sendable {
    let deliver = Mutex<(@MainActor (CGImage) -> Void)?>(nil)
    private let last = Mutex(Date.distantPast)
    private let queue = DispatchQueue(label: "Latitude2.ambient", qos: .utility)
    private let context = CIContext()

    func offer(_ frame: CameraFrame) {
        let due = last.withLock { last in
            guard Date().timeIntervalSince(last) >= 0.5 else { return false }
            last = Date()
            return true
        }
        guard due else { return }
        queue.async { [self] in
            // shortcut: the frame's own colour space is ignored; the copy is blurred and dimmed past telling. Upgrade if it is ever shown sharp.
            let image = CIImage(cvPixelBuffer: frame.buffer)
            let small = image.transformed(by: CGAffineTransform(scaleX: 64 / image.extent.width, y: 64 / image.extent.width))
            guard let picture = context.createCGImage(small, from: small.extent) else { return }
            Task { @MainActor [self] in deliver.withLock { $0 }?(picture) }
        }
    }
}
