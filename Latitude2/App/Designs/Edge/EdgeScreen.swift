import LatitudeKit
import SwiftUI

/// Edge & Island, "hands on the Camera Control, eyes on the island": the picture fills the screen, the Camera Control offers the set
/// (Task 2), and the answer shows at the top, in a black island drawn round the Dynamic Island's cutout. The island's shoulders read
/// the film and the frames; any change of setting opens it to the value, large, for 1.5 s. A needle on the right edge is the meter.
/// On the island: a tap opens it (and in Pro steps to the next setting), a drag across sets it, a pull down opens the menu.
struct EdgeScreen: View {
    let deck: CameraDeck
    @State private var keyed: Keyed = .bias
    @State private var open = false
    @State private var menu = false
    @State private var closing: Task<Void, Never>?
    @GestureState private var drag = Drag()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What the island sets: exposure compensation, or (in Pro) a key.
    enum Keyed: Hashable { case bias, key(ControlKey) }
    struct Drag { var across: Bool?; var moved = 0 }

    var body: some View {
        let l = EdgeLayout.resolve(size: deck.size, safe: deck.safe, hand: deck.hand, open: open)
        let c = deck.controls
        let shape = open ? l.reading : l.filmShoulder.union(l.framesShoulder)
        ZStack(alignment: .topLeading) {
            // A tap on the picture closes the menu and still focuses.
            deck.picture
                .frame(width: l.picture.width, height: l.picture.height)
                .simultaneousGesture(TapGesture().onEnded { closeMenu() })
            SheetSlip(controls: c, ink: EdgeInk.accent, ground: .black)
                .place(CGRect(x: EdgeLayout.margin, y: shape.maxY + 10, width: deck.size.width - 2 * EdgeLayout.margin, height: 64))
            EdgeNeedle(controls: c).place(l.needle)
            lensKey.place(l.lens)
            EdgeShutter(controls: c)
                .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in closeMenu() })   // a press closes the menu too
                .place(l.shutter)
            EdgeIsland(controls: c, film: deck.liveFilm, frames: frames, keyed: keyed, open: open,
                       cutout: l.island.width,
                       step: step, tap: tapped, openMenu: openMenu)
                .clipShape(.rect(cornerRadius: open ? 46 : l.island.height / 2))
                .contentShape(.rect(cornerRadius: open ? 46 : l.island.height / 2))
                .onTapGesture(perform: tapped)
                .gesture(dragging)
                .place(shape)
            if menu {
                menuView.place(l.menu).transition(reduceMotion ? .opacity : .scale(scale: 0.9, anchor: .top).combined(with: .opacity))
            }
        }
        .foregroundStyle(.white)
        .frame(width: deck.size.width, height: deck.size.height, alignment: .topLeading)
        .onChange(of: c.bias) { show(.bias) }
        .onChange(of: c.dial) { was, now in   // a key set here or on the Camera Control
            guard c.isPro, was.lit != now.lit || was.index[now.lit] != now.index[now.lit] else { return }
            show(.key(now.lit))
        }
        .onChange(of: c.isPro) { _, pro in keyed = Self.keyed(keyed, pro: pro) }
        .onChange(of: drag.across == true) { _, dragging in if !dragging, open { closeLater() } }   // 1.5 s after the drag ends
        .onDisappear { closing?.cancel() }
        .statusBarHidden()   // the island's shoulders sit where the clock and signal would be
    }

    // MARK: - What the island sets

    /// The next setting a tap on the open island turns to: in auto only exposure compensation; in Pro EV, shutter, ISO, focus, WB, round.
    static func next(_ k: Keyed, pro: Bool) -> Keyed {
        guard pro else { return .bias }
        let order: [Keyed] = [.bias, .key(.shutter), .key(.iso), .key(.focus), .key(.whiteBalance)]
        return order[((order.firstIndex(of: k) ?? order.count - 1) + 1) % order.count]
    }

    /// Pro going off leaves no key behind: the island falls back to exposure compensation.
    static func keyed(_ k: Keyed, pro: Bool) -> Keyed { pro ? k : .bias }

    /// What the needle reads, in stops (up is over), and its label. While exposure is automatic (auto, or Pro with shutter and ISO
    /// both on auto) the camera's meter offset settles near 0 whatever the bias, so the needle shows the bias. Once shutter or ISO is
    /// set, the meter offset says how far over or under the set exposure is.
    static func needle(pro: Bool, exposureAuto: Bool, bias: Double, meter: Double?, ev: String) -> (stops: Double, label: String) {
        if !pro || exposureAuto { return (bias, ControlsModel.biasNumber(Int((bias * 3).rounded()))) }
        return (meter ?? 0, ev.replacingOccurrences(of: "EV ", with: ""))
    }

    /// A pull down the island that opens the menu: more than 50 pt, more down than sideways.
    static func pullsMenu(_ t: CGSize) -> Bool { t.height > 50 && abs(t.width) < t.height }

    /// A drag across the island sets one stop (a third, for exposure compensation) every 20 pt; right is more.
    static func stops(across width: CGFloat) -> Int { Int(width / 20) }

    /// The stops to set now, for a drag `width` across (in a space that does not move with the island) of which `moved` are set.
    static func steps(across width: CGFloat, moved: Int) -> (step: Int, moved: Int) {
        let now = stops(across: width)
        return (now - moved, now)
    }

    private func step(_ by: Int) {
        let c = deck.controls
        switch keyed {
        case .bias: c.nudgeBias(by)
        case .key(let k): if c.dial.lit != k { c.light(k) }; c.step(by)
        }
    }

    private var dragging: some Gesture {
        // Global: the island grows and moves under the finger as it opens, and a local translation would jump with it.
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($drag) { g, d, _ in
                if d.across == nil { d.across = abs(g.translation.width) > abs(g.translation.height) }
                guard d.across == true else { return }
                let (by, moved) = Self.steps(across: g.translation.width, moved: d.moved)
                if by != 0 { step(by); d.moved = moved }
            }
            .onEnded { g in if Self.pullsMenu(g.translation) { openMenu() } }
    }

    /// Closed, a tap opens the island on what it sets; open in Pro, it turns to the next setting.
    private func tapped() {
        let c = deck.controls
        if menu { return closeMenu() }
        c.press()
        let k = open ? Self.next(keyed, pro: c.isPro) : keyed
        if case .key(let key) = k, c.dial.lit != key { c.light(key) }
        show(k)
    }

    /// Opens the island on `k` and closes it 1.5 s after the last change: one delayed task, replaced on each change. Held open
    /// while a drag across it is under way.
    private func show(_ k: Keyed) {
        keyed = Self.keyed(k, pro: deck.controls.isPro)
        guard !menu else { return }
        setOpen(true)
        closing?.cancel()
        if drag.across != true { closeLater() }
    }

    private func closeLater() {
        closing?.cancel()
        closing = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            setOpen(false)
        }
    }

    private func setOpen(_ now: Bool) {
        guard open != now else { return }
        withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.82)) { open = now }
    }

    private func openMenu() {
        closing?.cancel()
        deck.controls.press()
        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.85)) { open = false; menu = true }
    }

    private func closeMenu() {
        guard menu else { return }
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.2)) { menu = false }
    }

    /// The frames shoulder: how many are left on a roll with a length, else the next frame.
    private var frames: (number: String, word: String)? {
        guard let cap = deck.capture else { return nil }
        if let length = cap.roll?.length { return ("\(max(length - cap.frame, 0))", "left") }
        return (cap.roll?.frameLabel(cap.frame + 1) ?? String(format: "%02d", cap.frame + 1), "next")
    }

    // MARK: - The menu and the lens

    /// Pulled down from the island: the roll (the film sheet), the gallery, settings and Pro. Any tap outside closes it.
    private var menuView: some View {
        let pro = deck.controls.isPro
        return VStack(spacing: 0) {
            row("Roll", symbol: "film", action: deck.openFilmSheet)
            row("Gallery", symbol: "photo.on.rectangle", action: deck.openGallery)
            row("Settings", symbol: "gearshape.fill", action: deck.openSettings)
            row(pro ? "Pro on" : "Pro off", symbol: pro ? "slider.horizontal.3" : "a.circle", tint: pro ? EdgeInk.accent : .white) { deck.setPro(!pro) }
                .accessibilityLabel("Pro controls")
                .accessibilityValue(pro ? "on" : "off, automatic")
        }
        .padding(8)
        .background(.black, in: .rect(cornerRadius: 26))
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, closeMenu)
    }

    private func row(_ title: String, symbol: String, tint: Color = .white, action: @escaping () -> Void) -> some View {
        Button { closeMenu(); action() } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol).frame(width: 22)
                Text(title).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
            }
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 44, maxHeight: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(EdgePress { deck.controls.press() })
        .accessibilityLabel(title)
    }

    /// The lens in use; a tap turns to the next, round every lens and the front camera.
    private var lensKey: some View {
        Button { closeMenu(); deck.stepLens(1) } label: {
            Group {
                if deck.lens?.front == true { Image(systemName: "arrow.triangle.2.circlepath.camera").font(.system(size: 16, weight: .semibold)) }
                else { Text(deck.lens?.label ?? "1×").font(.system(size: 14, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6) }
            }
            .dynamicTypeSize(...DynamicTypeSize.large)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.black.opacity(0.55), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(EdgePress { deck.controls.press() })
        .accessibilityLabel("Lens")
        .accessibilityValue(deck.lens?.spoken ?? "")
        .accessibilityHint("Turns to the next lens. Swipe up or down for every lens, the front camera too.")
        .accessibilityAdjustableAction { direction in
            switch direction { case .increment: deck.stepLens(1); case .decrement: deck.stepLens(-1); @unknown default: break }
        }
        .accessibilityShowsLargeContentViewer { Text(deck.lens?.spoken ?? "Lens") }
    }
}

/// Edge & Island's colours: true black and white, with one green.
enum EdgeInk {
    static let accent = Color(hex: 0x6DFFB0)
}

private struct EdgePress: ButtonStyle {
    var onPress: () -> Void = {}
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .onChange(of: configuration.isPressed) { _, now in if now { onPress() } }
    }
}

