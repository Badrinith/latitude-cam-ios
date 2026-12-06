//
//  WaistLevelScreen.swift
//  LatitudeCam
//
//  Waist Level: the square ground glass and a control panel drawn by the
//  chosen camera style (StylePanel). On an open Duo the panel is past the crease.
//
//  Observation (HANDOVER constraint 1): only CameraPreview observes `frames`
//  and only MeterView and GlassReadout observe `readout`. Controls observe the model.
//

import SwiftUI
import Combine
import OSLog

struct WaistLevelScreen: View {
    @EnvironmentObject var app: AppState
    @State private var model: WaistLevelModel?
    @State private var haptics = MechanismHaptics()

    var body: some View {
        // The insets come from a reader inside the safe area: one that ignores it reports zeros.
        GeometryReader { outer in
          let safe = outer.safeAreaInsets
          GeometryReader { geo in
            if let model {
                let (division, occlusions) = reserved(geo)
                WaistLevelDeck(model: model,
                               layout: WaistLevelLayout.resolve(size: geo.size, safe: safe,
                                                                division: division, occlusions: occlusions),
                               haptics: haptics)
                    .onChange(of: "\(String(describing: division)) \(occlusions) \(safe)", initial: true) { _, r in
                        Logger(subsystem: "com.latitude.cam", category: "hinge").info("division/occlusions/safe: \(r, privacy: .public)")
                        #if DEBUG
                        print("hinge division/occlusions/safe: \(r)")   // devicectl --console captures stdout, not os_log
                        #endif
                    }
            }
          }
          .ignoresSafeArea()
        }
        .background(Ink.base.ignoresSafeArea())
        // The Duo turns this app's window, so the preview turns with it to stay upright.
        .onGeometryChange(for: CGSize.self, of: \.size) { _ in
            app.cameraManager.setInterfaceTurn(Self.turn(for: interfaceOrientation))
        }
        .onAppear {
            model = app.enterWaistLevel()
            app.cameraManager.setInterfaceTurn(Self.turn(for: interfaceOrientation))
        }
        .onDisappear {
            model = nil
            app.leaveWaistLevel()
            app.cameraManager.setInterfaceTurn(0)   // the other decks are drawn for portrait
        }
    }

    private var interfaceOrientation: UIInterfaceOrientation {
        (UIApplication.shared.connectedScenes.first { $0 is UIWindowScene } as? UIWindowScene)?
            .effectiveGeometry.interfaceOrientation ?? .portrait
    }

    /// Degrees the window is turned from portrait, in the back camera's sense.
    static func turn(for o: UIInterfaceOrientation) -> Double {
        switch o {
        case .landscapeLeft: 90
        case .portraitUpsideDown: 180
        case .landscapeRight: 270
        default: 0
        }
    }

    private func reserved(_ geo: GeometryProxy) -> (CGRect?, [CGRect]) {
        if #available(iOS 27.1, *) {
            return (geo.reservedRegions(kind: .division).first?.frame,
                    geo.reservedRegions(kind: .occlusion).map(\.frame))
        }
        return (nil, [])
    }
}

