import LatitudeKit
import SwiftUI

/// Drop: the picture fills the screen, and one bead of Liquid Glass sits under the thumb. A tap on it shoots (on the lens path); held
/// still it stretches into a band along the thumb's arc (slide along to set the value, inward to pick the setting: EV in auto; EV,
/// shutter, aperture (where the lens's varies), ISO, focus and WB in Pro); a flick up opens the film sheet, sideways steps the lens,
/// down opens the gallery; a slow drag moves it, and it stays where it is left. Its ring fills as the roll goes. Settings and PRO sit in the top corners.
/// One touch, one `DragGesture`: `DropGesture.classify` decides it as it lifts, and a one-shot sleep opens the band while it is held.
struct DropScreen: View {
    let deck: CameraDeck
    @State private var place = Preferences.dropPlace
    @State private var drift = CGSize.zero             // the bead following a slow drag
    @State private var downAt: Date?                   // the touch's landing, while one is down
    @State private var holdTask: Task<Void, Never>?
    @State private var track: DropTrack?               // the band is open
    @State private var applied = 0                     // stops the value really moved since counting began: where the knob is
    @State private var left = false                    // this touch has been out of the still radius
    @State private var setting: DropSetting = .ev
    @State private var press: ShutterPress
    @GestureState private var touching = false
    @Namespace private var glass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    init(deck: CameraDeck) {
        self.deck = deck
        _press = State(initialValue: ShutterPress(deck.controls))
    }

    var body: some View {
        let l = DropLayout.resolve(size: deck.size, safe: deck.safe, hand: deck.hand, place: place)
        let pro = deck.controls.isPro, settings = DropBand.settings(pro: pro, aperture: deck.controls.apertureVaries)
        let home = CGPoint(x: l.bead.midX, y: l.bead.midY)
        let shown = DropLayout.clamp(CGPoint(x: home.x + drift.width, y: home.y + drift.height), size: deck.size, safe: deck.safe, hand: deck.hand)
        let bead = CGRect(x: shown.x - l.bead.width / 2, y: shown.y - l.bead.height / 2, width: l.bead.width, height: l.bead.height)
        let band = DropBand.at(track?.anchor ?? home, hand: deck.hand, count: settings.count)
        let along = knobAlong
        ZStack(alignment: .topLeading) {
            deck.picture.frame(width: deck.size.width, height: deck.size.height)

            corner(l.settings, label: "Settings", action: deck.openSettings) {
                Image(systemName: "gearshape.fill").font(.system(size: 17, weight: .semibold))
            }
            corner(l.pro, label: "Pro controls", value: pro ? "on" : "off, automatic", action: { deck.setPro(!pro) }) {
                Text("PRO").font(.system(size: 12, weight: .bold)).tracking(1.2).foregroundStyle(pro ? Drop.amber : .white)
            }
            if pro {
                corner(l.reset, label: ControlsModel.resetSentence, clicks: false, action: { deck.controls.resetToAutomatic() }) {   // plays its own click
                    Image(systemName: "arrow.counterclockwise").font(.system(size: 17, weight: .semibold))
                }
                .accessibilityHint("Sets every key back to automatic.")
            }

            // Spacing: close enough to morph, apart enough that the beads stay beads.
            GlassEffectContainer(spacing: 4) {
                ZStack(alignment: .topLeading) {
                    if track != nil {
                        Color.clear.frame(width: deck.size.width, height: deck.size.height)
                            .modifier(DropGlass(shape: DropArc(band: band)))
                            .modifier(Morph(id: "band", in: glass, on: morphs))
                        ForEach(Array(settings.enumerated()), id: \.offset) { i, s in
                            Text(Self.short(s)).font(.system(size: 11, weight: .bold)).tracking(0.3)
                                .foregroundStyle(s == ruled ? Color.black : .white)
                                .frame(width: DropBand.beadSize, height: DropBand.beadSize)
                                .modifier(DropGlass(shape: Circle(), tint: s == ruled ? Drop.amber : nil))
                                .modifier(Morph(id: "bead\(i)", in: glass, on: morphs))
                                .at(band.beads[i])
                        }
                        Color.clear.modifier(DropGlass(shape: Circle(), ring: Drop.amber))
                            .modifier(Morph(id: "drop", in: glass, on: morphs))
                            .at(band.knob(along: along))
                    } else {
                        Color.clear.modifier(DropGlass(shape: Circle()))
                            .modifier(Morph(id: "drop", in: glass, on: morphs))
                            .at(bead)
                    }
                }
                .frame(width: deck.size.width, height: deck.size.height, alignment: .topLeading)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            if track != nil {
                DropTicks(band: band, along: along).allowsHitTesting(false).transition(.opacity)
                Leaf { knobFace }.at(band.knob(along: along)).allowsHitTesting(false).transition(.opacity)
            } else if drift == .zero {
                Leaf { caption }.place(l.caption).allowsHitTesting(false).transition(.opacity)
            }

            // The bead: what it shows, and the one gesture that decides every touch on it. Kept while the band is open, so the touch
            // that opened it goes on driving it.
            DropBeadFace(controls: deck.controls, capture: deck.capture, lens: deck.lens, open: track != nil,
                         film: deck.openFilmSheet, gallery: deck.openGallery, stepLens: deck.stepLens, shoot: shoot)
                .contentShape(.circle)
                .gesture(touch(l))
                .place(bead)
            Leaf { settingElements(settings) }.place(l.caption)
        }
        .foregroundStyle(.white)
        .frame(width: deck.size.width, height: deck.size.height, alignment: .topLeading)
        .coordinateSpace(.named(Self.space))
        .onChange(of: touching) { _, now in if !now { letGo() } }   // the system took the touch
        .onDisappear { letGo() }
        #if DEBUG
        .onAppear { if Self.debugBand { open(at: home); if pro { setting = .key(deck.controls.apertureVaries ? .aperture : .shutter) } } }
        #endif
    }

    /// The glass morphs between bead and band, unless Reduce Motion or Reduce Transparency is on: then it cross-fades.
    private var morphs: Bool { !reduceMotion && !reduceTransparency }
    private var motion: Animation { reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.32, dampingFraction: 0.82) }
    private var ruled: DropSetting { DropBand.ruled(setting, pro: deck.controls.isPro, aperture: deck.controls.apertureVaries) }
    /// The knob: where counting began, moved by the stops the value really took, so at a wall the knob stops with the value.
    private var knobAlong: CGFloat { (track?.base ?? 0) + CGFloat(applied) * DropBand.pitch }
    /// The screen's own space: the band is drawn in it and the finger measured in it.
    private static let space = "drop"

