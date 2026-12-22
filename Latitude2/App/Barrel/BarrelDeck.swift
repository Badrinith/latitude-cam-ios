import LatitudeKit
import SwiftUI

/// A ring joined to the controls model: turned by a finger along it, coasting after a flick, with its A key at the right end.
struct ControlRing: View {
    let model: ControlsModel
    let key: ControlKey

    @GestureState private var touching = false
    @State private var lastX: CGFloat?           // where the finger was; nil between turns
    @State private var moved = false             // it has gone far enough to be a turn, not a tap
    @Environment(\.uprightDegrees) private var degrees
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var look: RingLook { RingLook(key) }
    private var ladder: Ladder? { model.dial.ladders[key] }
    private var isBanded: Bool { key == .whiteBalance || key == .tint }
    private var isFixed: Bool { ladder?.isFixed ?? true }

    var body: some View {
        let automatic = model.isAutomatic(key), position = model.position(key)
        GeometryReader { geo in
            RingFace(position: position, marks: Self.marks(ladder, key), look: look, turned: degrees)
                // Under a finger or coasting it is where the hand left it; let go, it falls into its detent, and the camera's own moves glide.
                .animation(touching || (model.isCoasting && model.lit == key) || reduceMotion ? nil : Motion.settle, value: position)
                .contentShape(.rect)
                .gesture(turn(width: geo.size.width))
                .overlay(alignment: .leading) { RingTitle(look: look).frame(width: 72, alignment: Int(degrees) % 180 == 0 ? .leading : .center).padding(.leading, Int(degrees) % 180 == 0 ? 16 : 0).offset(y: RingFace.lift(geo.size.height, banded: isBanded)) }
                .overlay(alignment: .trailing) { end(automatic: automatic).padding(.trailing, 10) }
        }
        .onDisappear(perform: letGo)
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
        .accessibilityActions {
            if key == .tint { Button("Measure a grey card") { model.asksWhite = true } } else { Button(homeName(automatic)) { model.toggleAutomatic(key) } }
        }
    }

    private func letGo() { if lastX != nil { lastX = nil; if model.dial.lit == key { model.dragCancelled() } } }

    private func homeName(_ automatic: Bool) -> String { key == .exposure ? "Back to zero" : automatic ? "Hold this value" : "Automatic" }

    private var spoken: String {
        let face = model.face(key)
        return [ControlStyle.spoken(face.value, iso: key == .iso), ControlStyle.spoken(face.mark)].compactMap { $0 }.joined(separator: ", ")
    }