/// The one view that observes the model; the glass and controls below get values.
private struct WaistLevelDeck: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var model: WaistLevelModel
    let layout: ScreenLayout
    let haptics: MechanismHaptics
    @AppStorage(Pref.mirrorGroundGlass) private var mirrored = true
    @AppStorage(Pref.cameraStyle) private var styleID = CameraStyleID.thumbArc.rawValue
    @Environment(\.scenePhase) private var scenePhase
    @State private var note: String?   // the stock just loaded, or why it can't change
    @State private var noteTask: Task<Void, Never>?

    private var simulatedStop: Double? {
        if case .simulated(let stops) = model.wheel { return stops[model.apertureIndex] }
        return nil
    }

    var body: some View {
        let panel = layout.panel
        let style = CameraStyle.named(styleID)
        // The hood's leaves need room around the glass: it gives up a leaf's depth on every side.
        let glass = style.hood ? layout.glass.insetBy(dx: layout.glass.width * 0.07 / 1.14, dy: layout.glass.width * 0.07 / 1.14) : layout.glass
        ZStack(alignment: .topLeading) {
            GroundGlass(frames: app.cameraManager.frames, mirrored: mirrored, loupe: model.loupe, events: model.events,
                        desaturate: style.id == .safelight)
                .overlay(alignment: .bottom) {
                    GlassReadout(readout: app.cameraManager.readout, shutter: model.shutter, wheel: model.wheel,
                                 apertureIndex: model.apertureIndex, focus: model.focus == .auto ? nil : model.focusStop,
                                 roll: layout.caption == nil ? model.roll : nil, color: style.materials.glow ? style.materials.accent : .white.opacity(0.88),
                                 chips: style.color ? style.materials : nil)
                }
                .overlay(alignment: .top) {
                    if let note {
                        Text(note).font(.mono(12, .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(.black.opacity(0.55), in: Capsule())
                            .padding(.top, 12)
                            .transition(.opacity)
                            .allowsHitTesting(false)
                    }
                }
                .overlay(alignment: .topLeading) {
                    Button { app.go(.library) } label: {
                        Image(systemName: "photo.on.rectangle").font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9)).shadow(color: .black, radius: 2)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Gallery")
                }
                .frame(width: glass.width, height: glass.height)
                .contentShape(Rectangle())
                // Across the glass for the next or previous film, while the roll is blank.
                .gesture(DragGesture(minimumDistance: 30).onEnded { d in
                    guard abs(d.translation.width) > 60, abs(d.translation.width) > abs(d.translation.height) * 1.5 else { return }
                    let changed = model.changeStock(by: d.translation.width < 0 ? 1 : -1)
                    show(changed ? "\(model.roll.stock.name.uppercased()) \(model.roll.iso)" : "REWIND TO CHANGE FILM")
                })
                .offset(x: glass.minX, y: glass.minY)

            // Drawn under the panel, so a leaf that would reach into it is hidden by the body.
            if style.hood { HoodLeaves(glass: glass).id(style.id) }

            if let caption = layout.caption {
                BookCaption(roll: model.roll)
                    .frame(width: caption.width, height: caption.height)
                    .offset(x: caption.minX, y: caption.minY)
            }

            StylePanel(style: style, model: model, readout: app.cameraManager.readout, size: panel.size,
                       interactive: true, capture: { app.capture() }, onSettings: { app.go(.settings) })
                .frame(width: panel.width, height: panel.height)
                .offset(x: panel.minX, y: panel.minY)
                .id(style.id)   // a new style starts its controls fresh
        }
        .onReceive(model.events) { haptics.play($0) }
        // Only when what the camera gets changes, not on every crank or loupe tick.
        // The base is fixed: the model's part of the settings is what can change here.
        .onChange(of: model.renderSettings(base: RenderSettings())) { app.syncCamera() }
        // A call, Control Center or the app switcher takes the touch without an end.
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.interruptGestures() }
        }
        .onChange(of: styleID) { model.interruptGestures() }
        // The simulated aperture is the depth-matte blur, which needs matte delivery on.
        .onChange(of: (simulatedStop ?? 16) < 16, initial: true) { _, on in
            app.cameraManager.setPortrait(on) { _ in }
        }
    }
}

private extension WaistLevelDeck {
    func show(_ text: String) {
        noteTask?.cancel()
        withAnimation(.easeOut(duration: 0.15)) { note = text }
        noteTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.4))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) { note = nil }
        }
    }
}

// MARK: - Ground glass

private struct GroundGlass: View {
    let frames: FrameBuffer
    let mirrored: Bool
    let loupe: Bool
    let events: PassthroughSubject<MechanismEvent, Never>
    var desaturate = false   // Safelight
    @State private var fires = 0