    #if DEBUG
    /// LAT2_DROP_BAND=1 (a launch argument or in the environment) opens the band at launch, for screenshots.
    private static var debugBand: Bool {
        let p = ProcessInfo.processInfo
        return p.environment["LAT2_DROP_BAND"] == "1" || p.arguments.contains("LAT2_DROP_BAND=1")
    }
    #endif

    // MARK: - The touch

    private func touch(_ l: DropLayout) -> some Gesture {
        // The screen's space: it does not move as the bead or the band redraws, and the band is drawn in it.
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
            .updating($touching) { _, state, _ in state = true }
            .onChanged { g in changed(g) }
            .onEnded { g in ended(g, l) }
    }

    private func changed(_ g: DragGesture.Value) {
        if downAt == nil {
            downAt = g.time
            holdTask?.cancel()
            let start = g.startLocation
            // One sleep from the landing, cancelled by movement or the lift: no repeating timer.
            holdTask = Task {
                try? await Task.sleep(for: .seconds(DropGesture.quick))
                guard !Task.isCancelled, downAt != nil, track == nil, drift == .zero else { return }
                open(at: start)
            }
        }
        if var t = track {
            let (step, pick, rebased, undo) = t.update(g.location, count: DropBand.settings(pro: deck.controls.isPro, aperture: deck.controls.apertureVaries).count)
            if rebased { applied = 0 }
            if undo != 0 { applied += set(undo) }   // on the old setting, before the pick: the slide in leaves nothing set
            if let pick { choose(pick) }
            if step != 0 { let n = set(step); applied += n; t.applied(n) }
            track = t
        } else if !DropGesture.isStill(g.translation) {
            holdTask?.cancel(); holdTask = nil
            left = true
            drift = g.translation
        }
    }

    private func ended(_ g: DragGesture.Value, _ l: DropLayout) {
        holdTask?.cancel(); holdTask = nil
        let at = downAt ?? g.time, wandered = left, duration = g.time.timeIntervalSince(at)
        downAt = nil; left = false
        if let t = track {
            close()
            // Lifted by the tap's limit, as the hold was firing and before it did anything: the lift wins, and it shoots.
            if !t.acted, duration <= DropGesture.quick, DropGesture.isStill(g.translation) { shoot() }
            return
        }
        switch DropGesture.classify(duration: duration, translation: g.translation, velocity: g.velocity, left: wandered) {
        case .tap: shoot()
        case .hold: break                                    // lifted as the band was opening: nothing
        case .flick(let way):
            withAnimation(motion) { drift = .zero }
            flick(way)
        case .move:
            let c = DropLayout.clamp(CGPoint(x: l.bead.midX + g.translation.width, y: l.bead.midY + g.translation.height), size: deck.size, safe: deck.safe, hand: deck.hand)
            let kept = DropLayout.fraction(c, size: deck.size)
            Preferences.dropPlace = kept
            var still = Transaction(); still.disablesAnimations = true
            withTransaction(still) { place = kept; drift = .zero }
        }
    }

