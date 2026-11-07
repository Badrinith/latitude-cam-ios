//
//  WaistLevelScreen.swift
//  LatitudeCam
//
//  Waist Level on an open Duo: the square ground glass on the left, every
//  control in one panel past the crease. Depth comes from SwiftUI gradients,
//  bevels and shadows only; phase 4 replaces this with Metal relief.
//
//  Observation (HANDOVER constraint 1): only CameraPreview observes `frames`
//  and only MeterWindow observes `readout`. Controls observe the model.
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
                    }
            }
          }
          .ignoresSafeArea()
        }
        .background(Ink.base.ignoresSafeArea())
        .onAppear {
            let m = WaistLevelModel(readout: app.cameraManager.readout)
            app.waistLevel = m
            model = m
            app.syncCamera()
        }
        .onDisappear {
            app.waistLevel = nil
            model = nil
            app.cameraManager.setPortrait(app.portrait) { _ in }
            app.syncCamera()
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
    @Environment(\.scenePhase) private var scenePhase

    private var simulatedStop: Double? {
        if case .simulated(let stops) = model.wheel { return stops[model.apertureIndex] }
        return nil
    }

    var body: some View {
        let panel = layout.panel
        ZStack(alignment: .topLeading) {
            GroundGlass(frames: app.cameraManager.frames, mirrored: mirrored, loupe: model.loupe, events: model.events)
                .frame(width: layout.glass.width, height: layout.glass.height)
                .offset(x: layout.glass.minX, y: layout.glass.minY)

            ControlPanel(model: model, readout: app.cameraManager.readout,
                         size: panel.size,
                         capture: { app.capture() },
                         onSettings: { app.go(.settings) })
                .frame(width: panel.width, height: panel.height)
                .offset(x: panel.minX, y: panel.minY)
        }
        .onReceive(model.events) { haptics.play($0) }
        // Only when what the camera gets changes, not on every crank or loupe tick.
        // The base is fixed: the model's part of the settings is what can change here.
        .onChange(of: model.renderSettings(base: RenderSettings())) { app.syncCamera() }
        // A call, Control Center or the app switcher takes the touch without an end.
        .onChange(of: scenePhase) { _, phase in
            guard phase != .active else { return }
            model.cancelRelease()
            model.setLoupe(false)
            model.endRewind()
        }
        // The simulated aperture is the depth-matte blur, which needs matte delivery on.
        .onChange(of: (simulatedStop ?? 16) < 16, initial: true) { _, on in
            app.cameraManager.setPortrait(on) { _ in }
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

// MARK: - Panel

private struct ControlPanel: View {
    @ObservedObject var model: WaistLevelModel
    let readout: ExposureReadout
    let size: CGSize
    let capture: () -> Bool
    let onSettings: () -> Void

    var body: some View {
        // One unit scales every control to the panel; 280×640 is the design size.
        let u = max(0.6, min(size.width / 280, size.height / 640))
        let focusAngle: Double = {
            switch model.focus {
            case .auto: return WaistLevelModel.focusTravel / 2 + WaistLevelModel.afDetentDegrees
            case .manual(let v): return v * WaistLevelModel.focusTravel - WaistLevelModel.focusTravel / 2
            }
        }()

        VStack(spacing: 14 * u) {
            MeterWindow(readout: readout, roll: model.roll, shutter: model.shutter, wheel: model.wheel,
                        apertureIndex: model.apertureIndex)

            HStack(spacing: 22 * u) {
                ThumbWheel(title: "SHUTTER", index: model.shutterIndex,
                           label: model.shutter.label, red: model.shutter == .auto, u: u) {
                    model.turnShutter(by: $0)
                }
                ThumbWheel(title: "APERTURE", index: model.apertureIndex,
                           label: apertureLabel, red: false, u: u) {
                    model.turnAperture(by: $0)
                }
            }

            HStack(spacing: 18 * u) {
                RotaryKnob(title: "FOCUS", angle: focusAngle, diameter: 92 * u, knurl: 48,
                           engraving: [("∞", -150, true), ("AF", -170, true), ("NEAR", 150, false)]) {
                    model.turnFocus(byDegrees: $0)
                }
                RotaryKnob(title: "WIND", angle: model.crankAngle, diameter: 92 * u, knurl: 24,
                           engraving: [], crank: true) {
                    model.turnCrank(byDegrees: $0)
                }
            }

            HStack(alignment: .center, spacing: 18 * u) {
                HoldButton(title: "LOUPE", diameter: 52 * u) { model.setLoupe($0) }
                ReleaseButton(diameter: 104 * u, pressed: model.halfPressed,
                              onDown: { model.pressDown() },
                              onUp: { inside in
                                  if inside { model.release(capture: capture) } else { model.cancelRelease() }
                              },
                              onCancel: { model.cancelRelease() })
                Color.clear.frame(width: 52 * u, height: 1)   // keeps the release centred
            }

            HStack {
                Button(action: onSettings) {
                    Image(systemName: "gearshape").font(.system(size: 15 * u)).foregroundStyle(Tone.tertiary)
                }
                .accessibilityLabel("Settings")
                Spacer()
                RotaryKnob(title: "REWIND", angle: model.rewindAngle, diameter: 46 * u, knurl: 16,
                           engraving: [], onEnd: { model.endRewind() }) {
                    model.turnRewind(byDegrees: $0)
                }
                Spacer()
                Color.clear.frame(width: 15 * u, height: 1)
            }
        }
        .padding(.horizontal, 14 * u)
        .padding(.vertical, 10 * u)
        .frame(width: size.width, height: size.height)
        .background(Ink.raised)   // the deck: black leatherette, flat for now
    }

    private var apertureLabel: String {
        switch model.wheel {
        case .real(let stops): return String(format: "%.1f", stops[model.apertureIndex])
        case .simulated(let stops):
            let s = stops[model.apertureIndex]
            return s < 10 ? String(format: "%.1f", s) : String(format: "%.0f", s)
        }
    }
}

// MARK: - Meter window

private struct MeterWindow: View {
    @ObservedObject var readout: ExposureReadout
    let roll: Roll
    let shutter: ShutterStop
    let wheel: ApertureWheel
    let apertureIndex: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(roll.stock.name.uppercased()) \(roll.iso) · \(String(format: "%02d/%02d", roll.nextFrame, roll.length))")
                .font(.mono(11, .semibold)).foregroundStyle(Tone.primary)
            HStack(spacing: 10) {
                Text(speed).font(.mono(15, .medium)).foregroundStyle(Tone.primary)
                aperture
                Spacer(minLength: 0)
            }
            needle.frame(height: 18)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.black))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Tone.hairline, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    /// What the sensor is actually using; the wheel's own label until the first report.
    private var speed: String {
        let s = readout.exposureDuration
        guard s > 0 else { return shutter.label }
        return s >= 1 ? String(format: "%.0fs", s) : "1/\(Int((1 / s).rounded()))"
    }

    @ViewBuilder private var aperture: some View {
        switch wheel {
        case .real:
            Text(String(format: "ƒ%.1f", readout.lensAperture)).font(.mono(15)).foregroundStyle(Tone.primary)
        case .simulated(let stops):
            HStack(spacing: 2) {
                hollowF
                Text(stops[apertureIndex] < 10 ? String(format: "%.1f", stops[apertureIndex])
                                               : String(format: "%.0f", stops[apertureIndex]))
                    .font(.mono(15)).foregroundStyle(Tone.primary)
                Text("SIM").font(.mono(9, .bold)).foregroundStyle(Tone.secondary).padding(.leading, 3)
            }
        }
    }

    /// An outlined ƒ: the glyph drawn in four offsets, then knocked out in black.
    private var hollowF: some View {
        let f = Text("ƒ").font(.mono(15))
        return ZStack {
            ForEach(0..<4) { i in
                f.foregroundStyle(Tone.primary)
                    .offset(x: [0.8, -0.8, 0, 0][i], y: [0, 0, 0.8, -0.8][i])
            }
            f.foregroundStyle(Color.black)
        }
    }

    private var needle: some View {
        GeometryReader { g in
            let w = g.size.width
            let x = w / 2 + CGFloat(readout.meterStops / MatchMeter.limit) * (w / 2 - 4)
            ZStack(alignment: .topLeading) {
                ForEach(-3...3, id: \.self) { stop in
                    Rectangle().fill(stop == 0 ? Accent.amber : Tone.tertiary)
                        .frame(width: 1, height: stop == 0 ? 10 : 6)
                        .offset(x: w / 2 + CGFloat(stop) / 3 * (w / 2 - 4), y: 0)
                }
                Rectangle().fill(Tone.primary).frame(width: 2, height: 16).offset(x: x - 1, y: 2)
            }
        }
    }
}

// MARK: - Machined parts

/// Satin metal: gradient body, inner bevel, knurling as lines, drop shadow.
private struct MetalDisc: View {
    let knurl: Int
    var turn: Double = 0   // turns the knurling only; the light stays put

    var body: some View {
        Circle()
            .fill(LinearGradient(colors: [Color(white: 0.62), Color(white: 0.28), Color(white: 0.14)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(Canvas { ctx, size in
                let r = min(size.width, size.height) / 2
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                for i in 0..<knurl {
                    let a = Double(i) / Double(knurl) * 2 * .pi
                    var p = Path()
                    p.move(to: CGPoint(x: c.x + cos(a) * (r - 1), y: c.y + sin(a) * (r - 1)))
                    p.addLine(to: CGPoint(x: c.x + cos(a) * (r * 0.84), y: c.y + sin(a) * (r * 0.84)))
                    ctx.stroke(p, with: .color(.black.opacity(0.45)), lineWidth: 1)
                }
            }.rotationEffect(.degrees(turn)))
            .overlay(Circle().inset(by: 1).strokeBorder(
                LinearGradient(colors: [.white.opacity(0.55), .black.opacity(0.7)],
                               startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5))
            .overlay(Circle().inset(by: 0).stroke(Color.black.opacity(0.8), lineWidth: 1))
            .shadow(color: .black.opacity(0.7), radius: 6, x: 0, y: 4)
    }
}

/// A knob turned by dragging around its centre. Its angle comes from the
/// value; the gesture only reports degrees turned (clockwise positive).
private struct RotaryKnob: View {
    let title: String
    let angle: Double
    let diameter: CGFloat
    let knurl: Int
    /// (text, angle on the face, red?)
    let engraving: [(String, Double, Bool)]
    var crank = false
    var onEnd: () -> Void = {}
    let onTurn: (Double) -> Void
    /// Keyed by the touch's start, so a gesture the system cancelled (no onEnded)
    /// never hands its last angle to the next one.
    @State private var last: (start: CGPoint, angle: Double)?

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                MetalDisc(knurl: knurl, turn: angle)
                ZStack {
                ForEach(engraving.indices, id: \.self) { i in
                    let (text, a, red) = engraving[i]
                    Text(text).font(.mono(diameter * 0.1, .bold))
                        .foregroundStyle(red ? Color.red : Color.white)
                        .offset(y: -diameter * 0.3)
                        .rotationEffect(.degrees(a))
                }
                if crank {
                    Circle().fill(LinearGradient(colors: [Color(white: 0.7), Color(white: 0.25)],
                                                 startPoint: .top, endPoint: .bottom))
                        .frame(width: diameter * 0.2)
                        .shadow(color: .black.opacity(0.6), radius: 2, y: 2)
                        .offset(y: -diameter * 0.3)
                }
                }
                .rotationEffect(.degrees(angle))
            }
            .frame(width: diameter, height: diameter)   // unrotated, so the drag reads true angles
            .overlay(alignment: .top) {   // fixed index, amber
                Rectangle().fill(Accent.amber).frame(width: 2, height: diameter * 0.1).offset(y: -diameter * 0.06)
            }
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in
                    let a = atan2(g.location.y - diameter / 2, g.location.x - diameter / 2) * 180 / .pi
                    if let last, last.start == g.startLocation {
                        onTurn(KnobMath.angleDelta(from: last.angle, to: a))
                    } else if last != nil {
                        onEnd()   // the previous gesture was cancelled
                    }
                    last = (g.startLocation, a)
                }
                .onEnded { _ in last = nil; onEnd() })
            .accessibilityLabel(title)

            Text(title).font(.mono(9, .semibold)).foregroundStyle(Tone.secondary)
        }
    }
}