    var body: some View {
        GeometryReader { geo in
            ZStack {
                CameraPreview(frames: frames)
                    .scaleEffect(x: mirrored ? -1 : 1)   // the view only; saved photos never pass through it
                    .saturation(desaturate ? 0.2 : 1)
                Path { p in
                    for i in 1...2 {
                        let x = geo.size.width * CGFloat(i) / 3, y = geo.size.height * CGFloat(i) / 3
                        p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: geo.size.height))
                        p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: geo.size.width, y: y))
                    }
                }
                .stroke(Color.white.opacity(0.14), lineWidth: 0.5)
                RadialGradient(colors: [.clear, .black.opacity(0.45)], center: .center,
                               startRadius: geo.size.width * 0.38, endRadius: geo.size.width * 0.72)
                if loupe {
                    CameraPreview(frames: frames)
                        .scaleEffect(x: mirrored ? -1 : 1)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .scaleEffect(2.5)
                        .frame(width: 140, height: 140)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(Tone.primary.opacity(0.6), lineWidth: 1.5))
                        .shadow(color: .black.opacity(0.6), radius: 10)
                        .saturation(desaturate ? 0.2 : 1)
                }
                // The mirror flips up on every fire: black over 0.3 s, held through the middle.
                Color.black.keyframeAnimator(initialValue: 0.0, trigger: fires) { c, v in c.opacity(v) } keyframes: { _ in
                    KeyframeTrack {
                        LinearKeyframe(1, duration: 0.045)
                        LinearKeyframe(1, duration: 0.12)
                        LinearKeyframe(0, duration: 0.135)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .allowsHitTesting(false)
        }
        .onReceive(events.filter { $0 == .shutterFire }) { _ in fires += 1 }
    }
}

/// Under the glass on an open Duo: the stock, whether the next frame is ready, and the count.
struct BookCaption: View {
    let roll: Roll

    var body: some View {
        HStack {
            Text("\(roll.stock.name.uppercased()) \(roll.iso) · \(roll.isFinished ? "REWIND" : roll.cocked ? "READY" : "WIND ON")")
            Spacer(minLength: 8)
            Text("FRAME \(roll.nextFrame) / \(roll.length)")
        }
        .font(.mono(11, .semibold)).foregroundStyle(Tone.secondary)
        .lineLimit(1).minimumScaleFactor(0.7)
        .accessibilityElement(children: .combine)
    }
}

/// The readout strip along the bottom of the glass: what the sensor is actually using.
private struct GlassReadout: View {
    @ObservedObject var readout: ExposureReadout
    let shutter: ShutterStop
    let wheel: ApertureWheel
    let apertureIndex: Int
    let focus: FocusStop?   // nil on AF
    let roll: Roll?   // nil when the book caption already shows the count
    let color: Color
    var chips: StyleMaterials? = nil   // Signal: each value on its encoder's colour

    var body: some View {
        HStack(spacing: 6) {
            chip(speed, chips?.shutterColor?.face)
            Spacer(minLength: 0)
            chip(aperture, chips?.apertureColor?.face)
            Spacer(minLength: 0)
            chip(focus.map { $0 == .infinity ? "∞" : "\($0.label) m" } ?? "AF", chips?.focusColor?.face)
            if let roll {
                Spacer(minLength: 0)
                chip(String(format: "%02d/%02d", roll.nextFrame, roll.length), nil)
            }
        }
        .font(.mono(10.5, .semibold)).foregroundStyle(color)
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .top, endPoint: .bottom))
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func chip(_ text: String, _ fill: Color?) -> some View {
        if let fill {
            Text(text).foregroundStyle(.white)
                .padding(.horizontal, 6).padding(.vertical, 1).background(fill, in: RoundedRectangle(cornerRadius: 4))
        } else {
            Text(text).shadow(color: .black, radius: 1, y: 1)
        }
    }

    /// On A the speed the meter chose; the dial's own speed otherwise.
    private var speed: String {
        guard shutter == .auto else { return shutter.label }
        let s = readout.exposureDuration
        guard s > 0 else { return "A" }
        return "A·" + (s >= 1 ? String(format: "%.0fs", s) : "1/\(Int((1 / s).rounded()))")
    }

    private var aperture: String {
        switch wheel {
        case .real: return String(format: "ƒ%.1f", readout.lensAperture)
        case .simulated(let stops):
            let s = stops[apertureIndex]
            return "ƒ" + String(format: s < 10 ? "%.1f" : "%.0f", s) + " SIM"
        }
    }
}