    /// The A key, amber while the camera sets the value; on exposure the return to 0. Kelvin's A takes Tint too, whose own end asks for a grey card.
    @ViewBuilder private func end(automatic: Bool) -> some View {
        if key == .exposure {
            RingEnd(action: { model.toggleAutomatic(key) }) { CameraMark(.reset, size: 16) }.opacity(model.bias == 0 ? 0.45 : 1)
        } else if key == .tint {
            if model.greyCardSample != nil {
                RingEnd(lit: model.asksWhite, banded: true, action: { model.press(); model.asksWhite.toggle() }) { CameraMark(.greyCard, size: 18) }
            }
        } else if !isFixed {
            RingEnd(lit: automatic, banded: isBanded, action: { model.toggleAutomatic(key) }) { Text("A").font(Barrel.din(15)) }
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
                if model.isLocked { Circle().strokeBorder(Color.amber, lineWidth: 3) }
                if showsRefusal { Circle().strokeBorder(Barrel.refuse, lineWidth: 3) }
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

/// The shutter button: a pale dish in a dark ring.
struct ShutterDish: View {
    static var ring: some View { Circle().strokeBorder(Color(hex: 0x5B5E62), lineWidth: 2) }
    static var metal: some View { Circle().fill(LinearGradient(colors: [Color(hex: 0xF6F6F4), Color(hex: 0xC9CBCD)], startPoint: .top, endPoint: .bottom)) }
    var body: some View { ZStack { Self.ring; Self.metal.padding(6) } }
}

/// The deck: the lenses, one ring, and the button with the photos and the film. In Pro a row of values stands over the ring, and the one
/// tapped brings its own.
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

    @State private var side = Edge.trailing         // where the next ring comes in: the side its value lies on
    @Namespace private var space
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            Button { bring(from: model.isPro ? .leading : .trailing) { model.isPro.toggle() } } label: {
                Text("Pro").font(Barrel.din(16)).fixedSize().foregroundStyle(model.isPro ? Color.amber : .white).upright().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(PressStyle(onPress: model.press))
            .accessibilityLabel("Pro controls").accessibilityValue(model.isPro ? "on" : "off")
            .accessibilityHint(model.isPro ? "Turns everything back to automatic." : "Shows aperture, shutter, ISO, focus and white balance.")
            .accessibilityShowsLargeContentViewer { Text("Pro") }
            .place(layout.pro)
            lensStrip.place(layout.lens)
            Button(action: openOptions) { CameraMark(.menu).foregroundStyle(.white).upright().frame(maxWidth: .infinity, maxHeight: .infinity) }
                .buttonStyle(PressStyle(onPress: model.press))
                .accessibilityLabel("Shooting menu")
                .accessibilityShowsLargeContentViewer { Label { Text("Menu") } icon: { Mark.menu.image } }
                .place(layout.options)
            if model.isPro, review == nil { ValueRow(model: model) { key in bring(key) }.place(layout.values).transition(.opacity) }
            rings
            Button(action: openRoll) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9).fill(Barrel.key)
                    if let lastShot { Image(decorative: lastShot, scale: 1).resizable().scaledToFill().frame(width: 44, height: 44).upright() }
                    else { CameraMark(.photo, size: CameraMark.cell).foregroundStyle(ControlStyle.muted).upright() }
                }
                .clipShape(.rect(cornerRadius: 9))
            }
            .buttonStyle(PressStyle(onPress: model.press))
            .accessibilityLabel("Photos")
            .place(layout.roll)
            ShutterKey(model: model).place(layout.shutter)
            Button(action: openFilms) { FilmCan(stockID: film.id).padding(.horizontal, 7).padding(.vertical, 2) }
                .buttonStyle(PressStyle(onPress: model.press))
                .accessibilityLabel("Film").accessibilityValue(film.name).accessibilityHint("Chooses the film.")
                .accessibilityShowsLargeContentViewer { Text(film.name) }
                .place(layout.film)
        }
        .frame(width: layout.width, height: DeckLayout.height(layout.width), alignment: .topLeading)
        .background { Coast(model: model) }
        .onDisappear { if model.isCoasting { model.dragCancelled() } }      // a panel or page took the deck's place
    }

    static let values: [ControlKey] = [.aperture, .shutter, .iso, .focus, .whiteBalance]

    /// The next ring from the side its value lies on in the row.
    private func bring(_ key: ControlKey) {
        guard key != model.lit else { return }
        let at = { (k: ControlKey) in Self.values.firstIndex(of: k == .tint ? .whiteBalance : k) ?? 0 }
        bring(from: at(key) < at(model.lit) ? .leading : .trailing) { model.show(key) }
    }
    private func bring(from edge: Edge, _ change: @escaping @MainActor () -> Void) {
        side = edge
        // The side is set a moment before, or the ring leaving would still go by the last one's.
        Task { withAnimation(Motion.of(Motion.slide, reduceMotion)) { change() } }
    }

    /// The ring in the window: exposure's, the value chosen in Pro, or white balance's two.
    private var up: [ControlKey] { !model.isPro ? [.exposure] : model.rings == .white ? [.whiteBalance, .tint] : [model.lit] }

    private var rings: some View {
        let up = up, window = layout.window
        return ZStack(alignment: .topLeading) {
            if let review {
                HStack(spacing: 12) {
                    CapsuleKey(title: "Edit", fill: true) { edit(review) }
                    CapsuleKey(title: "See roll", fill: true) { see(review) }
                }
                .padding(.horizontal, 16).frame(width: window.width, height: window.height).transition(.opacity)
            } else {
                ZStack(alignment: .topLeading) {
                    ForEach(up, id: \.self) { key in ControlRing(model: model, key: key).place(layout.ring(key).offsetBy(dx: 0, dy: -window.minY)) }
                }
                .frame(width: window.width, height: window.height, alignment: .topLeading)
                .id(up[0])
                .transition(reduceMotion ? .opacity : .rail(from: side))
            }
        }
        .frame(width: window.width, height: window.height, alignment: .topLeading)
        .clipped()
        .offset(y: window.minY)
    }

    /// The back lenses by zoom, then the switch to the front camera and back.
    private var lensStrip: some View {
        HStack(spacing: 0) {
            ForEach(lenses.filter { !$0.front }, id: \.id) { l in
                let on = l.id == lens?.id
                Button { chooseLens(l) } label: {
                    lensFace(on) { Text((l.zoom < 1 ? String(l.number.dropFirst()) : l.number) + (on ? "×" : "")).font(Barrel.din(15)).fixedSize() }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l.spoken).accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityShowsLargeContentViewer { Text(l.spoken) }
            }
            if let front = lenses.first(where: \.front) {
                let on = lens?.front == true
                Button { if let next = on ? Lens.nextBack(after: nil, in: lenses) : front { chooseLens(next) } } label: {
                    lensFace(on) { CameraMark(.flipCamera, size: CameraMark.cell) }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Switch camera").accessibilityValue(on ? "front" : "back")
            }
        }
        .animation(Motion.of(Motion.slide, reduceMotion), value: lens?.id)
    }

    private func lensFace(_ on: Bool, @ViewBuilder _ label: () -> some View) -> some View {
        label().foregroundStyle(on ? Color.amber : .white).upright()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { if on { Circle().fill(Barrel.key).padding(4).matchedGeometryEffect(id: "lens", in: space) } }
            .contentShape(.rect)
    }
}