    /// The touch ended without a lift the gesture saw (the system took it, or the screen went): the band closes, the bead goes home.
    private func letGo() {
        holdTask?.cancel(); holdTask = nil
        downAt = nil; left = false
        press.cancel()
        if track != nil { close() }
        if drift != .zero { withAnimation(motion) { drift = .zero } }
    }

    private func shoot() {
        press.down()
        press.lift(inside: true)
    }

    private func flick(_ way: DropGesture.Direction) {
        switch way {
        case .up: deck.controls.press(); deck.openFilmSheet()      // whatever the shutter's state: film is never locked out
        case .down: deck.controls.press(); deck.openGallery()
        case .right: deck.stepLens(1)                               // the lens step plays its own detent
        case .left: deck.stepLens(-1)
        }
    }

    // MARK: - The band

    /// The band opens round the thumb at `finger` (the screen's space), its knob under it.
    private func open(at finger: CGPoint) {
        let c = deck.controls
        setting = DropBand.ruled(setting, pro: c.isPro, aperture: c.apertureVaries)
        let band = DropBand.resolve(centre: finger, size: deck.size, safe: deck.safe, hand: deck.hand, count: DropBand.slots)
        c.press()
        withAnimation(motion) {
            track = DropTrack(anchor: band.anchor, hand: deck.hand, finger: finger, picked: DropBand.index(of: setting, pro: c.isPro, aperture: c.apertureVaries))
            applied = 0
        }
    }

    private func close() {
        withAnimation(motion) { track = nil; applied = 0 }
    }

    /// Bead `i` picked: it lights, as the keys of the other designs do.
    private func choose(_ i: Int) {
        let c = deck.controls, list = DropBand.settings(pro: c.isPro, aperture: c.apertureVaries)
        guard list.indices.contains(i) else { return }
        setting = list[i]
        switch setting {
        case .ev: c.press()
        case .key(let k): if c.dial.lit != k { c.light(k) } else { c.press() }   // lighting plays its own click
        }
    }

    /// `by` stops of the setting, read from Pro each time: Pro going off while the band is open leaves EV. Returns the stops the
    /// value really moved, signed as `by`: fewer at a wall.
    private func set(_ by: Int) -> Int {
        let c = deck.controls, s = ruled
        let before = Self.position(s, c)
        switch s {
        case .ev: c.nudgeBias(by)
        case .key(let k): if c.dial.lit != k { c.light(k) }; c.step(by)
        }
        return by.signum() * min(abs(Self.position(s, c) - before), abs(by))
    }

    /// Where a setting's value is along its ladder: EV in thirds, a key by its stop.
    private static func position(_ s: DropSetting, _ c: ControlsModel) -> Int {
        switch s {
        case .ev: Int((c.bias * 3).rounded())
        case .key(let k): c.dial.index[k] ?? 0
        }
    }

    // MARK: - Readings

    /// The knob: the value being set, and its name.
    private var knobFace: some View {
        let (value, _) = read(ruled)
        return VStack(spacing: 3) {
            Text(value).font(.system(size: 19, weight: .semibold, design: .rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.5)
            Text(Self.knobName(ruled)).font(.system(size: 9, weight: .bold)).textCase(.uppercase).tracking(0.8)
                .foregroundStyle(Drop.amber).lineLimit(1)
        }
        .padding(8)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityHidden(true)
    }

    /// The film and the roll's count, under the bead.
    private var caption: some View {
        Text(deck.liveFilm.name + (count.map { " · " + $0 } ?? ""))
            .font(.system(size: 12, weight: .semibold)).monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.7)
            .shadow(color: .black.opacity(0.6), radius: 3)
            .frame(maxWidth: .infinity)
            .dynamicTypeSize(...DynamicTypeSize.large)
            .accessibilityHidden(true)   // the Shutter's value says it
    }

    private var count: String? {
        guard let cap = deck.capture else { return nil }
        return cap.roll?.length.map { "\(cap.frame) / \($0)" }   // an open-ended roll: the film alone
    }

