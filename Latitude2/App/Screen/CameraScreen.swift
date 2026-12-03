import LatitudeKit
import os
import SwiftUI

/// Every sentence the screen can show, in one place, so they can be tested.
enum ScreenText {
    static func look(live: Bool) -> String { live ? "NEUTRAL 200 · LIVE" : "NEUTRAL 200" }
    static let openSettings = "Open Settings"
    static let exposure = "0.0"      // exposure is automatic until phase 2B

    /// "nothing lost" below a tenth of a percent (or for a reading that is not a number); otherwise a whole percentage, never "0% lost".
    static func reading(lost: Double) -> String {
        guard lost.isFinite, lost >= 0.001 else { return "nothing lost" }
        return "\(max(1, Int((min(lost, 1) * 100).rounded())))% lost"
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

/// The camera screen: the live picture at the layout's frame, with the meter, the reading, the status, the dial and the keys.
struct CameraScreen: View {
    private let source: FrameSource
    private let renderer: ViewfinderRenderer
    @State private var tap: AmbientTap?             // made once, on first appearance
    @State private var status: FeedStatus
    @State private var ambient: CGImage?
    @State private var pictureIsWide: Bool?          // the shape of the frames arriving; nil until the first one
    @State private var hand = HandPreference.current
    @State private var controls: ControlsModel?      // made once, on first appearance
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    private static let log = Logger(subsystem: "com.latitude.cam.two", category: "screen")

    init(source: FrameSource, renderer: ViewfinderRenderer) {
        self.source = source
        self.renderer = renderer
        _status = State(initialValue: source.status)
    }

    var body: some View {
        // The insets come from a reader inside the safe area: one that ignores it reports zeros.
        GeometryReader { outer in
            let e = outer.safeAreaInsets
            GeometryReader { geo in
                let (fold, cutouts) = reserved(geo)
                let safe = Insets(top: e.top, left: e.leading, bottom: e.bottom, right: e.trailing)
                let layout = CameraLayout.resolve(size: geo.size, safe: safe, fold: fold, cutouts: cutouts, pictureIsWide: pictureIsWide, hand: hand)
                if let tap {
                    screen(layout, geo.size, tap)
                        .animation(reduceMotion ? nil : .smooth, value: layout)
                        #if DEBUG
                        .onChange(of: "size \(geo.size) safe \(safe) fold \(String(describing: fold)) cutouts \(cutouts) picture wide \(String(describing: pictureIsWide))", initial: true) { _, inputs in
                            Self.log.notice("layout inputs: \(inputs, privacy: .public)")
                            print("layout inputs: \(inputs)")   // stdout, for `devicectl ... launch --console`
                        }
                        #endif
                }
            }
            .ignoresSafeArea()
        }
        .background(.black)
        .onAppear {
            guard tap == nil else { return }
            // The renderer was made on the shared GPU, so it exists here; without it the ambient copy still works on the CPU.
            let made = AmbientTap(source, device: (try? GPU.shared())?.device)
            tap = made
            if let camera = source as? CameraControl {
                let model = ControlsModel(camera: camera, feel: ControlHaptics(), reduceMotion: { UIAccessibility.isReduceMotionEnabled })
                #if DEBUG
                Self.demo(model)
                #endif
                controls = model
            }
            if scenePhase == .active { begin(made) }   // the phase may have been seen before the tap existed
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active: if let tap { begin(tap) }
            case .background: tap?.stop()
            default: break
            }
        }
    }

    /// Callbacks first, then start, then read the status, so a status the source reports inside start() is not missed.
    /// The frame callback is set by ViewfinderView when it is made. CameraFeed checks permission again on every start,
    /// so allowing the camera in Settings takes effect when the app comes back.
    private func begin(_ tap: AmbientTap) {
        tap.onStatus = { status = $0 }
        tap.onAmbient = { ambient = $0 }
        tap.onShape = { pictureIsWide = $0 }
        tap.start()
        status = tap.status
    }

    private func screen(_ layout: CameraLayout, _ size: CGSize, _ tap: AmbientTap) -> some View {
        let away = layout.reading.midX > size.width / 2   // the reading sits on the right when the dial is on the left
        return ZStack(alignment: .topLeading) {
            ambientLayer(size)
            ViewfinderView(renderer: renderer, source: tap)
                .overlay { message }
                .clipShape(.rect(cornerRadius: layout.dial == .half ? 8 : 0))
                .place(layout.frame)
                .transaction { $0.animation = nil }   // the picture snaps to its new frame; a 3:4 to 4:3 tween would squash it
            TimelineView(.periodic(from: .now, by: 1.0 / 15)) { _ in
                let live = status == .running
                let reading = live ? renderer.reading : .empty   // never waits: the last finished reading; none without a live picture
                ZStack(alignment: .topLeading) {
                    if layout.meter.height > 0 { MeterView(reading: reading).place(layout.meter) }
                    if live { ReadingBlock(lost: reading.lost, trailing: away).place(layout.reading) }
                }
            }
            statusPill.place(layout.status)
            if let controls {
                DialView(model: controls, layout: layout, screen: size)
                KeysLayer(model: controls, layout: layout)
            }
            LensPlaceholder().place(layout.lens)
            if let swap = layout.swap {
                Button {
                    hand = hand == .right ? .left : .right
                    HandPreference.current = hand
                } label: {
                    Image(systemName: "arrow.left.arrow.right").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44)
                }
                .foregroundStyle(.white)
                .glassEffect(.smoked.interactive(), in: .circle)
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
                    Button { openURL(settings) } label: {
                        Text(ScreenText.openSettings).frame(minHeight: 44)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .tint(.amberDeep)
                }
            }
            .padding(24)
        }
    }

