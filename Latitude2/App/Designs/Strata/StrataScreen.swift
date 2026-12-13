import LatitudeKit
import SwiftUI

/// Strata, "light, through glass, onto film", built flat: the picture fills the screen, and at the foot lie the edges of three sheets
/// in the order light travels: Glass (lens, focus), Film (stock, roll), Light (exposure). A tap on an edge, or a drag up from it,
/// lifts that sheet and brings its controls to the thumb; a tap on it again, or on the picture, lowers it; lifting another swaps.
/// The shutter, the gallery and settings stay where they are.
struct StrataScreen: View {
    let deck: CameraDeck
    @State private var lifted: StrataSheet?
    @State private var rowWidth: CGFloat = 0   // the film row's, for which neighbour a tap lands on
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What the Light sheet's ruler sets: exposure compensation in auto, a key in Pro.
    enum Ruled: Equatable { case bias, key(ControlKey) }

    var body: some View {
        let l = StrataLayout.resolve(size: deck.size, safe: deck.safe, hand: deck.hand, lifted: lifted)
        let c = deck.controls
        ZStack(alignment: .topLeading) {
            // A tap on the picture lowers the sheet and still focuses.
            deck.picture
                .frame(width: l.picture.width, height: l.picture.height)
                .simultaneousGesture(TapGesture().onEnded { lower() })
            SheetSlip(controls: c, ink: .white, ground: .black)
                .place(CGRect(x: StrataLayout.margin + 52, y: deck.safe.top + 8, width: deck.size.width - 2 * (StrataLayout.margin + 52), height: 64))
            key(l.settings, label: "Settings", action: deck.openSettings) {
                Image(systemName: "gearshape.fill").font(.system(size: 18, weight: .semibold))
            }
            key(l.gallery, label: "Photos", action: deck.openGallery) {
                Image(systemName: "photo.on.rectangle").font(.system(size: 17, weight: .semibold))
            }
            if c.isPro {
                key(l.reset, label: ControlsModel.resetSentence, clicks: false, action: { c.resetToAutomatic() }) {   // plays its own click
                    Image(systemName: "arrow.counterclockwise").font(.system(size: 17, weight: .semibold))
                }
                .accessibilityHint("Sets every key back to automatic.")
            }
            if let lifted {
                Leaf { panel(lifted) }
                    .place(l.panel)
                    .id(lifted)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.92, anchor: .bottom).combined(with: .offset(y: 24)).combined(with: .opacity))
            }
            Leaf { edges(l) }
            StrataShutter(controls: c).place(l.shutter)
        }
        .foregroundStyle(.white)
        .frame(width: deck.size.width, height: deck.size.height, alignment: .topLeading)
        #if DEBUG
        .onAppear {
            guard Self.debugLight else { return }
            lifted = .light
            if c.isPro, c.apertureVaries { c.light(.aperture) }
        }
        #endif
    }

    #if DEBUG
    /// LAT2_STRATA_LIGHT=1 (a launch argument or in the environment) lifts the Light sheet at launch, aperture lit where it varies,
    /// for screenshots.
    private static var debugLight: Bool {
        let p = ProcessInfo.processInfo
        return p.environment["LAT2_STRATA_LIGHT"] == "1" || p.arguments.contains("LAT2_STRATA_LIGHT=1")
    }
    #endif

    // MARK: - Lifting

    /// A tap on an edge: lifts its sheet, lowers it if it is up, swaps from another.
    static func toggled(_ s: StrataSheet, lifted: StrataSheet?) -> StrataSheet? { lifted == s ? nil : s }

    /// A drag from an edge that lifts its sheet: more than 30 pt up, more up than sideways.
    static func liftsUp(_ t: CGSize) -> Bool { t.height < -30 && abs(t.width) < -t.height }

    /// A swipe across the film row: left (more than 40 pt, more across than up) for the next stock, right for the one before.
    static func filmSwipe(_ t: CGSize) -> Int { abs(t.width) > 40 && abs(t.width) > abs(t.height) ? (t.width < 0 ? 1 : -1) : 0 }

    /// What one touch on the film row does, decided once as it lifts: a swipe steps; a tap (under 10 pt) on a neighbour steps to it;
    /// anything else nothing. One gesture for the whole row, so a touch never loads a film twice.
    static func filmTouch(_ t: CGSize, at x: CGFloat, width: CGFloat) -> Int {
        let swipe = filmSwipe(t)
        if swipe != 0 { return swipe }
        guard hypot(t.width, t.height) < 10 else { return 0 }
        return x < neighbourWidth + 6 ? -1 : x > width - neighbourWidth - 6 ? 1 : 0
    }

    static let neighbourWidth: CGFloat = 70

    enum EdgeTouch: Equatable { case tap, lift }

    /// What one touch on an edge does, decided once as it lifts: a drag up lifts, a tap (under 10 pt) toggles, anything else nothing.
    static func edgeTouch(_ t: CGSize) -> EdgeTouch? { liftsUp(t) ? .lift : hypot(t.width, t.height) < 10 ? .tap : nil }

    /// The Light sheet's ruler: exposure compensation in auto; in Pro the lit key when it is one of the sheet's `keys`, else compensation.
    /// Read from Pro each time, so Pro going off leaves no key behind.
    static func ruled(pro: Bool, lit: ControlKey, keys: [ControlKey]) -> Ruled {
        guard pro else { return .bias }
        return keys.contains(lit) ? .key(lit) : .bias   // a key lit elsewhere (aperture on a fixed lens): none of the sheet's shows lit
    }

    /// The Light sheet's keys in Pro; aperture only where the lens's varies (`ControlsModel.proKeys`).
    static let lightKeys: [ControlKey] = [.shutter, .aperture, .iso, .whiteBalance, .focus]

    /// Lifting is a sheet rising (scale, offset and shadow); with Reduce Motion a plain cross-fade.
    private var motion: Animation { reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.3, dampingFraction: 0.85) }

    private func toggle(_ s: StrataSheet) {
        deck.controls.press()
        withAnimation(motion) { lifted = Self.toggled(s, lifted: lifted) }
    }

    private func lift(_ s: StrataSheet) {
        guard lifted != s else { return }
        deck.controls.press()
        withAnimation(motion) { lifted = s }
    }

    private func lower() {
        guard lifted != nil else { return }
        withAnimation(motion) { lifted = nil }
    }

    // MARK: - The edges

    private func edges(_ l: StrataLayout) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(StrataSheet.allCases.enumerated()), id: \.offset) { i, s in edge(s, l.edges[i]) }
        }
    }

    private func edge(_ s: StrataSheet, _ rect: CGRect) -> some View {
        let up = lifted == s, tint = StrataInk.tint(s), (state, spoken) = read(s)
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return VStack(alignment: .leading, spacing: 2) {
            Text(Self.title(s)).font(.system(size: 11, weight: .bold)).textCase(.uppercase).tracking(0.8).foregroundStyle(tint)
            Text(state).font(.system(size: 13, weight: .semibold, design: .monospaced)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.55)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(tint.opacity(up ? 0.3 : 0.14), in: shape)
        .background(.ultraThinMaterial, in: shape)
        .overlay(shape.strokeBorder(tint.opacity(up ? 0.95 : 0.45), lineWidth: up ? 1.5 : 1))
        .shadow(color: .black.opacity(up ? 0.45 : 0.2), radius: up ? 10 : 4, y: up ? 5 : 2)
        .offset(y: up && !reduceMotion ? -6 : 0)   // Reduce Motion: the edge only brightens
        .contentShape(.rect)
        // One gesture for tap and lift. Global: the edge rises as its sheet lifts, and a local translation would move with it.
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global).onEnded { g in
            switch Self.edgeTouch(g.translation) {
            case .lift: lift(s)
            case .tap: toggle(s)
            case nil: break
            }
        })
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(up ? [.isButton, .isSelected] : .isButton)
        .accessibilityLabel(Self.title(s) + " sheet")
        .accessibilityValue(spoken)
        .accessibilityHint(up ? "Lowers it." : "Lifts it: its controls come to the thumb.")
        .accessibilityAction { toggle(s) }
        .accessibilityShowsLargeContentViewer { Text(Self.title(s) + " " + state) }
        .place(rect)
    }

    static func title(_ s: StrataSheet) -> String {
        switch s { case .glass: "Glass"; case .film: "Film"; case .light: "Light" }
    }

    /// What an edge prints, and says: the lens and focus, the film, the exposure.
    private func read(_ s: StrataSheet) -> (String, String) {
        let c = deck.controls
        switch s {
        case .glass:
            let focus = c.keys[ControlKey.focus.rawValue], lens = deck.lens?.front == true ? "Front" : deck.lens?.label ?? "1×"
            return (lens + " · " + LoadedScreen.printed(focus), (deck.lens?.spoken ?? "") + ", focus " + LoadedScreen.spoken(focus))
        case .film:
            return (deck.liveFilm.name, deck.liveFilm.name + (frames.map { ", " + $0 } ?? ""))
        case .light:
            guard c.isPro else { return (c.biasLabel, "Exposure compensation " + c.biasLabel) }
            let shutter = c.keys[ControlKey.shutter.rawValue], iso = c.keys[ControlKey.iso.rawValue]
            return (LoadedScreen.printed(shutter) + " · " + LoadedScreen.printed(iso),
                    "Shutter " + LoadedScreen.spoken(shutter) + ", ISO " + LoadedScreen.spoken(iso))
        }
    }

    /// The roll's count: the next frame, of the roll's length where it has one.
    private var frames: String? {
        guard let cap = deck.capture else { return nil }
        let next = cap.frame + 1
        return "Frame " + (cap.roll?.frameLabel(next) ?? "\(next)") + (cap.roll?.length.map { " of \($0)" } ?? "")
    }

    // MARK: - The panel

    /// The lifted sheet's controls, flat at the thumb, in the sheet's colour.
    private func panel(_ s: StrataSheet) -> some View {
        let tint = StrataInk.tint(s), shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return Group {
            switch s {
            case .glass: glass(tint)
            case .film: film(tint)
            case .light: light(tint)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.35), in: shape)
        .background(.ultraThinMaterial, in: shape)
        .overlay(shape.strokeBorder(tint.opacity(0.6), lineWidth: 1))
        .shadow(color: .black.opacity(0.45), radius: 18, y: 8)
        .contentShape(shape)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Self.title(s) + " sheet")
        .accessibilityAction(.escape) { lower() }
    }

    /// Glass: a key for every lens, and focus: Pro's focus ladder on a ruler, or the camera's own focus in auto.
    private func glass(_ tint: Color) -> some View {
        let c = deck.controls, lenses = deck.lenses.isEmpty ? [deck.lens ?? Lens(id: "", zoom: 1)] : deck.lenses
        let panel = StrataLayout.resolve(size: deck.size, safe: deck.safe, hand: deck.hand, lifted: .glass).panel
        let width = StrataLayout.lensKeyWidth(panel: panel, count: lenses.count)
        return VStack(spacing: 8) {
            HStack(spacing: 6) {
                ForEach(lenses, id: \.self) { lens in
                    let on = lens == deck.lens
                    Button { deck.lenses.isEmpty ? deck.stepLens(1) : deck.chooseLens(lens) } label: {
                        Group {
                            if lens.front { Image(systemName: "arrow.triangle.2.circlepath.camera").font(.system(size: 15, weight: .semibold)) }
                            else { Text(lens.label).font(.system(size: 14, weight: .semibold, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.6) }
                        }
                        .foregroundStyle(on ? .black : .white)
                        .frame(width: width).frame(maxHeight: .infinity)
                        .background(on ? AnyShapeStyle(tint) : AnyShapeStyle(.white.opacity(0.1)), in: .rect(cornerRadius: 12))
                        .contentShape(.rect)
                    }
                    .buttonStyle(StrataPress())   // the lens step plays its own detent
                    .accessibilityLabel(lens.spoken)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .frame(height: 44)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Lenses")
            if c.isPro {
                let f = c.keys[ControlKey.focus.rawValue]
                SheetRuler(value: LoadedScreen.printed(f), spoken: "Focus", spokenValue: LoadedScreen.spoken(f), close: lower,
                           ink: tint, ground: .clear, shade: .black.opacity(0.3)) { by in if c.dial.lit != .focus { c.light(.focus) }; c.step(by) }
            } else {
                Text("Auto focus")
                    .font(.system(size: 17, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.black.opacity(0.2), in: .rect(cornerRadius: 14))
                    .accessibilityHint("The camera focuses itself; tap the picture to focus there. Turn on Pro in the Light sheet to focus by hand.")
            }
        }
    }

    /// Film: the stock loaded between its neighbours along the film list (a tap or a swipe steps, stopping at the ends), and all films.
    private func film(_ tint: Color) -> some View {
        let now = deck.liveFilm, all = FilmStock.all, at = all.firstIndex { $0.id == now.id } ?? 0
        return VStack(spacing: 8) {
            HStack(spacing: 6) {
                neighbour(all.indices.contains(at - 1) ? all[at - 1] : nil, by: -1)
                VStack(spacing: 3) {
                    Text(now.name).font(.system(size: 19, weight: .semibold)).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.6)
                    Text(now.character).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                }
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.white.opacity(0.1), in: .rect(cornerRadius: 14))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Film")
                .accessibilityValue(now.name + (frames.map { ", " + $0 } ?? ""))
                .accessibilityHint("Swipe up or down to change film.")
                .accessibilityAdjustableAction { direction in
                    switch direction { case .increment: deck.stepFilm(1); case .decrement: deck.stepFilm(-1); @unknown default: break }
                }
                neighbour(all.indices.contains(at + 1) ? all[at + 1] : nil, by: 1)
            }
            .contentShape(.rect)
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { rowWidth = $0 }
            .gesture(DragGesture(minimumDistance: 0).onEnded { g in
                let by = Self.filmTouch(g.translation, at: g.startLocation.x, width: rowWidth)
                if by != 0 { deck.stepFilm(by) }
            })
            HStack {
                Text(frames ?? "").font(.system(size: 13, weight: .semibold, design: .monospaced)).monospacedDigit()
                    .foregroundStyle(.white.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 8)
                Button { deck.openFilmSheet() } label: {
                    Text("All films").font(.system(size: 14, weight: .semibold)).padding(.horizontal, 14)
                        .frame(minWidth: 44, maxHeight: .infinity)
                        .background(.white.opacity(0.14), in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(StrataPress { deck.controls.press() })
                .accessibilityHint("Opens the film sheet.")
            }
            .frame(height: 44)
        }
    }

    /// A neighbouring stock, dim at the row's end; a tap loads it. Past the first or last there is none, and a tap is felt as the end.
    /// Not a button: the row's one gesture reads a tap on it, so a swipe that starts here cannot load a film as well.
    private func neighbour(_ stock: FilmStock?, by: Int) -> some View {
        Text(stock?.name ?? "")
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                .padding(.horizontal, 4)
                .frame(width: Self.neighbourWidth).frame(maxHeight: .infinity)
                .background(.white.opacity(stock == nil ? 0.03 : 0.06), in: .rect(cornerRadius: 12))
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { deck.stepFilm(by) }
                .accessibilityLabel(by < 0 ? "Previous film" : "Next film")
        .accessibilityValue(stock?.name ?? "none")
    }

    /// Light: the exposure-compensation ruler in auto; in Pro a row of four or five keys (aperture where the lens's varies) with a
    /// ruler for the lit one. Pro and Auto beside the keys, or beside the ruler when the keys need the whole row to keep 44 pt.
    private func light(_ tint: Color) -> some View {
        let c = deck.controls, keys = c.proKeys(Self.lightKeys), ruled = Self.ruled(pro: c.isPro, lit: c.dial.lit, keys: keys)
        let panel = StrataLayout.resolve(size: deck.size, safe: deck.safe, hand: deck.hand, lifted: .light).panel
        let inRow = !c.isPro || StrataLayout.modeKeysInRow(panel: panel, count: keys.count)
        let mode = StrataLayout.modeKeyWidth(keys: c.isPro && inRow ? keys.count : 0), lead = StrataLayout.modeKeysLead(deck.hand)
        return VStack(spacing: 8) {
            HStack(spacing: 6) {
                if inRow && lead { proKey(tint, width: mode); autoKey(width: mode) }
                if c.isPro {
                    ForEach(keys, id: \.self) { k in lightKey(k, on: ruled == .key(k), tint: tint) }
                } else {
                    Text("Exposure").font(.system(size: 13, weight: .bold)).textCase(.uppercase).tracking(0.8).foregroundStyle(tint)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 4)
                        .accessibilityHidden(true)
                }
                if inRow && !lead { proKey(tint, width: mode); autoKey(width: mode) }
            }
            .frame(height: 44)
            HStack(spacing: 6) {
                if !inRow && lead { proKey(tint, width: mode); autoKey(width: mode) }
                lightRuler(ruled, tint: tint)
                if !inRow && !lead { proKey(tint, width: mode); autoKey(width: mode) }
            }
        }
    }

    private func lightKey(_ k: ControlKey, on: Bool, tint: Color) -> some View {
        let c = deck.controls, f = c.keys[k.rawValue]
        return Button { if c.dial.lit != k { c.light(k) } else { c.press() } } label: {   // one click: lighting plays its own
            Text(LoadedScreen.printed(f).replacingOccurrences(of: "ISO ", with: ""))
                .font(.system(size: 13, weight: .semibold, design: .monospaced)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.55)
                .foregroundStyle(on ? .black : .white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(on ? AnyShapeStyle(tint) : AnyShapeStyle(.white.opacity(0.1)), in: .rect(cornerRadius: 12))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ControlStyle.fullName(f.name))
        .accessibilityValue(LoadedScreen.spoken(f))
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityHint("Swipe up or down to change it. Double-tap for its ruler.")
        .accessibilityAdjustableAction { direction in
            let by = direction == .increment ? 1 : direction == .decrement ? -1 : 0
            if by != 0 { if c.dial.lit != k { c.light(k) }; c.step(by) }
        }
    }

    @ViewBuilder private func lightRuler(_ ruled: Ruled, tint: Color) -> some View {
        let c = deck.controls
        switch ruled {
        case .bias:
            SheetRuler(value: c.biasLabel, spoken: "Exposure compensation", spokenValue: c.biasLabel, close: lower,
                       ink: tint, ground: .clear, shade: .black.opacity(0.3)) { c.nudgeBias($0) }
        case .key(let k):
            let f = c.keys[k.rawValue]
            SheetRuler(value: LoadedScreen.printed(f), spoken: ControlStyle.fullName(f.name), spokenValue: LoadedScreen.spoken(f), close: lower,
                       ink: tint, ground: .clear, shade: .black.opacity(0.3)) { by in if c.dial.lit != k { c.light(k) }; c.step(by) }
        }
    }

    private func proKey(_ tint: Color, width: CGFloat) -> some View {
        let pro = deck.controls.isPro
        return Button { deck.setPro(!pro) } label: {
            Text("Pro").font(.system(size: 13, weight: .bold))
                .foregroundStyle(pro ? .black : .white)
                .frame(width: width).frame(maxHeight: .infinity)
                .background(pro ? AnyShapeStyle(tint) : AnyShapeStyle(.white.opacity(0.1)), in: .rect(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(tint.opacity(0.6), lineWidth: 1))
        }
        .buttonStyle(StrataPress { deck.controls.press() })
        .accessibilityLabel("Pro controls")
        .accessibilityValue(pro ? "on" : "off, automatic")
        .accessibilityHint("Shows shutter, ISO, white balance and focus. Off, the camera sets them itself.")
    }

    /// Every setting back to automatic.
    private func autoKey(width: CGFloat) -> some View {
        Button { deck.controls.resetToAutomatic() } label: {
            Text("Auto").font(.system(size: 13, weight: .bold))
                .frame(width: width).frame(maxHeight: .infinity)
                .background(.white.opacity(0.1), in: .rect(cornerRadius: 12))
        }
        .buttonStyle(StrataPress())   // the reset clicks itself
        .accessibilityLabel("Reset to automatic")
    }

    // MARK: - Keys

    private func key<Label: View>(_ rect: CGRect, label: String, clicks: Bool = true, action: @escaping () -> Void,
                                  @ViewBuilder content: () -> Label) -> some View {
        Button { lower(); action() } label: {
            content().frame(maxWidth: .infinity, maxHeight: .infinity).background(.black.opacity(0.45), in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(StrataPress { if clicks { deck.controls.press() } })
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer { Text(label) }
        .place(rect)
    }
}

/// Strata's colours: each sheet's tint. Glass cool and clear, Film amber, Light warm white.
enum StrataInk {
    static let glass = Color(hex: 0xBFE3FF), film = Color(hex: 0xFFB347), light = Color(hex: 0xFFF1DC)
    static func tint(_ s: StrataSheet) -> Color {
        switch s { case .glass: glass; case .film: film; case .light: light }
    }
}

private struct StrataPress: ButtonStyle {
    var onPress: () -> Void = {}
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .onChange(of: configuration.isPressed) { _, now in if now { onPress() } }
    }
}

/// The shutter, a level above the edges: a white disc in a ring, casting a shadow on the picture. Pressed it rests the lens; lifted
/// inside, it fires. Its own view, so the refusal it reads redraws only the shutter.
private struct StrataShutter: View {
    let controls: ControlsModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let c = controls, down = c.isLocked
        return ZStack {
            Circle().fill(.white.opacity(0.16)).overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 3))
            Circle().fill(.white).padding(9).scaleEffect(down ? 0.9 : 1)
        }
        .shadow(color: .black.opacity(0.45), radius: 12, y: 8)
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
