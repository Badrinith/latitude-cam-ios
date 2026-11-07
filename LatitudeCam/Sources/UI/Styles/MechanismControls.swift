import SwiftUI

// Shapes and proportions follow design/controls-10.html ("crank", "lever / strip", "release, loupe", "meter, roll").
// Controls never play haptics: the model's events do, so a refused gesture stays silent unless the model speaks.

/// The film advance: a crank, a throw lever or a pull strip, all winding through `turnCrank`.
struct WindControlView: View {
    let kind: WindControl
    @ObservedObject var model: WaistLevelModel
    let materials: StyleMaterials

    @State private var grab: (start: CGPoint, wasLocked: Bool)?
    @State private var thrown = 0.0   // the lever's or strip's throw, 0…1
    @GestureState private var touching = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var locked: Bool { model.roll.cocked || model.roll.isFinished }

    var body: some View {
        GeometryReader { g in
            Group {
                switch kind {
                case .crank:
                    CrankView(progress: model.crankAngle / WaistLevelModel.crankTurn, name: "WIND", small: false, materials: materials) { d in
                        let before = model.crankAngle
                        model.turnCrank(byDegrees: d)
                        return model.crankAngle != before ? .moved : locked ? .refused : .held
                    }
                case .lever: lever(g.size)
                case .strip: strip(g.size)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .onChange(of: touching) {
            if !touching { DispatchQueue.main.async { finish() } }   // a cancelled throw is an early release
        }
        .onDisappear { finish() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Wind")
        .accessibilityValue(model.roll.isFinished ? "Roll finished" : model.roll.cocked ? "Wound" : "Not wound")
        .accessibilityAction(named: "Wind on") { model.turnCrank(byDegrees: WaistLevelModel.crankTurn) }
    }

    /// `along` is the finger's travel in the throw direction; a full throw is 60% of the control.
    private func throwDrag(length: CGFloat, along: @escaping (CGSize) -> CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touching) { _, s, _ in s = true }
            .onChanged { v in
                if grab?.start != v.startLocation {
                    model.abandonWind()   // a half turn left by a crank style must not shorten this throw
                    grab = (v.startLocation, locked)
                }
                let t = min(max(Double(along(v.translation) / length), 0), 1)
                thrown = grab!.wasLocked ? min(t, 0.05) : t   // a wound lever only gives a little
                let wind = ControlPhysics.leverWind(throwFraction: t, crankAngle: model.crankAngle)
                if wind > 0 { model.turnCrank(byDegrees: wind) }
            }
            .onEnded { _ in finish() }
    }

    private func finish() {
        guard let g = grab else { return }
        grab = nil
        if !(model.roll.cocked && !g.wasLocked) { model.abandonWind() }   // the throw fell short: it doesn't count
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .interpolatingSpring(stiffness: 260, damping: 22)) { thrown = 0 }
    }

    private func lever(_ size: CGSize) -> some View {
        let w = min(size.width * 0.92, size.height * 1.7), h = min(size.height * 0.7, size.width * 0.54)
        return ZStack(alignment: .topLeading) {
            Capsule().fill(Color(hex: 0x0B0B0B))
                .overlay(Capsule().strokeBorder(.black.opacity(0.9), lineWidth: 1.5))
                .shadow(color: .white.opacity(0.2), radius: 0, y: 1)
                .frame(width: w * 0.92, height: h * 0.4)
                .offset(x: w * 0.04, y: h * 0.3)
            Capsule().fill(Chrome.bar)
                .overlay(alignment: .trailing) {
                    Capsule().fill(Color(hex: 0x151515)).frame(width: w * 0.82 * 0.18, height: h * 0.24 * 1.6).offset(x: w * 0.82 * 0.02)
                }
                .shadow(color: .black.opacity(0.55), radius: 3, x: 1, y: 4)
                .frame(width: w * 0.82, height: h * 0.24)
                .rotationEffect(.degrees(-thrown * 58), anchor: UnitPoint(x: 0.06, y: 0.5))
                .offset(x: w * 0.08, y: h * 0.38)
            Circle().fill(Chrome.hub).frame(width: h * 0.16, height: h * 0.16)
                .offset(x: w * 0.05, y: h * 0.42)
            Text("ADVANCE").font(.mono(7, .semibold)).tracking(1.4).foregroundStyle(materials.muted)
                .frame(width: w).offset(y: h - 8)
        }
        .frame(width: w, height: h)
        .contentShape(Rectangle())
        .gesture(throwDrag(length: w * 0.6) { max($0.width, -$0.height) })
    }

    private func strip(_ size: CGSize) -> some View {
        let w = min(size.width * 0.7, size.height * 0.4), h = size.height * 0.92
        let cream = Color(hex: 0xF1E9D8)
        return ZStack(alignment: .top) {
            Canvas { ctx, s in
                ctx.fill(Path(s == .zero ? .zero : CGRect(origin: .zero, size: s)),
                         with: .linearGradient(Gradient(colors: [Color(hex: 0x5A2E0E), Color(hex: 0x8A4A17), Color(hex: 0x5A2E0E)]),
                                               startPoint: .zero, endPoint: CGPoint(x: s.width, y: 0)))
                for y in stride(from: 0, to: s.height, by: 14) {
                    for x in [s.width * 0.06, s.width * 0.8] {
                        ctx.fill(Path(CGRect(x: x, y: y, width: s.width * 0.14, height: 6)), with: .color(cream))
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .frame(width: w * 0.76, height: h * 1.8)
            .offset(y: -h * 0.4 + thrown * h * 1.8 * 0.22)
            Text("WIND").font(.mono(7, .semibold)).tracking(1.4).foregroundStyle(cream).padding(.top, 4)
            RoundedRectangle(cornerRadius: 4).fill(materials.accent)
                .shadow(color: .black.opacity(0.35), radius: 0, y: 3)
                .overlay(Text("PULL").font(.mono(9, .bold)).tracking(1.3).foregroundStyle(.white))
                .frame(width: w * 0.84, height: h * 0.14)
                .offset(y: h * 0.82)
        }
        .frame(width: w, height: h, alignment: .top)
        .background(Color(hex: 0x2A1A0C))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.black.opacity(0.4), lineWidth: 2))
        .contentShape(Rectangle())
        .gesture(throwDrag(length: h * 0.6) { $0.height })
    }
}

/// Two turns in one gesture take the roll out.
struct RewindKnobView: View {
    @ObservedObject var model: WaistLevelModel
    let materials: StyleMaterials

    var body: some View {
        CrankView(progress: model.rewindAngle / WaistLevelModel.rewindTurns, name: "REWIND", small: true, materials: materials,
                  onEnd: { model.endRewind() }) { d in
            model.turnRewind(byDegrees: d)
            return .moved
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rewind")
        .accessibilityAction(named: "Rewind") { model.turnRewind(byDegrees: WaistLevelModel.rewindTurns) }
    }
}

/// Touch-down half-presses; lifting within 10 pt fires, anywhere else cancels.
struct ReleaseView: View {
    @ObservedObject var model: WaistLevelModel
    let capture: () -> Bool
    let label: String?
    let materials: StyleMaterials
    let bar: Bool
    var dot: Color? = nil   // Rollei's red dot on the chrome cap

    @State private var full = false
    @State private var shakes = 0
    @GestureState private var touching = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var ready: Bool { model.roll.cocked && !model.roll.isFinished }

    var body: some View {
        GeometryReader { g in
            let d = bar ? 0 : min(g.size.width, g.size.height) * 0.86
            let face = bar ? CGSize(width: g.size.width * 0.96, height: g.size.height * 0.7) : CGSize(width: d, height: d)
            Group {
                if bar { button(face, travel: face.height / 14) } else { disc(d) }
            }
            .frame(width: face.width, height: face.height)
            .contentShape(bar ? AnyShape(RoundedRectangle(cornerRadius: Self.barRadius(face))) : AnyShape(Circle()))
            .gesture(DragGesture(minimumDistance: 0)
                .updating($touching) { _, s, _ in s = true }
                .onChanged { _ in model.pressDown() }   // the model ignores repeats
                .onEnded { v in
                    guard CGRect(origin: .zero, size: face).insetBy(dx: -10, dy: -10).contains(v.location) else { return model.cancelRelease() }
                    flashFull()
                    model.release(capture: capture)
                })
            .keyframeAnimator(initialValue: 0.0, trigger: reduceMotion ? 0 : shakes) { content, x in content.offset(x: x) } keyframes: { _ in
                KeyframeTrack {
                    LinearKeyframe(-4, duration: 0.056); LinearKeyframe(4, duration: 0.056); LinearKeyframe(-3, duration: 0.056)
                    LinearKeyframe(2, duration: 0.056); LinearKeyframe(0, duration: 0.056)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .animation(.easeOut(duration: 0.09), value: model.halfPressed)
        .animation(.easeOut(duration: 0.09), value: full)
        .animation(.easeInOut(duration: 0.3), value: ready)
        // Deferred so a real lift's onEnded runs first; after it this is a no-op.
        .onChange(of: touching) { if !touching { DispatchQueue.main.async { model.cancelRelease() } } }
        .onReceive(model.events.filter { $0 == .shutterLocked }) { _ in shakes += 1 }
        .onDisappear { if model.halfPressed { model.cancelRelease() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Shutter release")
        .accessibilityValue(model.roll.isFinished ? "Roll finished" : ready ? "Ready" : "Wind on")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Half press") { model.pressDown() }
        .accessibilityAction(named: "Fire") { model.release(capture: capture) }
    }

    /// A bar, not a pill, however tall its cell (the prototype's 11 pt key in a 16 pt tray).
    private static func barRadius(_ s: CGSize) -> CGFloat { min(14, min(s.width, s.height) * 0.3) }

    private func flashFull() {
        full = true
        Task { try? await Task.sleep(for: .milliseconds(140)); full = false }
    }

    private func disc(_ d: CGFloat) -> some View {
        ZStack {
            Circle().fill(materials.plate ?? materials.cap)
                .overlay(Circle().strokeBorder(materials.glow ? AnyShapeStyle(materials.accent.opacity(0.35))
                                               : AnyShapeStyle(LinearGradient(colors: [.white.opacity(0.1), .black.opacity(0.7)],
                                                                              startPoint: .top, endPoint: .bottom)),
                                               lineWidth: materials.glow ? 1 : 2))
                .shadow(color: .black.opacity(0.55), radius: 4.5, x: 1, y: 5)
            Circle().strokeBorder(materials.accent, lineWidth: 1.5).padding(d * 0.04).opacity(ready ? 1 : 0.15)
            button(CGSize(width: d * 0.7, height: d * 0.7), travel: d * 0.07)
        }
    }

    /// The cap over its side: half-press sinks it halfway, the full press bottoms it out.
    private func button(_ s: CGSize, travel: CGFloat) -> some View {
        let shape = bar ? AnyShape(RoundedRectangle(cornerRadius: Self.barRadius(s))) : AnyShape(Circle())
        let sink = full ? 1.0 : model.halfPressed ? 0.5 : 0
        return ZStack {
            shape.fill(materials.releaseSide).offset(y: travel)
                .shadow(color: .black.opacity(0.5), radius: 5 * (1 - sink), y: travel * 1.5 * (1 - sink))
            shape.fill(materials.release)
                .overlay(shape.stroke(.white.opacity(materials.glow ? 0 : 0.3), lineWidth: 1))
                .overlay {
                    if let label { Text(label).font(.mono(bar ? 13 : 12, .bold)).tracking(bar ? 3.9 : 1.4).foregroundStyle(.white.opacity(0.88)) }
                    if let dot { Circle().fill(dot).frame(width: s.width * 0.16, height: s.width * 0.16) }
                }
                .modifier(Lamp(lit: materials.glow, pulsing: materials.glow && ready && !reduceMotion))
                .offset(y: travel * sink)
            if bar { shape.stroke(materials.accent, lineWidth: 1.5).padding(-4).opacity(ready ? 1 : 0.15) }
        }
        .frame(width: s.width, height: s.height)
    }
}

/// Hold to look closer.
struct LoupeButtonView: View {
    @ObservedObject var model: WaistLevelModel
    let materials: StyleMaterials
    @GestureState private var held = false   // resets on cancel, so the loupe never sticks

    var body: some View {
        GeometryReader { g in
            let d = max(44, min(g.size.width, g.size.height) * 0.62)   // a touch target, even in a tight cell
            Circle().fill(materials.plate ?? materials.cap)
                .overlay(Circle().strokeBorder(materials.glow ? materials.accent.opacity(0.35) : .white.opacity(0.08), lineWidth: 1))
                .overlay(Image(systemName: "magnifyingglass").font(.system(size: d * 0.4, weight: .medium))
                    .foregroundStyle(materials.engraving ?? materials.ink))
                .shadow(color: .black.opacity(0.6), radius: 3.5, x: 1, y: 4)
                .frame(width: d, height: d)
                .scaleEffect(held ? 0.96 : 1)
                .offset(y: held ? 2 : 0)
                .contentShape(Circle())
                .gesture(DragGesture(minimumDistance: 0).updating($held) { _, h, _ in h = true })
                .frame(width: g.size.width, height: g.size.height)
        }
        .animation(.easeOut(duration: 0.08), value: held)
        .onChange(of: held) { model.setLoupe(held) }
        .onDisappear { model.setLoupe(false) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loupe")
        .accessibilityValue(model.loupe ? "On" : "Off")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.setLoupe(!model.loupe) }   // VoiceOver can't hold, so a tap toggles
    }
}

/// The match-needle meter or the LED ladder; both hold still while the release is half-pressed.
struct MeterView: View {
    let kind: MeterKind
    @ObservedObject var readout: ExposureReadout
    let frozen: Bool
    let materials: StyleMaterials

    @State private var target = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { g in
            let w = g.size.width * 0.94, h = min(g.size.height * 0.9, g.size.width * 0.52)
            ZStack {
                RoundedRectangle(cornerRadius: 9).fill(materials.meterFace)
                if kind == .needle { needle(w, h) } else { ladder(w, h) }
            }
            .frame(width: w, height: h)
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(materials.meterBezel ?? .white.opacity(0.07),
                                                                    lineWidth: materials.meterBezel == nil ? 1 : 5))
            .frame(width: g.size.width, height: g.size.height)
        }
        .onAppear { target = readout.meterStops }
        .onChange(of: readout.meterStops) { if !frozen { target = readout.meterStops } }
        .onChange(of: frozen) { if !frozen { target = readout.meterStops } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Exposure meter")
        .accessibilityValue(String(format: "%+.1f stops", target))
    }

    private func needle(_ w: CGFloat, _ h: CGFloat) -> some View {
        let pivot = CGPoint(x: w / 2, y: h * 0.94)
        return ZStack {
            ForEach(-6...6, id: \.self) { half in
                let k = Double(half) / 2, major = half % 2 == 0
                VStack(spacing: h * 0.02) {
                    Rectangle().fill(half == 0 ? materials.accent : materials.meterTick)
                        .frame(width: half == 0 ? 2 : 1, height: h * (half == 0 ? 0.16 : major ? 0.12 : 0.06))
                        .opacity(major ? 1 : 0.6)
                    // Only −2 and +2 are printed (zero is the accent tick the needle rests on): seven numbers crowd any meter.
                    if half % 4 == 0 && half != 0 && h >= 34 {
                        Text((k > 0 ? "+" : "−") + "\(Int(abs(k)))").font(.mono(max(7, h * 0.11), .semibold)).fixedSize()
                            .foregroundStyle(materials.meterTick)
                    }
                }
                .frame(width: 30, height: h * 0.78, alignment: .top)
                .rotationEffect(.degrees(k * 15), anchor: .bottom)
                .position(x: pivot.x, y: pivot.y - h * 0.39)
            }
            Capsule().fill(materials.needle)
                .shadow(color: .black.opacity(0.4), radius: 1, x: 1, y: 2)
                .frame(width: 2, height: h * 0.8)
                .modifier(NeedleSwing(stops: target))
                .position(x: pivot.x, y: pivot.y - h * 0.4)
                // Mass 1, stiffness 90, damping 9: the prototype's needle, retargeted without losing its swing.
                .animation(reduceMotion ? .easeOut(duration: 0.15) : .interpolatingSpring(mass: 1, stiffness: 90, damping: 9), value: target)
            Circle().fill(materials.meterBezel ?? Color(hex: 0x222222)).frame(width: h * 0.12, height: h * 0.12).position(pivot)
        }
        .frame(width: w, height: h)
        // Bottom-left, under the scale's arc, so a short meter can't run the title into the ticks.
        .overlay(alignment: .bottomLeading) {
            ViewThatFits(in: .horizontal) {
                Text("EXPOSURE")
                Text("EV")
            }
            .font(.mono(materials.meterBezel == nil ? 7 : 9, .semibold)).tracking(1.4)
            .foregroundStyle(materials.meterTick).opacity(0.7)
            .frame(maxWidth: max(0, w / 2 - h * 0.14 - 10), alignment: .leading)
                .padding(.leading, materials.meterBezel == nil ? 8 : 11).padding(.bottom, materials.meterBezel == nil ? 5 : 8)
        }
    }

    private func ladder(_ w: CGFloat, _ h: CGFloat) -> some View {
        let gap = w * 0.04, unit = (w * 0.88 - 6 * gap) / 6.6, lit = Int(target.rounded())
        return ZStack(alignment: .top) {
            HStack(spacing: gap) {
                ForEach(-3...3, id: \.self) { k in
                    RoundedRectangle(cornerRadius: 2).fill(materials.accent.opacity(k == lit ? 1 : 0.12))
                        .shadow(color: k == lit ? materials.accent : .clear, radius: 5)
                        .frame(width: k == 0 ? unit * 0.6 : unit, height: k == 0 ? min(h * 0.34, 18) : min(h * 0.22, 12))
                }
            }
            .frame(width: w, height: h)
            .animation(.linear(duration: 0.1), value: lit)
            Text("METER").font(.mono(7, .semibold)).tracking(1.4).foregroundStyle(materials.meterTick).opacity(0.7).padding(.top, 6)
        }
    }
}

/// Frames as the counter window shows them: the next frame, and whether to shoot, wind or rewind.
struct FrameCounterView: View {
    let roll: Roll
    let cocked: Bool
    let stamp: Bool
    let materials: StyleMaterials
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { g in
            let number = String(format: "%02d", roll.nextFrame)
            // A long, low band reads side by side, so the number keeps its size.
            let across = g.size.width >= g.size.height * 2
            let small: CGFloat = 9   // shortened rather than shrunk when the cell is tight
            let layout = across ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 2))
            layout {
                Text(number).font(.mono(across ? min(g.size.height * 0.62, g.size.width * 0.18) : max(12, min(g.size.height * 0.46, g.size.height - 30, g.size.width * 0.3)), .semibold))
                    .foregroundStyle(stamp ? materials.accent : materials.ink)
                    .padding(.horizontal, stamp ? 8 : 0).padding(.vertical, stamp ? 2 : 0)
                    .overlay { if stamp { RoundedRectangle(cornerRadius: 6).strokeBorder(materials.accent, lineWidth: 2) } }
                    .keyframeAnimator(initialValue: 1.0, trigger: reduceMotion ? "" : number) { content, p in
                        content.opacity(p)
                            .scaleEffect(stamp ? 1 + 0.6 * (1 - p) : 1)
                            .offset(y: stamp ? 0 : -g.size.height * 0.46 * 0.35 * (1 - p))
                    } keyframes: { _ in
                        KeyframeTrack {
                            MoveKeyframe(0)
                            CubicKeyframe(1, duration: stamp ? 0.35 : 0.38)
                        }
                    }
                    .rotationEffect(.degrees(stamp ? -3 : 0))
                VStack(alignment: across ? .leading : .center, spacing: 2) {
                    ViewThatFits(in: .horizontal) {
                        Text("\(roll.stock.name.uppercased()) \(roll.iso) · \(roll.length)")
                        Text("\(roll.stock.name.uppercased()) \(roll.iso)")
                        Text("ISO \(roll.iso)")
                    }
                    .font(.mono(small, .medium)).tracking(1).foregroundStyle(materials.muted).padding(.top, 1)
                    Text(roll.isFinished ? "REWIND" : cocked ? "READY" : "WIND ON").font(.mono(small, .semibold)).tracking(1.4)
                        .foregroundStyle(materials.accent)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Shared

private struct StylePreviewKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// True inside Settings previews, which must hold still.
    var stylePreview: Bool { get { self[StylePreviewKey.self] } set { self[StylePreviewKey.self] = newValue } }
}

private enum Turn { case moved, held, refused }

/// Safelight's release glows, and breathes over 1.8 s while it's ready.
private struct Lamp: ViewModifier {
    let lit: Bool
    let pulsing: Bool
    @Environment(\.stylePreview) private var preview
    private let red = Color(red: 1, green: 0.16, blue: 0.08)

    func body(content: Content) -> some View {
        if pulsing && !preview {
            content.phaseAnimator([false, true]) { c, up in c.shadow(color: red.opacity(up ? 0.9 : 0.5), radius: up ? 15 : 9) }
                animation: { _ in .easeInOut(duration: 0.9) }
        } else {
            content.shadow(color: lit ? red.opacity(0.5) : .clear, radius: 9)
        }
    }
}

private enum Chrome {
    static let bar = LinearGradient(colors: [Color(hex: 0xE4E7EA), Color(hex: 0x7A7E83)], startPoint: .top, endPoint: .bottom)
    static let arm = LinearGradient(stops: [.init(color: Color(hex: 0x6E7277), location: 0), .init(color: Color(hex: 0xE4E7EA), location: 0.45),
                                            .init(color: Color(hex: 0x8A8E93), location: 1)], startPoint: .leading, endPoint: .trailing)
    static let hub = RadialGradient(colors: [Color(hex: 0xF1F2F3), Color(hex: 0x7B7F84)], center: UnitPoint(x: 0.4, y: 0.35), startRadius: 0, endRadius: 20)
}

/// A crank on a base with its progress ring. The arm follows the finger while the model takes the turn; refused, it gives ±7° and springs back.
private struct CrankView: View {
    let progress: Double
    let name: String
    let small: Bool
    let materials: StyleMaterials
    var onEnd: () -> Void = {}
    let onTurn: (Double) -> Turn

    @State private var grab: (start: CGPoint, angle: Double)?
    @State private var arm = 0.0
    @State private var refused = 0.0
    @GestureState private var touching = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { g in
            let d = max(44, small ? min(g.size.width, g.size.height) * 0.7 : min(g.size.width * 0.88, g.size.height * 0.86))
            face(d)
                .frame(width: d, height: d)
                .contentShape(Circle())
                .gesture(DragGesture(minimumDistance: 0)
                    .updating($touching) { _, s, _ in s = true }
                    .onChanged { v in
                        let a = atan2(v.location.y - d / 2, v.location.x - d / 2) * 180 / .pi
                        if let grab, grab.start == v.startLocation {
                            let delta = KnobMath.angleDelta(from: grab.angle, to: a)
                            switch onTurn(delta) {
                            case .moved: arm += delta
                            case .refused: refused = min(max(refused + delta, -7 / 0.12), 7 / 0.12)   // so turning back gives at once
                            case .held: break
                            }
                        }
                        grab = (v.startLocation, a)
                    }
                    .onEnded { _ in finish() })
                .frame(width: g.size.width, height: g.size.height)
        }
        .onChange(of: touching) { if !touching { DispatchQueue.main.async { finish() } } }
    }

    private func finish() {
        guard grab != nil else { return }
        grab = nil
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .interpolatingSpring(stiffness: 420, damping: 30)) { refused = 0 }
        onEnd()
    }

    private func face(_ d: CGFloat) -> some View {
        let ring = d * 0.88 * 0.5   // the base's radius
        let c = materials.crank, glow = materials.glow
        let armWidth = d * (glow ? 0.03 : 0.13)   // Safelight's arm is a lit line
        return ZStack {
            Circle().fill(materials.plate ?? materials.cap)
                .overlay(Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.1), .black.opacity(0.7)],
                                                              startPoint: .top, endPoint: .bottom), lineWidth: 2).opacity(glow ? 0 : 1))
                .overlay { if glow { Circle().strokeBorder(materials.accent.opacity(0.35), lineWidth: 1) } }
                .shadow(color: .black.opacity(glow ? 0 : 0.55), radius: 4, x: 1, y: 4)
                .padding(d * 0.06)
            Circle().stroke(.white.opacity(0.06), lineWidth: ring * 0.1).frame(width: ring * 1.82, height: ring * 1.82)
            Circle().trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(c?.ring ?? materials.accent, lineWidth: ring * 0.1)
                .rotationEffect(.degrees(-90))
                .frame(width: ring * 1.82, height: ring * 1.82)
            ZStack(alignment: .top) {
                Capsule().fill(c.map { AnyShapeStyle($0.arm) } ?? AnyShapeStyle(Chrome.arm))
                    .frame(width: armWidth, height: d * 0.4)
                    .shadow(color: glow ? materials.accent : .black.opacity(0.55), radius: glow ? 4 : 3, x: glow ? 0 : 1, y: glow ? 0 : 3)
                Circle().fill(c.map { AnyShapeStyle($0.handle) }
                              ?? AnyShapeStyle(AngularGradient(colors: [Color(hex: 0x202020), Color(hex: 0x444444), Color(hex: 0x202020)], center: .center)))
                    .overlay(Circle().strokeBorder(glow ? materials.accent : .white.opacity(0.12), lineWidth: glow ? 1.5 : 2))
                    .shadow(color: .black.opacity(glow ? 0 : 0.6), radius: 2.5, y: 3)
                    .frame(width: d * 0.2, height: d * 0.2)
                    .offset(y: -d * 0.04)
            }
            .offset(y: -(d * 0.2 - d * 0.065))
            .frame(width: d, height: d)
            .rotationEffect(.degrees(arm + refused * 0.12))
            Circle().fill(c.map { AnyShapeStyle($0.hub) } ?? AnyShapeStyle(Chrome.hub)).frame(width: d * 0.18, height: d * 0.18)
                .overlay { if glow { Circle().strokeBorder(materials.accent.opacity(0.35), lineWidth: 1) } }
            Text(name).font(.mono(max(6, d * 0.06), .semibold)).tracking(d * 0.011).foregroundStyle(materials.muted)
                .fixedSize().offset(y: d * 0.53)
        }
    }
}

/// Clamped at ±3.3 stops however far the spring overshoots, as the meter's end pins would.
private struct NeedleSwing: ViewModifier, Animatable {
    var stops: Double
    var animatableData: Double {
        get { stops }
        set { stops = newValue }
    }

    func body(content: Content) -> some View {
        content.rotationEffect(.degrees(min(max(stops, -3.3), 3.3) * 15), anchor: .bottom)
    }
}

#Preview("Mechanism controls") {
    @Previewable @StateObject var model = WaistLevelModel()
    @Previewable @StateObject var readout = ExposureReadout()
    let homes: [(WindControl, MeterKind, CameraStyleID)] = [(.crank, .needle, .rollei), (.lever, .needle, .leverSlide),
                                                            (.strip, .ladder, .safelight), (.crank, .needle, .filmBox)]
    ScrollView {
        LazyVGrid(columns: [GridItem(), GridItem()], spacing: 8) {
            ForEach(homes, id: \.2) { wind, meter, style in
                let s = CameraStyle.named(style.rawValue)
                WindControlView(kind: wind, model: model, materials: s.materials).frame(height: 150).background(s.materials.body)
                ReleaseView(model: model, capture: { true }, label: style == .filmBox ? "PRESS" : nil, materials: s.materials, bar: false)
                    .frame(height: 150).background(s.materials.body)
                MeterView(kind: meter, readout: readout, frozen: model.halfPressed, materials: s.materials).frame(height: 90).background(s.materials.body)
                FrameCounterView(roll: model.roll, cocked: model.roll.cocked, stamp: style == .filmBox, materials: s.materials)
                    .frame(height: 90).background(s.materials.body)
            }
            let signal = CameraStyle.named("signal").materials
            ReleaseView(model: model, capture: { true }, label: "SHOOT", materials: signal, bar: true).frame(height: 70).background(signal.body)
            HStack {
                LoupeButtonView(model: model, materials: signal)
                RewindKnobView(model: model, materials: signal)
            }
            .frame(height: 70).background(signal.body)
        }
        .padding(8)
    }
    .background(.black)
}