/// The coast after a flick, a step a frame while it lasts.
private struct Coast: View {
    let model: ControlsModel
    var body: some View {
        TimelineView(.animation(paused: !model.isCoasting)) { time in
            Color.clear.onChange(of: time.date) { was, now in model.tick(seconds: min(0.05, now.timeIntervalSince(was))) }
        }
    }
}

/// Pro's five values in one plain row: grey while the camera chooses, white once set by hand, amber for the one the ring turns.
/// On its own, so a turn or the camera's reports draw only it and the ring.
struct ValueRow: View {
    let model: ControlsModel
    let pick: (ControlKey) -> Void
    @Environment(\.uprightDegrees) private var degrees

    var body: some View {
        HStack(spacing: 0) {
            ForEach(BarrelDeck.values, id: \.self) { key in
                let on = model.lit == key || key == .whiteBalance && model.lit == .tint, face = model.face(key), automatic = model.isAutomatic(key)
                Button { pick(key) } label: {
                    Text(Self.text(key, face.value, automatic: automatic)).font(Barrel.din(16)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                        .foregroundStyle(on ? Color.amber : automatic || model.dial.ladders[key]?.isFixed != false ? ControlStyle.muted : .white)
                        .frame(width: Int(degrees) % 180 == 0 ? nil : 42).upright()
                        .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(.rect)
                }
                .buttonStyle(PressStyle(onPress: model.press))
                .accessibilityLabel(ControlsModel.name(key))
                .accessibilityValue([ControlStyle.spoken(face.value, iso: key == .iso), ControlStyle.spoken(face.mark)].compactMap { $0 }.joined(separator: ", "))
                .accessibilityHint("Brings its ring up.")
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityShowsLargeContentViewer { Text(ControlsModel.name(key)) }
            }
        }
    }

    static func text(_ key: ControlKey, _ value: String, automatic: Bool) -> String {
        switch key {
        case .iso: "ISO \(value)"
        case .focus: automatic ? "AF" : "MF"
        case .whiteBalance: automatic ? "AWB" : value
        default: value
        }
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