/// A vertical thumbwheel: one detent per 18 pt of drag, up is +1.
private struct ThumbWheel: View {
    let title: String
    let index: Int
    let label: String
    let red: Bool
    let u: CGFloat
    let onStep: (Int) -> Void
    @State private var carried: CGFloat = 0
    @State private var lastY: (start: CGPoint, y: CGFloat)?   // keyed like RotaryKnob.last

    private static let stepPoints: CGFloat = 18

    var body: some View {
        let height = 120 * u, width = 46 * u, pitch = 8 * u
        VStack(spacing: 4) {
            ZStack {
                RoundedRectangle(cornerRadius: 8 * u)
                    .fill(LinearGradient(colors: [Color(white: 0.12), Color(white: 0.55), Color(white: 0.12)],
                                         startPoint: .top, endPoint: .bottom))
                // Knurl lines, offset by the value so the wheel visibly turns with it.
                Canvas { ctx, size in
                    let shift = CGFloat(index).truncatingRemainder(dividingBy: 2) * pitch / 2
                    var y = shift
                    while y < size.height {
                        var p = Path()
                        p.move(to: CGPoint(x: 3, y: y)); p.addLine(to: CGPoint(x: size.width - 3, y: y))
                        ctx.stroke(p, with: .color(.black.opacity(0.4)), lineWidth: 1)
                        y += pitch
                    }
                }
                Text(label)
                    .font(.mono(13 * u, .bold))
                    .foregroundStyle(red ? Color.red : Color.white)
                    .padding(.horizontal, 3)
                    .background(Color.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 3))
                Rectangle().fill(Accent.amber).frame(width: 3, height: 14 * u)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(width: width, height: height)
            .overlay(RoundedRectangle(cornerRadius: 8 * u).strokeBorder(Color.black.opacity(0.8), lineWidth: 1))
            .shadow(color: .black.opacity(0.7), radius: 6, y: 4)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in
                    if let lastY, lastY.start == g.startLocation { carried += lastY.y - g.location.y }
                    else { carried = 0 }
                    lastY = (g.startLocation, g.location.y)
                    while abs(carried) >= Self.stepPoints {
                        let step = carried > 0 ? 1 : -1
                        onStep(step)
                        carried -= CGFloat(step) * Self.stepPoints
                    }
                }
                .onEnded { _ in lastY = nil; carried = 0 })
            .accessibilityLabel("\(title) \(label)")

