import LatitudeKit
import os
import SwiftUI

/// Every sentence the screen can show, in one place, so they can be tested.
enum ScreenText {
    static func look(live: Bool) -> String { live ? "NEUTRAL 200 · LIVE" : "NEUTRAL 200" }
    static let openSettings = "Open Settings"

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
    @State private var tilt = TiltSource()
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
        .onDisappear { tilt.stop() }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                if let tap { begin(tap) }
                tilt.start()
            case .background:
                tap?.stop()
                tilt.stop()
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
        // Nearer layers shift more; none with Reduce Motion. Touchable ones are held to 6 pt so the layout's no-overlap rules still hold.
        func shift(_ depth: Double, touchable: Bool = false) -> CGSize {
            guard !reduceMotion else { return .zero }
            let o = Tilt.offset(roll: tilt.roll, pitch: tilt.pitch, depth: depth)
            return touchable ? CGSize(width: min(max(o.width, -6), 6), height: min(max(o.height, -6), 6)) : o
        }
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
                    if live, let controls { ReadingBlock(model: controls, lost: reading.lost, trailing: away).place(layout.reading) }
                }
                .offset(shift(40))
            }
            statusPill.place(layout.status).offset(shift(70))
            if let controls {
                DialView(model: controls, layout: layout, screen: size).offset(shift(100, touchable: true))
                KeysLayer(model: controls, layout: layout).offset(shift(140, touchable: true))
                CameraControlButton(model: controls, feed: source as? CameraFeed)
                LensView(model: controls, renderer: renderer, layout: layout).offset(shift(190, touchable: true))
            }
            if let swap = layout.swap {
                Button {
                    hand = hand == .right ? .left : .right
                    HandPreference.current = hand
                } label: {
                    Image(systemName: "arrow.left.arrow.right").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44)
                }
                .foregroundStyle(.white)
                .glassEffect(.instrument.interactive(), in: .circle)
                .accessibilityLabel("Move the controls to the other side")
                .place(swap)
                .offset(shift(140, touchable: true))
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
            Circle().fill(.white.opacity(0.85)).frame(width: 7, height: 7)   // amber is kept for the dial; "LIVE" says the state
            Text(controls?.notice ?? ScreenText.look(live: live))
                .font(.caption2.weight(.semibold).monospaced())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)   // the pill is 120 pt wide: larger sizes would clip
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassEffect(.instrument, in: .capsule)
        // Nearer than the meter, so lighter: the same glass as the dial, with its top edge catching the light.
        .overlay {
            Capsule().inset(by: 0.5).stroke(LinearGradient(colors: [.white.opacity(0.4), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.35)),
                                            lineWidth: 1)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Look")
        .accessibilityValue(live ? "Neutral 200, live" : "Neutral 200")
        .accessibilityShowsLargeContentViewer { Text(ScreenText.look(live: live)) }
    }

    #if DEBUG
    /// LAT2_DEMO_CONTROLS=n (0 shutter … 4 white balance) lights that key and steps its dial three stops off automatic (LAT2_DEMO_STEPS
    /// stops, if set), for screenshots.
    private static func demo(_ model: ControlsModel) {
        let env = ProcessInfo.processInfo.environment
        guard let n = env["LAT2_DEMO_CONTROLS"].flatMap(Int.init), let key = ControlKey(rawValue: n) else { return }
        model.light(key)
        let ladder = model.dial.ladders[key], steps = env["LAT2_DEMO_STEPS"].flatMap(Int.init) ?? 3
        model.step(ladder?.autoIndex == (ladder?.stops.count ?? 0) - 1 ? -steps : steps)   // away from an automatic stop at the end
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
                let rect = layout.keys[key.rawValue]
                KeyView(face: faces[key.rawValue], scale: max(1, rect.height / 44)) { model.light(key) }.place(rect)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// The exposure figure, what it means, and what the meter says about lost light, set in one monospaced family.
private struct ReadingBlock: View {
    let model: ControlsModel
    let lost: Double
    let trailing: Bool

    var body: some View {
        VStack(alignment: trailing ? .trailing : .leading, spacing: 2) {
            Text(model.exposureFigure)
                .font(.system(size: 42, weight: .semibold, design: .monospaced))
                .tracking(-1.5)
            // The label lines stay quieter than the figure and the dial's value.
            Group {
                Text(model.exposureWords.uppercased())
                Text(ScreenText.reading(lost: lost).uppercased())
            }
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .tracking(0.6)
            .foregroundStyle(.white.opacity(0.7))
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
        .accessibilityValue("Exposure \(model.exposureFigure) \(model.exposureWords), \(ScreenText.reading(lost: lost))")
        .accessibilityShowsLargeContentViewer {
            Text("\(model.exposureFigure) \(ScreenText.reading(lost: lost))")
        }
    }
}
