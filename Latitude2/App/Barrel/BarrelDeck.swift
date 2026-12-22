import LatitudeKit
import SwiftUI

/// A ring joined to the controls model: turned by a finger along it, coasting after a flick, with its A key at the right end.
struct ControlRing: View {
    let model: ControlsModel
    let key: ControlKey
    var isUp = true             // it is the one in the window

    @GestureState private var touching = false
    @State private var lastX: CGFloat?           // where the finger was; nil between turns
    @State private var moved = false             // it has gone far enough to be a turn, not a tap
    @Environment(\.uprightDegrees) private var degrees
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDifferentiateWithoutColor) private var noColour

    private var look: RingLook { RingLook(key) }
    /// Brings every ring's name and A to the same two lines, though the rings themselves taper.
    private var line: CGFloat { 17 - DeckLayout.inset(key) }
    private var ladder: Ladder? { model.dial.ladders[key] }
    private var isFixed: Bool { ladder?.isFixed ?? true }

    var body: some View {
        let automatic = model.isAutomatic(key), position = model.position(key)
        GeometryReader { geo in
            RingFace(position: position, marks: Self.marks(ladder, key), look: look, turned: degrees)
                // Under a finger or coasting it is where the hand left it; let go, it falls into its detent, and the camera's own moves glide.
                .animation(touching || (model.dial.isCoasting && model.dial.lit == key) || reduceMotion ? nil : Motion.settle, value: position)
                .contentShape(.rect)
                .gesture(turn(width: geo.size.width))
                .overlay(alignment: .leading) { RingTitle(look: look).frame(width: 72, alignment: Int(degrees) % 180 == 0 ? .leading : .center).padding(.leading, (Int(degrees) % 180 == 0 ? 14 : 0) + line).offset(y: -geo.size.height * 0.16) }
                .overlay(alignment: .trailing) { end(automatic: automatic).padding(.trailing, line) }
        }
        .onDisappear(perform: letGo)
        .onChange(of: isUp) { _, up in if !up { letGo() } }     // another set, or the photo just taken, took its place
        .onChange(of: touching) { _, down in
            // The system took the touch: no onEnded came. A turn of the run loop later, so a normal end always comes first.
            guard !down else { return }
            Task { @MainActor in letGo() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ControlsModel.name(key))
        .accessibilityValue(spoken)
        .accessibilityHint(isFixed ? "" : "Swipe up or down to turn the ring.")
        .accessibilityAdjustableAction { direction in
            model.light(key)
            let by = look.mirrored ? -1 : 1
            switch direction { case .increment: model.step(by); case .decrement: model.step(-by); @unknown default: break }
        }
        .accessibilityAction(named: homeName(automatic)) { model.toggleAutomatic(key) }
    }

    private func letGo() { if lastX != nil { lastX = nil; if model.dial.lit == key { model.dragCancelled() } } }

    private func homeName(_ automatic: Bool) -> String { key == .exposure ? "Back to zero" : automatic ? "Hold this value" : "Automatic" }

    private var spoken: String {
        let face = model.face(key)
        return [ControlStyle.spoken(face.value, iso: key == .iso), ControlStyle.spoken(face.mark)].compactMap { $0 }.joined(separator: ", ")
    }

    /// The A key, amber while the camera sets the value; on exposure the return to 0. Tint has none: Kelvin's A takes both.
    @ViewBuilder private func end(automatic: Bool) -> some View {
        if key == .exposure {
            Button { model.toggleAutomatic(key) } label: {
                CameraMark(.reset, size: 18).foregroundStyle(Barrel.paper)
                    .frame(width: 27, height: 27).background(Circle().fill(Barrel.ink).stroke(Barrel.quiet, lineWidth: 1.5)).upright()
                    .opacity(model.bias == 0 ? 0.45 : 1)
                    .frame(width: 52).frame(maxHeight: .infinity).contentShape(.rect)
            }
            .buttonStyle(.plain)
        } else if key != .tint, !isFixed {
            Button { model.toggleAutomatic(key) } label: {
                Text("A").font(Barrel.din(16)).foregroundStyle(automatic ? Barrel.amberInk : Barrel.paper)
                    .frame(width: 27, height: 27)
                    .background(Circle().fill(automatic ? Color.amber : Barrel.ink).stroke(automatic ? .black.opacity(0.5) : Barrel.quiet, lineWidth: automatic && !noColour ? 1 : 1.5))
                    .upright()
                    .frame(width: 46).frame(maxHeight: .infinity).contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    private func turn(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touching) { _, down, _ in down = true }
            .onChanged { g in
                guard let ladder else { return }
                guard let last = lastX else {
                    lastX = g.startLocation.x; moved = false
                    model.light(key); model.dragBegan()
                    return
                }
                guard model.dial.lit == key else { return }          // another ring was taken up: this one lets go
                guard moved || abs(g.location.x - last) >= 4 else { return }
                guard moved else { moved = true; lastX = g.location.x; return }     // it turns from here, so it does not jump
                lastX = g.location.x
                model.dragged(byDegrees: look.stops(dx: g.location.x - last, width: width) * ladder.degreesPerStop)
            }
            .onEnded { g in
                guard lastX != nil, let ladder else { return }
                lastX = nil
                guard model.dial.lit == key else { return }
                let speed = !moved ? 0 : look.stops(dx: g.velocity.width, width: width) * ladder.degreesPerStop
                model.dragEnded(velocity: ControlStyle.releaseVelocity(speed, degreesPerStop: ladder.degreesPerStop))
            }
    }

    static func marks(_ ladder: Ladder?, _ key: ControlKey) -> [RingMark] {
        guard let ladder else { return [] }
        return ladder.stops.enumerated().compactMap { i, stop in
            guard let value = stop.value else { return nil }
            return RingMark(at: Double(i), label: RingLook.engraved(stop.label, key), isMajor: stop.isWhole, tint: tint(value, key))
        }
    }

    /// The coloured band under Kelvin (the light's own colour) and Tint.
    private static func tint(_ value: Double, _ key: ControlKey) -> Color? {
        switch key {
        case .whiteBalance:
            let far = min(1, abs(value - 5500) / (value < 5500 ? 3000 : 4500))
            return value < 5500 ? Color(hue: 0.60, saturation: 0.15 + 0.7 * far, brightness: 0.95) : Color(hue: 0.09, saturation: 0.15 + 0.75 * far, brightness: 1)
        case .tint:
            let far = min(1, abs(value) / 60)
            return value < 0 ? Color(hue: 0.33, saturation: 0.1 + 0.75 * far, brightness: 0.8) : Color(hue: 0.86, saturation: 0.1 + 0.7 * far, brightness: 0.95)
        default: return nil
        }
    }
}

/// Where a finger on the shutter is: still resting while within the button grown by 24 pt, slid off beyond that.
enum LensTouch {
    enum Phase { case resting, slidOff }
    static let slack: CGFloat = 24
    static func phase(now: CGPoint, button: CGSize) -> Phase {
        CGRect(origin: .zero, size: button).insetBy(dx: -slack, dy: -slack).contains(now) ? .resting : .slidOff
    }
}

/// The shutter: rest to lock exposure and focus, lift to fire, slide off to let go without a photograph.
struct ShutterKey: View {
    let model: ControlsModel
    @GestureState private var isDown = false
    @State private var resting = false
    @State private var refused = 0
    @State private var showsRefusal = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ShutterDish.ring
                ShutterDish.metal
                    .overlay { if model.measuresWhite { CameraMark(.greyCard, size: 32).foregroundStyle(Barrel.ink).upright() } }
                    .overlay { if let n = model.countdown { Text("\(n)").font(Barrel.din(34)).foregroundStyle(Barrel.ink).upright() } }
                    .padding(6)
                    .scaleEffect(resting && !reduceMotion ? 0.95 : 1)
                    .brightness(resting ? -0.08 : 0)
                if model.isLocked { Circle().strokeBorder(Color.amber, lineWidth: 4) }
                if showsRefusal { Circle().strokeBorder(Barrel.refuse, lineWidth: 4) }
            }
            .animation(Motion.key, value: resting)
            .contentShape(.circle)
            .gesture(DragGesture(minimumDistance: 0)
                .updating($isDown) { _, down, _ in down = true }
                .onChanged { _ in
                    guard !resting else { return }
                    if model.lensIsRefusing != nil { refused += 1 }
                    resting = true
                    model.lensRested()
                }
                .onEnded { g in
                    guard resting else { return }
                    resting = false
                    model.lensLifted(fired: LensTouch.phase(now: g.location, button: geo.size) == .resting)
                })
        }
        .onChange(of: isDown) { _, down in
            // The system took the touch (no onEnded): let go without a photograph, or the camera would stay locked.
            guard !down else { return }
            Task { @MainActor in if resting { resting = false; model.lensLifted(fired: false) } }
        }
        .onDisappear { if resting { resting = false; model.lensLifted(fired: false) } }
        .task(id: refused) {
            guard refused > 0 else { return }
            showsRefusal = true
            try? await Task.sleep(for: .seconds(0.6))
            showsRefusal = false
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.measuresWhite ? "Measure white" : model.countdown != nil ? "Stop the self-timer" : "Take photograph")
        .accessibilityValue(model.lensIsRefusing ?? (model.countdown.map { "\($0) seconds left" } ?? ""))
        .accessibilityHint(model.measuresWhite ? "Reads a grey card held in the centre of the picture." : "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.lensRested(); model.lensLifted(fired: true) }
    }
}