            Text(title).font(.mono(9, .semibold)).foregroundStyle(Tone.secondary)
        }
    }
}

/// Touch-down is the half-press; lifting inside fires, lifting outside cancels.
private struct ReleaseButton: View {
    let diameter: CGFloat
    let pressed: Bool
    let onDown: () -> Void
    let onUp: (Bool) -> Void
    let onCancel: () -> Void
    @GestureState private var touching = false   // resets on cancel, where onEnded never comes

    var body: some View {
        ZStack {
            MetalDisc(knurl: 0)
            Circle().inset(by: diameter * 0.16)
                .fill(LinearGradient(colors: [Color(white: 0.2), Color(white: 0.05)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(Circle().inset(by: diameter * 0.16).stroke(Color.white.opacity(0.25), lineWidth: 1))
                .scaleEffect(pressed ? 0.94 : 1)
        }
        .frame(width: diameter, height: diameter)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0)
            .updating($touching) { _, t, _ in t = true }
            .onChanged { _ in if !pressed { onDown() } }
            .onEnded { g in
                let dx = g.location.x - diameter / 2, dy = g.location.y - diameter / 2
                onUp(dx * dx + dy * dy <= diameter * diameter / 4)
            })
        // After a normal lift onEnded has already cleared the half-press, so this is a no-op.
        .onChange(of: touching) { _, t in if !t { onCancel() } }
        .accessibilityLabel("Shutter release")
        .accessibilityAddTraits(.isButton)
    }
}

/// Pressed while held.
private struct HoldButton: View {
    let title: String
    let diameter: CGFloat
    let onHold: (Bool) -> Void
    @GestureState private var held = false   // resets on cancel, so the loupe never sticks

    var body: some View {
        VStack(spacing: 4) {
            MetalDisc(knurl: 20)
                .frame(width: diameter, height: diameter)
                .scaleEffect(held ? 0.94 : 1)
                .contentShape(Circle())
                .gesture(DragGesture(minimumDistance: 0).updating($held) { _, h, _ in h = true })
                .onChange(of: held) { _, h in onHold(h) }
                .accessibilityLabel(title)
            Text(title).font(.mono(9, .semibold)).foregroundStyle(Tone.secondary)
        }
    }
}