/// The island: true black round the cutout. Closed, its shoulders read the film and the frames; open, the value of what it sets,
/// large, over a row of every setting. Its own view: the values it reads change with every exposure reading.
private struct EdgeIsland: View {
    let controls: ControlsModel
    let film: FilmStock
    let frames: (number: String, word: String)?
    let keyed: EdgeScreen.Keyed
    let open: Bool
    let cutout: CGFloat
    let step: (Int) -> Void
    let tap: () -> Void
    let openMenu: () -> Void

    var body: some View {
        let c = controls, now = reading(keyed)
        let spoken = now.spoken + ". " + film.name + (frames.map { ", \($0.number) \($0.word)" } ?? "")
        let hint = c.isPro ? "Swipe up or down to set it. Double-tap for the next setting." : "Swipe up or down to set exposure compensation."
        let large = now.title + " " + now.value
        return ZStack(alignment: .topLeading) {
            Color.black
            if open { opened(now).transition(.opacity) } else { shoulders.transition(.opacity) }
        }
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Island, " + now.title)
        .accessibilityValue(spoken)
        .accessibilityHint(hint)
        .accessibilityAdjustableAction { direction in
            switch direction { case .increment: step(1); case .decrement: step(-1); @unknown default: break }
        }
        .accessibilityAction(.default, tap)
        .accessibilityAction(named: "Menu", openMenu)
        .accessibilityShowsLargeContentViewer { Text(large) }
    }