/// The hood's four leaves, unfolding around the glass the first time they appear in a launch; under Reduce Motion they fade in.
private struct HoodLeaves: View {
    let glass: CGRect
    private static var unfolded = false
    @State private var unfold = !HoodLeaves.unfolded

    var body: some View {
        let s = glass.width, d = (s * 0.07).rounded()
        ZStack(alignment: .topLeading) {
            ForEach(Leaf.Edge.allCases, id: \.self) { edge in
                let r: CGRect = switch edge {
                case .top: CGRect(x: 0, y: -d, width: s, height: d)
                case .bottom: CGRect(x: 0, y: s, width: s, height: d)
                case .leading: CGRect(x: -d, y: 0, width: d, height: s)
                case .trailing: CGRect(x: s, y: 0, width: d, height: s)
                }
                Leaf(edge: edge, open: !unfold).frame(width: r.width, height: r.height).offset(x: glass.minX + r.minX, y: glass.minY + r.minY)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { Self.unfolded = true }
    }
}

private struct Leaf: View {
    enum Edge: Int, CaseIterable { case top, bottom, leading, trailing }
    let edge: Edge
    @State var open: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // The outer edge catches the light; the hinge at the glass is in shade.
        let (outer, hinge, axis): (UnitPoint, UnitPoint, (CGFloat, CGFloat, CGFloat)) = switch edge {
        case .top: (.top, .bottom, (1, 0, 0))
        case .bottom: (.bottom, .top, (-1, 0, 0))
        case .leading: (.leading, .trailing, (0, -1, 0))
        case .trailing: (.trailing, .leading, (0, 1, 0))
        }
        Trapezoid(edge: edge)
            .fill(LinearGradient(colors: [Color(hex: 0x33373D), Color(hex: 0x0F1012)], startPoint: outer, endPoint: hinge))
            .rotation3DEffect(.degrees(open || reduceMotion ? 0 : 95), axis: axis, anchor: hinge, perspective: 0.5)
            .opacity(open || !reduceMotion ? 1 : 0)
            .onAppear {
                let anim: Animation = reduceMotion ? .easeOut(duration: 0.15)
                                                   : .timingCurve(0.2, 0.8, 0.2, 1, duration: 1.1).delay(0.15 + 0.07 * Double(edge.rawValue))
                withAnimation(anim) { open = true }
            }
    }
}

/// A leaf: full width at its outer edge, 4% in at each end where it meets the glass.
private struct Trapezoid: Shape {
    let edge: Leaf.Edge

    func path(in r: CGRect) -> Path {
        let (w, h) = (r.width, r.height)
        let pts: [CGPoint] = switch edge {
        case .top: [.init(x: 0, y: 0), .init(x: w, y: 0), .init(x: w * 0.96, y: h), .init(x: w * 0.04, y: h)]
        case .bottom: [.init(x: w * 0.04, y: 0), .init(x: w * 0.96, y: 0), .init(x: w, y: h), .init(x: 0, y: h)]
        case .leading: [.init(x: 0, y: 0), .init(x: w, y: h * 0.04), .init(x: w, y: h * 0.96), .init(x: 0, y: h)]
        case .trailing: [.init(x: 0, y: h * 0.04), .init(x: w, y: 0), .init(x: w, y: h), .init(x: 0, y: h * 0.96)]
        }
        return Path { $0.addLines(pts); $0.closeSubpath() }
    }
}
