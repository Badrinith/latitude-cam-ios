import LatitudeKit
import MetalKit
import SwiftUI

/// Where a finger on the lens is: still resting while within the lens grown by 24 pt, slid off beyond that.
enum LensTouch {
    enum Phase { case resting, slidOff }
    static let slack: CGFloat = 24

    static func phase(start: CGPoint, now: CGPoint, lens: CGRect) -> Phase {
        lens.insetBy(dx: -slack, dy: -slack).contains(now) ? .resting : .slidOff
    }
}

/// The lens release in the dial's hub: a recessed socket holding a live, magnified loupe of the picture's centre, drawn like glass.
/// Rest a finger to lock exposure and focus; lift to fire, and the picture flashes black. A full-screen layer, like the keys, so it
/// can also draw the flash over the picture and the refusal above the dial.
struct LensView: View {
    let model: ControlsModel
    let renderer: ViewfinderRenderer
    let layout: CameraLayout

    @GestureState private var isDown = false
    @State private var resting = false     // a finger is on the lens and has not been lifted or cancelled
    @State private var refusedFlash = 0     // counts refused touches: each shows the red ring for 0.6 s
    @GestureState private var finger: CGPoint?   // where the finger is, in the lens space, for the contact light

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast


    init(model: ControlsModel, renderer: ViewfinderRenderer, layout: CameraLayout) {
        self.model = model
        self.renderer = renderer
        self.layout = layout
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            flash.place(layout.frame)
            if let refusal = model.lensIsRefusing { GeometryReader { refusalLine(refusal, width: $0.size.width) } }
            socket.place(layout.lens.insetBy(dx: -7, dy: -7))
            orb.place(layout.lens)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .coordinateSpace(.named(Self.space))
        .onChange(of: isDown) { _, down in
            // The system took the touch (no onEnded): lift without firing, or the camera would stay locked.
            // A turn later, so a normal lift's onEnded always comes first and this finds nothing to do.
            guard !down else { return }
            Task { @MainActor in if resting { resting = false; model.lensLifted(fired: false) } }
        }
        .onDisappear { if resting { resting = false; model.lensLifted(fired: false) } }
        // 4× on screen: the loupe shows a crop a quarter of its own diameter, measured on the picture.
        .onChange(of: layout, initial: true) { _, layout in
            let side = min(layout.frame.width, layout.frame.height)
            if side > 0 { renderer.loupeShare = layout.lens.width / (4 * side) }
        }
        #if DEBUG
        .task { await demo() }
        #endif
    }

    #if DEBUG
    /// LAT2_DEMO_LENS=rest shows the lens held, for screenshots: pressed at once, locked once the camera first reports.
    private func demo() async {
        guard ProcessInfo.processInfo.environment["LAT2_DEMO_LENS"] == "rest" else { return }
        resting = true
        for _ in 0..<50 where model.lensIsRefusing != nil { try? await Task.sleep(for: .milliseconds(100)) }
        model.lensRested()
    }
    #endif

    private static let space = "lens"