    /// One adjustable element a setting, for VoiceOver: the band without the hold.
    private func settingElements(_ settings: [DropSetting]) -> some View {
        let c = deck.controls
        return HStack(spacing: 0) {
            ForEach(settings, id: \.self) { s in
                let (_, spoken) = read(s)
                Color.clear
                    .accessibilityElement()
                    .accessibilityLabel(Self.name(s))
                    .accessibilityValue(spoken)
                    .accessibilityHint("Swipe up or down to change it.")
                    .accessibilityAdjustableAction { direction in
                        let by = direction == .increment ? 1 : direction == .decrement ? -1 : 0
                        guard by != 0 else { return }
                        switch s {
                        case .ev: c.nudgeBias(by)
                        case .key(let k): if c.dial.lit != k { c.light(k) }; c.step(by)
                        }
                    }
            }
        }
        .allowsHitTesting(false)
    }

    /// What a setting prints, and says.
    private func read(_ s: DropSetting) -> (String, String) {
        let c = deck.controls
        switch s {
        case .ev: return (ControlsModel.biasNumber(Int((c.bias * 3).rounded())), c.biasLabel)
        case .key(let k):
            let f = c.keys[k.rawValue]
            return (LoadedScreen.printed(f).replacingOccurrences(of: "ISO ", with: ""), LoadedScreen.spoken(f))
        }
    }

    static func name(_ s: DropSetting) -> String {
        switch s {
        case .ev: "Exposure compensation"
        case .key(let k): switch k { case .shutter: "Shutter"; case .iso: "ISO"; case .focus: "Focus"; case .whiteBalance: "White balance"; case .aperture: "Aperture" }
        }
    }

    /// The knob's small label.
    static func knobName(_ s: DropSetting) -> String {
        s == .ev || s == .key(.whiteBalance) ? short(s) : name(s)
    }

    static func short(_ s: DropSetting) -> String {
        switch s {
        case .ev: "EV"
        case .key(let k): switch k { case .shutter: "S"; case .iso: "ISO"; case .focus: "F"; case .whiteBalance: "WB"; case .aperture: "A" }
        }
    }

    // MARK: - The corners

    private func corner<Label: View>(_ rect: CGRect, label: String, value: String? = nil, clicks: Bool = true, action: @escaping () -> Void,
                                     @ViewBuilder content: () -> Label) -> some View {
        Button(action: action) {
            content().frame(maxWidth: .infinity, maxHeight: .infinity)
                .modifier(DropGlass(shape: Capsule()))
                .contentShape(.capsule)
        }
        .buttonStyle(DropPress { if clicks { deck.controls.press() } })
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityLabel(label)
        .accessibilityValue(value ?? "")
        .accessibilityShowsLargeContentViewer { Text(label) }
        .place(rect)
    }
}

/// Drop's colour: the amber of the roll ring and the lit bead.
enum Drop {
    static let amber = Color(hex: 0xFFB347)
}

extension View {
    /// Centred on `rect` at its size, by layout (not an offset), so the glass morph sees where it is.
    fileprivate func at(_ rect: CGRect) -> some View {
        frame(width: rect.width, height: rect.height).position(x: rect.midX, y: rect.midY)
    }
}

/// Liquid Glass in `shape`; under Reduce Transparency a solid dark plate with a white ring.
private struct DropGlass<S: Shape>: ViewModifier {
    let shape: S
    var tint: Color? = nil
    var ring: Color? = nil
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(shape.fill(tint ?? Color(hex: 0x141416))).overlay(shape.stroke(ring ?? .white, lineWidth: 2))
        } else {
            content.glassEffect(tint.map { .regular.tint($0) } ?? .regular, in: shape)
                .overlay(ring.map { shape.stroke($0.opacity(0.9), lineWidth: 2) })
        }
    }
}

/// The glass's place in the morph; with `on` false, a plain cross-fade.
private struct Morph: ViewModifier {
    let id: String
    let ns: Namespace.ID
    let on: Bool
    init(id: String, in ns: Namespace.ID, on: Bool) { self.id = id; self.ns = ns; self.on = on }

    func body(content: Content) -> some View {
        if on { content.glassEffectID(id, in: ns) } else { content.transition(.opacity) }
    }
}