/// The shutter button: a turned steel dish in a dark ring.
struct ShutterDish: View {
    static var ring: some View { Circle().fill(Color(hex: 0x5B5E62)).overlay(Circle().fill(.black).padding(2)) }
    static var metal: some View {
        Circle().fill(AngularGradient(gradient: Barrel.stops([(0xF4F4F3, 0), (0x8D9093, 0.08), (0xE9E9E8, 0.17), (0x74777A, 0.27), (0xF2F2F1, 0.38),
                                                             (0x9A9DA0, 0.48), (0xE6E6E5, 0.58), (0x7C7F82, 0.70), (0xF0F0EF, 0.80), (0x96999C, 0.90), (0xF4F4F3, 1)]), center: .center))
            .overlay(Circle().fill(RadialGradient(colors: [.white.opacity(0.35), .clear], center: .init(x: 0.4, y: 0.3), startRadius: 0, endRadius: 40)))
    }
    var body: some View { ZStack { Self.ring; Self.metal.padding(6) } }
}

/// The deck: lenses, the rings, and the shutter with its keys, drawn upright `layout.width` wide and turned as a whole on the open Duo.
struct BarrelDeck: View {
    let model: ControlsModel
    let layout: DeckLayout
    let lenses: [Lens]
    let lens: Lens?
    let film: FilmStock
    /// The roll key's picture, and the photograph just taken while it is up.
    let lastShot: CGImage?
    let review: CaptureModel.Preview?
    let chooseLens: (Lens) -> Void
    let openRoll: () -> Void, openFilms: () -> Void, openOptions: () -> Void
    let edit: (CaptureModel.Preview) -> Void, see: (CaptureModel.Preview) -> Void