    private var touch: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
            .updating($isDown) { _, down, _ in down = true }
            .updating($finger) { value, finger, _ in finger = value.location }
            .onChanged { _ in
                guard !resting else { return }
                if model.lensIsRefusing != nil { refusedFlash += 1 }   // the model plays the warning haptic
                resting = true
                model.lensRested()
            }
            .onEnded { value in
                guard resting else { return }
                resting = false
                model.lensLifted(fired: LensTouch.phase(start: value.startLocation, now: value.location, lens: layout.lens) == .resting)
            }
    }

    // MARK: - Drawing

    /// The recess the orb sits in: dark at the centre, lifting to grey at the rim, shadowed from above, lit along its bottom edge.
    private var socket: some View {
        GeometryReader { g in
            let r = g.size.width / 2
            Circle().fill(RadialGradient(stops: [.init(color: Color(hex: 0x08080A), location: 0), .init(color: Color(hex: 0x08080A), location: 0.6),
                                                 .init(color: Color(hex: 0x1E2026), location: 1)],
                                         center: .center, startRadius: 0, endRadius: r * 1.414)   // CSS's farthest corner
                .shadow(.inner(color: .black.opacity(strong ? 0 : 0.95), radius: 6, y: 5))
                .shadow(.inner(color: .white.opacity(0.3), radius: 0, y: -1)))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var strong: Bool { contrast == .increased }

    private var orb: some View {
        let d = layout.lens.width
        let rim: Color = .white
        let locked = resting && model.isLocked
        let aspect = layout.frame.height > 0 ? layout.frame.width / layout.frame.height : 3.0 / 4
        return ZStack {
            // The picture's centre, at its own shape, filling the circle.
            LoupeView(renderer: renderer)
                .aspectRatio(aspect, contentMode: .fill)
                .frame(width: d, height: d)
                .background(.black)
                .clipShape(.circle)
            if !reduceTransparency { glare(d) }
            if !strong { innerShadows }
            if locked { horizon(d).transition(.opacity) }
            // Held: the bevel turns inward and a soft light sits under the finger.
            if resting {
                PressedDepth(shape: Circle(), contact: finger.map { CGPoint(x: $0.x - layout.lens.minX, y: $0.y - layout.lens.minY) },
                             strong: strong)
            }
        }
        .background {
            ZStack {
                if !strong {
                    Circle().fill(.black.opacity(0.55)).blur(radius: resting ? 6 : 15).offset(y: resting ? 4 : 14)
                }
                // The shot: an amber ring at the socket's inner edge while it runs.
                ring(.amber, trigger: model.shots, hold: 0.3)
                // Refused: a red ring for 0.6 s, with the warning haptic.
                ring(.red, trigger: refusedFlash, hold: 0.6)
                if strong {
                    Circle().strokeBorder(ControlStyle.text, lineWidth: ControlStyle.contrastEdge).padding(-2)   // Increase Contrast: a 2 pt edge
                } else {
                    Circle().fill(rim.opacity(0.12)).padding(-4)
                    // Lit from above: bright at the top, half as bright at the foot; dimmed while locked so the amber reads.
                    Circle().fill(LinearGradient(colors: [rim.opacity(0.9), rim.opacity(0.45)], startPoint: .top, endPoint: .bottom))
                        .opacity(locked ? 0.6 / 0.9 : 1)
                        .padding(-2.5)
                }
            }
        }
        .scaleEffect(resting ? 0.9 : 1)
        .offset(y: resting ? ControlStyle.pressDepth : 0)
        .animation(reduceMotion ? nil : resting ? ControlStyle.press : .spring(response: 0.22, dampingFraction: 0.8), value: resting)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: locked)
        .contentShape(.circle)
        .gesture(touch)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Release")
        .accessibilityHint(model.isLocked ? "" : "Rest to lock exposure and focus, press to take the picture."
                           + (model.canSetWhiteFromGreyCard ? " Hold on a grey card to set white balance." : ""))
        .accessibilityValue(model.isLocked ? "Exposure and focus locked." : "")
        .accessibilityAction {
            model.lensRested()
            model.lensLifted(fired: true)
        }
        .accessibilityActions {
            if model.canSetWhiteFromGreyCard {
                Button("Set white from grey card") { model.setWhiteFromGreyCard() }
            }
        }
    }

    /// Locked: the app icon's horizon, a thin amber parallel across the lower half of the sphere, with a soft amber glow under it.
    private func horizon(_ d: CGFloat) -> some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [Color.amber.opacity(0.32), .clear], center: UnitPoint(x: 0.5, y: 0.66),
                                         startRadius: 0, endRadius: d * 0.45))
            Path { p in
                // The front of a parallel below the equator, seen a little from above: the lower half of a flat ellipse.
                p.addArc(center: .zero, radius: 1, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
            }
            .applying(CGAffineTransform(scaleX: d * 0.43, y: d * 0.09).concatenating(CGAffineTransform(translationX: d / 2, y: d * 0.62)))
            .stroke(Color.amber, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            .shadow(color: strong ? .clear : Color.amber.opacity(0.8), radius: 3)
        }
        .frame(width: d, height: d)
        .clipShape(.circle)
        .allowsHitTesting(false)
    }

    /// A 2 pt ring at the socket's inner edge, shown for `hold` seconds each time `trigger` changes; with Reduce Motion it appears and goes without fading.
    private func ring(_ colour: Color, trigger: Int, hold: Double) -> some View {
        Circle().strokeBorder(colour, lineWidth: 2).padding(-6)
            .shadow(color: strong ? .clear : colour.opacity(0.4), radius: 6)
            .keyframeAnimator(initialValue: 0.0, trigger: trigger) { view, opacity in view.opacity(opacity) } keyframes: { _ in
                MoveKeyframe(1)
                LinearKeyframe(1, duration: hold)
                LinearKeyframe(0, duration: reduceMotion ? 0.01 : 0.15)
            }
            .allowsHitTesting(false)
    }

    /// The glass: a cool highlight high and a little left (the screen's one light), a warm reflection low on the right that lightens, never stains.
    private func glare(_ d: CGFloat) -> some View {
        ZStack {
            Circle().fill(RadialGradient(stops: [.init(color: .white.opacity(0.75), location: 0), .init(color: .white.opacity(0.08), location: 0.34),
                                                 .init(color: .clear, location: 0.52)],
                                         center: UnitPoint(x: 0.45, y: 0.18), startRadius: 0, endRadius: d * 1.02))   // to the farthest corner
            Circle().fill(RadialGradient(colors: [Color(hex: 0xFFAB4A).opacity(0.3), .clear],
                                         center: UnitPoint(x: 0.6, y: 1.1), startRadius: 0, endRadius: d * 1.253 * 0.55))
                .blendMode(.screen)
        }
        .allowsHitTesting(false)
    }

    /// Dark low inside the rim, a bright line along the top: multiply and screen leave the rest of the picture as it is.
    private var innerShadows: some View {
        ZStack {
            Circle().fill(Color.white.shadow(.inner(color: .black.opacity(0.45), radius: 8, y: -8))).blendMode(.multiply)
            Circle().fill(Color.black.shadow(.inner(color: .white.opacity(0.6), radius: 1.5, y: 2))).blendMode(.screen)
        }
        .allowsHitTesting(false)
    }

    /// Black over the picture as the shutter fires: full between 15% and 55% of 0.3 s; with Reduce Motion a single 0.1 s dim to 40%.
    private var flash: some View {
        Rectangle().fill(.black)
            .keyframeAnimator(initialValue: 0.0, trigger: model.shots) { view, opacity in
                view.opacity(opacity)
            } keyframes: { _ in
                if reduceMotion {
                    MoveKeyframe(0.6)
                    LinearKeyframe(0.6, duration: 0.1)
                    MoveKeyframe(0)
                } else {
                    LinearKeyframe(1, duration: 0.045)
                    LinearKeyframe(1, duration: 0.12)
                    LinearKeyframe(0, duration: 0.135)
                }
            }
            .clipShape(.rect(cornerRadius: layout.dial == .half ? 8 : 0))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Why the lens will not lock, centred above the dial's rim.
    private func refusalLine(_ text: String, width: CGFloat) -> some View {
        Text(text)
            .font(.caption.weight(.semibold).monospaced())
            .foregroundStyle(ControlStyle.text)
            .fixedSize()
            .padding(.leading, 14)
            .padding(.trailing, 10)
            .padding(.vertical, 6)
            .overlay(alignment: .leading) { Capsule().fill(.red).frame(width: 3).padding(.vertical, 5).padding(.leading, 5) }   // the red leading bar
            .instrumentGlass(in: .rect(cornerRadius: 12))
            .upright()
            .position(x: min(max(layout.lens.midX, 150), max(150, width - 150)),   // kept on screen beside a corner dial
                      y: layout.dialCentre.y - layout.dialRadius - 12 - 20)
            .allowsHitTesting(false)
    }
}