/// The band's arc, in the screen's space: `thickness` wide along the arc, round-ended.
private struct DropArc: Shape {
    let band: DropBand
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let a = DropBand.point(from: band.anchor, hand: band.hand, along: -DropBand.reach, depth: 0)
        p.move(to: a)
        for i in 1...48 {
            p.addLine(to: DropBand.point(from: band.anchor, hand: band.hand, along: -DropBand.reach + CGFloat(i) * DropBand.reach / 24, depth: 0))
        }
        return p.strokedPath(StrokeStyle(lineWidth: DropBand.thickness, lineCap: .round, lineJoin: .round))
    }
}

/// The arc's scale: a tick every stop's 16 pt along the outer edge, a longer one every third.
private struct DropTicks: View {
    let band: DropBand
    let along: CGFloat      // the knob's place: no tick under it
    var body: some View {
        Canvas { ctx, _ in
            let n = Int(DropBand.reach / DropBand.pitch)
            for i in -n...n {
                let s = CGFloat(i) * DropBand.pitch, long = i % 3 == 0
                if abs(s - min(max(along, -DropBand.reach), DropBand.reach)) < DropBand.knobSize / 2 { continue }
                var p = Path()
                p.move(to: DropBand.point(from: band.anchor, hand: band.hand, along: s, depth: -DropBand.thickness / 2 + 6))
                p.addLine(to: DropBand.point(from: band.anchor, hand: band.hand, along: s, depth: -DropBand.thickness / 2 + (long ? 18 : 12)))
                ctx.stroke(p, with: .color(.white.opacity(long ? 0.9 : 0.5)), style: StrokeStyle(lineWidth: long ? 2 : 1.2, lineCap: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The bead's face: the roll ring filling as the roll goes, the white shutter disc (pressed while the lens rests), the lens's
/// multiplier flashed in it as the lens changes. VoiceOver's Shutter, with actions for film, lenses and the gallery. Its own view, so
/// the refusal and the roll it reads redraw only it.
private struct DropBeadFace: View {
    let controls: ControlsModel
    let capture: CaptureModel?
    let lens: Lens?
    let open: Bool
    let film: () -> Void
    let gallery: () -> Void
    let stepLens: (Int) -> Void
    let shoot: () -> Void
    @State private var flash: Lens?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let c = controls, down = c.isLocked
        ZStack {
            if !open {
                Circle().stroke(.white.opacity(0.22), lineWidth: 3).padding(4)
                Circle().trim(from: 0, to: progress).stroke(Drop.amber, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90)).padding(4)
                Circle().fill(.white.opacity(reduceTransparency ? 1 : 0.95)).padding(13)
                    .scaleEffect(down ? 0.9 : 1)
                if let flash {
                    Group {
                        if flash.front { Image(systemName: "arrow.triangle.2.circlepath.camera").font(.system(size: 18, weight: .semibold)) }
                        else { Text(flash.label).font(.system(size: 17, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6) }
                    }
                    .foregroundStyle(.black)
                    .transition(.opacity)
                }
            }
        }
        .transition(.opacity)
        .animation(reduceMotion ? nil : .spring(response: 0.18, dampingFraction: 0.6), value: down)
        .onChange(of: lens) { _, now in withAnimation(.easeOut(duration: 0.15)) { flash = now } }
        .task(id: flash) {
            guard flash != nil else { return }
            try? await Task.sleep(for: .seconds(0.9))   // one sleep a change: the flash fades
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.25)) { flash = nil }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Shutter")
        .accessibilityValue(c.lensIsRefusing ?? (down ? "Exposure and focus locked." : rollValue))
        .accessibilityHint("Press to take the picture. Actions: film, lenses, photos.")
        .accessibilityAction {
            if let why = c.lensIsRefusing { c.announce(why) }
            shoot()
        }
        .accessibilityAction(named: "Film") { film() }
        .accessibilityAction(named: "Next lens") { stepLens(1) }
        .accessibilityAction(named: "Previous lens") { stepLens(-1) }
        .accessibilityAction(named: "Photos") { gallery() }
    }

    /// The share of the roll taken; none until a roll with a length is loaded.
    private var progress: CGFloat {
        guard let cap = capture, let length = cap.roll?.length, length > 0 else { return 0 }
        return min(CGFloat(cap.frame) / CGFloat(length), 1)
    }

    private var rollValue: String {
        guard let cap = capture else { return "" }
        return "Frame \(cap.frame + 1)" + (cap.roll?.length.map { " of \($0)" } ?? "") + (lens.map { ", " + $0.spoken } ?? "")
    }
}

/// A plain press: dims a little, `onPress` as the finger lands.
private struct DropPress: ButtonStyle {
    var onPress: () -> Void = {}
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .onChange(of: configuration.isPressed) { _, now in if now { onPress() } }
    }
}