    @Namespace private var space
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            Button { withAnimation(ringSwap) { model.isPro.toggle() } } label: { Text("Pro").font(Barrel.din(19)).upright() }
                .buttonStyle(BarrelKeyStyle(lit: model.isPro, onPress: model.press))
                .accessibilityLabel("Pro controls").accessibilityValue(model.isPro ? "on" : "off")
                .accessibilityHint(model.isPro ? "Turns every ring back to automatic." : "Shows the aperture, shutter and ISO rings.")
                .accessibilityShowsLargeContentViewer { Text("Pro") }
                .place(layout.pro)
            lensStrip.place(layout.lens)
            if layout.hasOptions { OptionsKey(press: model.press, action: openOptions).place(layout.options) }
            rings
            Button(action: openRoll) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9).fill(Color(hex: 0x1D1E20))
                    if let lastShot { Image(decorative: lastShot, scale: 1).resizable().scaledToFill().frame(width: 52, height: 52).upright() }
                    else { CameraMark(.slide).foregroundStyle(Barrel.quiet).upright() }
                }
                .clipShape(.rect(cornerRadius: 9))
                .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.35), lineWidth: 1.5) }
            }
            .buttonStyle(PressStyle(onPress: model.press))
            .accessibilityLabel("Photos")
            .place(layout.roll)
            modeKey(.focus, "Focus") { Text(model.isAutomatic(.focus) ? "AF" : "MF").font(Barrel.din(18)) }.place(layout.focus)
            ShutterKey(model: model).place(layout.shutter)
            modeKey(.white, "White balance") { Text("WB").font(Barrel.din(18)) }.place(layout.white)
            Button(action: openFilms) { FilmCan(stockID: film.id) }
                .buttonStyle(PressStyle(onPress: model.press))
                .accessibilityLabel("Film").accessibilityValue(film.name).accessibilityHint("Chooses the film.")
                .accessibilityShowsLargeContentViewer { Text(film.name) }
                .place(layout.film)
        }
        .frame(width: layout.width, height: BarrelLayout.deckHeight, alignment: .topLeading)
        // The coast after a flick, a step a frame while it lasts.
        .background {
            TimelineView(.animation(paused: !model.dial.isCoasting)) { time in
                Color.clear.onChange(of: time.date) { was, now in model.tick(seconds: min(0.05, now.timeIntervalSince(was))) }
            }
        }
        .onDisappear { if model.dial.isCoasting { model.dragCancelled() } }      // a panel or page took the deck's place
    }

    private var ringSwap: Animation? { Motion.of(Motion.slide, reduceMotion) }

    /// Where each set of rings lives on one board that slides behind the deck's window: Pro in the middle, exposure over it, focus on the
    /// side of its key, white balance on the side of its own, and what to do with the photo just taken under it.
    static func home(_ key: ControlKey) -> SIMD2<Int> {
        switch key { case .exposure: [0, -1]; case .focus: [-1, 0]; case .tint, .whiteBalance: [1, 0]; default: [0, 0] }
    }
    private static let below: SIMD2<Int> = [0, 1]
    private static let keys: [ControlKey] = [.exposure, .aperture, .shutter, .iso, .focus, .tint, .whiteBalance]
    /// The window: between the top row and the shutter.
    private static let window: (y: CGFloat, height: CGFloat) = (50, 135)

    private var view: SIMD2<Int> {
        if review != nil { return Self.below }
        return switch model.rings { case .focus: Self.home(.focus); case .white: Self.home(.tint); case .main: Self.home(model.isPro ? .shutter : .exposure) }
    }

    private var rings: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Self.keys, id: \.self) { key in
                let on = Self.home(key) == view
                ControlRing(model: model, key: key, isUp: on).place(layout.ring(key).offsetBy(dx: 0, dy: -Self.window.y))
                    .modifier(onBoard(Self.home(key), delay: key == .shutter ? 0.025 : key == .iso ? 0.05 : 0))
            }
            HStack(spacing: 12) {
                plate("Edit") { if let review { edit(review) } }
                plate("See roll") { if let review { see(review) } }
            }
            .frame(width: layout.width - 24, height: 56).offset(x: 12, y: 92 - Self.window.y)
            .modifier(onBoard(Self.below))
        }
        .frame(width: layout.width, height: Self.window.height, alignment: .topLeading)
        .clipped()
        .offset(y: Self.window.y)
    }

    private func onBoard(_ home: SIMD2<Int>, delay: Double = 0) -> OnBoard {
        let d = home &- view
        return OnBoard(offset: CGSize(width: CGFloat(d.x) * layout.width, height: CGFloat(d.y) * Self.window.height), isUp: d == .zero, delay: delay)
    }

    private struct OnBoard: ViewModifier {
        let offset: CGSize, isUp: Bool, delay: Double
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        func body(content: Content) -> some View {
            content
                .animation(reduceMotion ? .easeOut(duration: 0.15) : Motion.slide.delay(delay)) { $0.offset(reduceMotion ? .zero : offset).opacity(reduceMotion && !isUp ? 0 : 1) }
                .allowsHitTesting(isUp).accessibilityHidden(!isUp)
        }
    }

    private func plate(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(Barrel.ink).upright()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(LinearGradient(colors: [Color(hex: 0xF4F4F3), Color(hex: 0xC4C6C8)], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 18))
        }
        .buttonStyle(PressStyle(onPress: model.press))
    }

    private func modeKey(_ rings: ControlsModel.Rings, _ name: String, @ViewBuilder label: () -> some View) -> some View {
        let on = model.rings == rings
        return Button { withAnimation(ringSwap) { model.show(rings) } } label: { label().upright() }
            .buttonStyle(BarrelKeyStyle(lit: on, onPress: model.press))
            .accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityHint(on ? "Brings the exposure rings back." : "Shows the \(name.lowercased()) ring.")
            .accessibilityShowsLargeContentViewer { Text(name) }
    }

    /// The back lenses by zoom, then the switch to the front camera and back.
    private var lensStrip: some View {
        HStack(spacing: 0) {
            ForEach(lenses.filter { !$0.front }, id: \.id) { l in
                let on = l.id == lens?.id
                Button { chooseLens(l) } label: {
                    Text((l.zoom < 1 ? String(l.number.dropFirst()) : l.number) + (on ? "×" : "")).font(Barrel.din(on ? 17 : 16))
                        .foregroundStyle(on ? Barrel.amberInk : .white)
                        .upright()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background { if on { Circle().fill(Barrel.face(lit: true)).padding(2).matchedGeometryEffect(id: "lens", in: space) } }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l.spoken).accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityShowsLargeContentViewer { Text(l.spoken) }
            }
            if let front = lenses.first(where: \.front) {
                let on = lens?.front == true
                Button { if let next = on ? Lens.nextBack(after: nil, in: lenses) : front { chooseLens(next) } } label: {
                    CameraMark(.flipCamera, size: CameraMark.cell)
                        .foregroundStyle(on ? Barrel.amberInk : .white)
                        .upright()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background { if on { Circle().fill(Barrel.face(lit: true)).padding(2).matchedGeometryEffect(id: "lens", in: space) } }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Switch camera").accessibilityValue(on ? "front" : "back")
            }
        }
        .animation(Motion.of(Motion.slide, reduceMotion), value: lens?.id)
        .padding(2)
        .background(Capsule().fill(Barrel.scrim))
    }
}

struct OptionsKey: View {
    let press: () -> Void, action: () -> Void
    var body: some View {
        Button(action: action) { CameraMark(.menu).upright() }
            .buttonStyle(BarrelKeyStyle(onPress: press))
            .accessibilityLabel("Shooting menu")
            .accessibilityShowsLargeContentViewer { Label { Text("Menu") } icon: { Mark.menu.image } }
    }
}

/// A key drawn by its own label: it only sinks, with the click on the way down.
struct PressStyle: ButtonStyle {
    var click: ControlFeel?
    var onPress: () -> Void = {}
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.rect)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
            .brightness(configuration.isPressed ? -0.08 : 0)
            .animation(Motion.key, value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, down in if down { if let click { feel(click) }; onPress() } }
    }
}