/// The loupe: its own small Metal layer, drawn from the renderer's last finished frame at most 15 times a second.
/// A loupe frame is skipped while the main picture is drawing, never waited for.
private struct LoupeView: UIViewRepresentable {
    let renderer: ViewfinderRenderer

    func makeUIView(context: Context) -> LoupeLayerView { LoupeLayerView(renderer: renderer) }
    func updateUIView(_ view: LoupeLayerView, context: Context) {}
}

final class LoupeLayerView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    private let renderer: ViewfinderRenderer
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0

    init(renderer: ViewfinderRenderer) {
        self.renderer = renderer
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = .black
        guard let layer = layer as? CAMetalLayer, let gpu = try? GPU.shared() else { return }
        layer.device = gpu.device
        layer.pixelFormat = .bgra8Unorm
        layer.framebufferOnly = false                 // the render graph writes it from a compute kernel
        layer.colorspace = CGColorSpace(name: CGColorSpace.displayP3)
        layer.isOpaque = true
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !bounds.isEmpty else { return }
        let scale = traitCollection.displayScale
        (layer as? CAMetalLayer)?.drawableSize = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        link?.invalidate()
        link = nil
        guard window != nil else { return }
        setNeedsLayout()   // a new screen can change the scale, not the bounds
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 15, preferred: 15)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard link.timestamp - last >= 1.0 / 15 - 0.002 else { return }   // the frame rate range is a hint; this is the cap
        last = link.timestamp
        guard !bounds.isEmpty, renderer.hasNewCentre, let layer = layer as? CAMetalLayer, layer.device != nil,
              let drawable = layer.nextDrawable() else { return }
        nonisolated(unsafe) let presenting = drawable   // presented once, from the GPU completion handler
        renderer.drawLoupe(into: drawable.texture) { presenting.present() }
    }
}