    private var shoulders: some View {
        let film = HStack(spacing: 8) {
            Circle().fill(EdgeInk.accent.opacity(0.8)).frame(width: 8, height: 8)
            Text(self.film.name).lineLimit(1).minimumScaleFactor(0.6)
        }
        let count = HStack(spacing: 5) {
            if let frames {
                Text(frames.number).foregroundStyle(EdgeInk.accent).monospacedDigit()
                Text(frames.word).opacity(0.5)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        return HStack(spacing: 0) {
            film.frame(maxWidth: .infinity)
            Color.clear.frame(width: cutout)
            count.frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 10)
        .font(.system(size: 14, weight: .semibold))
        .frame(maxHeight: .infinity)
    }

    private func opened(_ now: Reading) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(now.title + " · " + now.mode).font(.system(size: 11, weight: .semibold)).textCase(.uppercase).tracking(0.6)
                .foregroundStyle(EdgeInk.accent)
            Text(now.value).font(.system(size: 62, weight: .semibold, design: .rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.4)
            Spacer(minLength: 0)
            HStack {
                ForEach(row, id: \.0) { k, text in
                    Text(text).foregroundStyle(k == keyed ? EdgeInk.accent : .white.opacity(0.45))
                    if k != row.last?.0 { Spacer(minLength: 4) }
                }
            }
            .font(.system(size: 12, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 30).padding(.top, 50).padding(.bottom, 16)
    }

    private struct Reading { let title, mode, value, spoken: String }

    private func reading(_ k: EdgeScreen.Keyed) -> Reading {
        let c = controls
        switch k {
        case .bias:
            return Reading(title: "Exposure", mode: c.isPro ? "compensation" : "auto", value: c.biasLabel, spoken: "Exposure compensation " + c.biasLabel)
        case .key(let key):
            let f = c.keys[key.rawValue], set = f.mark == .none || f.mark == .card
            return Reading(title: ControlStyle.fullName(f.name), mode: set ? "manual" : "auto", value: LoadedScreen.printed(f),
                           spoken: ControlStyle.fullName(f.name) + " " + LoadedScreen.spoken(f))
        }
    }

    /// The bottom row: every setting the island can show, the one it sets lit.
    private var row: [(EdgeScreen.Keyed, String)] {
        let c = controls
        let keys: [ControlKey] = c.isPro ? [.shutter, .iso, .focus, .whiteBalance] : [.shutter, .iso]
        return [(.bias, "EV " + ControlsModel.biasNumber(Int((c.bias * 3).rounded())))] + keys.map { (.key($0), LoadedScreen.printed(c.keys[$0.rawValue])) }
    }
}

/// The meter on the right edge, beside the Camera Control (which is on the right whatever the hand): a black strip with a green
/// tick, up for over. It reads `EdgeScreen.needle`. A meter, not a control.
private struct EdgeNeedle: View {
    let controls: ControlsModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let c = controls
        let (stops, label) = EdgeScreen.needle(pro: c.isPro, exposureAuto: c.dial.stop(for: .shutter).value == nil && c.dial.stop(for: .iso).value == nil,
                                               bias: c.bias, meter: c.meterStops, ev: c.ev)
        GeometryReader { geo in
            let h = geo.size.height, y = h / 2 - CGFloat(min(max(stops, -3), 3)) / 3 * (h / 2 - 10)
            ZStack(alignment: .topLeading) {
                UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 4).fill(.black)
                Capsule().fill(EdgeInk.accent).shadow(color: EdgeInk.accent, radius: 5)
                    .frame(width: 4, height: 16).offset(x: (geo.size.width - 4) / 2, y: y - 8)
                Text(label).font(.system(size: 10, weight: .semibold)).monospacedDigit().fixedSize()
                    .shadow(color: .black.opacity(0.6), radius: 2)
                    .frame(width: 40, alignment: .trailing)
                    .offset(x: -46, y: y - 7)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.large)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: stops)
        .allowsHitTesting(false)
        .accessibilityHidden(true)   // the island speaks the value; the meter is the same reading
    }
}

/// The quiet shutter at the foot, for when the Camera Control is out of reach: a thin ring round a ring. Pressed it rests the lens;
/// lifted inside, it fires. Its own view, so the refusal it reads redraws only the shutter.
private struct EdgeShutter: View {
    let controls: ControlsModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let c = controls, down = c.isLocked
        return ZStack {
            Circle().fill(.black.opacity(0.25)).overlay(Circle().strokeBorder(.white.opacity(0.5), lineWidth: 1.5))
            Circle().strokeBorder(.white.opacity(0.8), lineWidth: 2).padding(10)
                .scaleEffect(down ? 0.88 : 1)
        }
        .animation(reduceMotion ? nil : .spring(response: 0.18, dampingFraction: 0.6), value: down)
        .contentShape(.circle)
        .designShutter(c)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Shutter")
        .accessibilityValue(c.lensIsRefusing ?? (down ? "Exposure and focus locked." : ""))
        .accessibilityHint("Press to take the picture.")
        .accessibilityAction {
            if let why = c.lensIsRefusing { c.announce(why) }
            c.lensRested(); c.lensLifted(fired: true)
        }
    }
}