    private var statusPill: some View {
        let live = status == .running
        return HStack(spacing: 6) {
            Circle().fill(Color.amber).frame(width: 7, height: 7)
            Text(ScreenText.look(live: live))
                .font(.caption2.weight(.semibold).monospaced())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)   // the pill is 120 pt wide: larger sizes would clip
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassEffect(.smoked, in: .capsule)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Look")
        .accessibilityValue(live ? "Neutral 200, live" : "Neutral 200")
        .accessibilityShowsLargeContentViewer { Text(ScreenText.look(live: live)) }
    }

    #if DEBUG
    /// LAT2_DEMO_CONTROLS=n (0 shutter … 4 white balance) lights that key and steps its dial three stops off automatic, for screenshots.
    private static func demo(_ model: ControlsModel) {
        guard let n = ProcessInfo.processInfo.environment["LAT2_DEMO_CONTROLS"].flatMap(Int.init), let key = ControlKey(rawValue: n) else { return }
        model.light(key)
        let ladder = model.dial.ladders[key]
        model.step(ladder?.autoIndex == (ladder?.stops.count ?? 0) - 1 ? -3 : 3)   // away from an automatic stop at the end
    }
    #endif

    private func reserved(_ geo: GeometryProxy) -> (CGRect?, [CGRect]) {
        if #available(iOS 27.1, *) {
            return (geo.reservedRegions(kind: .division).first?.frame, geo.reservedRegions(kind: .occlusion).map(\.frame))
        }
        return (nil, [])
    }
}

/// The five keys. Their own view, so only it follows the model's faces, not the whole screen.
private struct KeysLayer: View {
    let model: ControlsModel
    let layout: CameraLayout

    var body: some View {
        let faces = model.keys
        ZStack(alignment: .topLeading) {
            ForEach(ControlKey.allCases, id: \.self) { key in
                KeyView(face: faces[key.rawValue]) { model.light(key) }.place(layout.keys[key.rawValue])
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Where the lens release goes, outlined and dimmed until it is drawn. It takes no touches and is hidden from accessibility.
private struct LensPlaceholder: View {
    var body: some View {
        Circle().strokeBorder(.white.opacity(0.44), lineWidth: 1)
            .glassEffect(.smoked, in: .circle)
            .opacity(0.45)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The exposure figure and what the meter says about lost light, set in one monospaced family.
private struct ReadingBlock: View {
    let lost: Double
    let trailing: Bool

    var body: some View {
        VStack(alignment: trailing ? .trailing : .leading, spacing: 2) {
            Text(ScreenText.exposure)
                .font(.system(size: 42, weight: .semibold, design: .monospaced))
                .tracking(-1.5)
            Text(ScreenText.reading(lost: lost).uppercased())
                .font(.caption2.weight(.semibold).monospaced())
                .tracking(0.5)
        }
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)   // the block is 64 pt tall: larger sizes would clip
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: trailing ? .topTrailing : .topLeading)
        // A soft dark pool keeps the white legible over a bright picture without a hard shadow.
        .background {
            Ellipse()
                .fill(.black.opacity(0.35))
                .padding(-12)
                .blur(radius: 18)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Exposure")
        .accessibilityValue("Exposure \(ScreenText.exposure), \(ScreenText.reading(lost: lost))")
        .accessibilityShowsLargeContentViewer {
            Text("\(ScreenText.exposure) \(ScreenText.reading(lost: lost))")
        }
    }
}
