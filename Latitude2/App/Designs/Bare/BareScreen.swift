import LatitudeKit
import SwiftUI
import UIKit

/// Bare, "zero chrome": the picture is the interface. Drag up or down for light, sideways for film, tap to focus; the lowest band is the
/// shutter, and a swipe up from it opens the gallery. Glass read-outs rise only under the finger and fade a second after it lifts.
/// Two fingers: a tap for Pro, a swipe down for settings. A long press, then sideways, turns the lens.
struct BareScreen: View {
    let deck: CameraDeck
    @State private var band: BareBand?
    @State private var readout: Readout?
    @State private var finger = CGPoint.zero
    @State private var axis: Axis?              // a drag keeps the axis it started on
    @State private var applied = 0              // thirds, films or lenses already taken in this drag
    @State private var filmAt = 0               // the film a film drag started from
    @State private var fade = 0                 // each touch restarts the read-out's fade
    @State private var lensFrom: CGFloat?       // x where a long press turned into a lens turn
    @State private var barShown = false
    @State private var barGone = false          // just hidden: its place still brings it back, so a late tap never focuses there
    @State private var barTouch = 0             // each touch on the bar restarts its 4 s
    @GestureState private var bandTouch = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Readout: Equatable { case exposure, film(Int), lens }

    /// Every job Bare does, each a named VoiceOver action on the one element over the screen; a name cannot exist without its action.
    enum Action: String, CaseIterable {
        case takePhoto = "Take photo", brighter = "Brighter", darker = "Darker", nextFilm = "Next film", previousFilm = "Previous film"
        case nextLens = "Next lens", pro = "Pro", gallery = "Gallery", settings = "Settings", allFilms = "All films", nextKey = "Next key"
    }
    static let actionNames = Action.allCases.map(\.rawValue)

    private static let space = "bare"

    var body: some View {
        let size = deck.size, c = deck.controls
        let bandTop = BareGesture.bandTop(size: size, safe: deck.safe)
        ZStack(alignment: .topLeading) {
            deck.picture
                .frame(width: size.width, height: size.height)
                .highPriorityGesture(pictureDrag)       // a drag of 10 pt is light or film; a tap falls through to the picture's focus
                .gesture(BareLongPress(began: { lensBegan($0) }, moved: { lensMoved($0) }, ended: { lensEnded() }))
            shelf(bandTop)
            if c.isPro { proChip.place(CGRect(x: size.width / 2 - 110, y: deck.safe.top + 8, width: 220, height: 44)) }
            BareWords(controls: c).place(CGRect(x: 24, y: deck.safe.top + (c.isPro ? 60 : 8), width: size.width - 48, height: 80))
            if let readout { glass(readout).transition(.opacity) }
            if barShown { bar.transition(.opacity) }
            else if barGone { barCatch }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .coordinateSpace(.named(Self.space))
        .gesture(BareTwoFingerTap(action: togglePro))
        .gesture(BareTwoFingerSwipe(action: { deck.openSettings() }))
        .onAppear { band = BareBand(controls: c) }
        .onDisappear { band?.cancel() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Viewfinder")
        .accessibilityValue(spokenValue)
        .accessibilityHint("Double-tap to take a photo. Swipe up or down for actions.")
        .accessibilityAction { act(.takePhoto) }
        .accessibilityActions { ForEach(Action.allCases, id: \.self) { a in Button(a.rawValue) { act(a) } } }
    }

    private enum Axis { case exposure, film }

    // MARK: - Touches

    /// One finger on the picture, past the 10 pt slop: light up and down, film sideways, decided by where it first went.
    private var pictureDrag: some Gesture {
        DragGesture(minimumDistance: BareGesture.slop, coordinateSpace: .named(Self.space))
            .onChanged { d in
                guard lensFrom == nil else { return }
                if axis == nil {
                    switch BareGesture.classify(start: d.startLocation, translation: d.translation, size: deck.size, safe: deck.safe) {
                    case .exposure: begin(.exposure)
                    case .film: begin(.film)
                    default: return
                    }
                }
                finger = d.location
                if axis == .exposure { light(to: Int(-d.translation.height / BareGesture.third)) }
                else { film(to: Int(-d.translation.width / BareGesture.stock)) }
            }
            .onEnded { _ in
                if axis == .film { commitFilm() }
                axis = nil
                fadeSoon()
            }
    }

    private func begin(_ a: Axis) {
        axis = a; applied = 0
        filmAt = FilmStock.all.firstIndex { $0.id == deck.film.id } ?? 0
        show(a == .exposure ? .exposure : .film(filmAt))
    }

    /// The bias in auto, the lit key in Pro, a third (a stop of the key) for each 24 pt.
    private func light(to n: Int) {
        guard n != applied else { return }
        let c = deck.controls
        if c.isPro { c.step(n - applied) } else { c.nudgeBias(n - applied) }
        applied = n
        show(.exposure)
    }

    /// The film under the finger, a stock each 60 pt, stopping at the first and last with the end-stop feel. It loads on lift.
    private func film(to n: Int) {
        let last = FilmStock.all.count - 1, to = min(max(filmAt + n, 0), last)
        if case .film(let was) = readout, was == to {
            if filmAt + n != to, n != applied { deck.controls.wall() }
            applied = n
            return
        }
        applied = n
        deck.controls.detent()
        show(.film(to))
    }

    private func commitFilm() {
        guard case .film(let to) = readout, to != filmAt else { return }
        deck.stepFilm(to - filmAt)
    }

    /// The shutter band: a press shoots on lift, a swipe up opens the gallery, sideways changes film; a drag down is swallowed.
    private func shelf(_ top: CGFloat) -> some View {
        let size = deck.size, rect = CGRect(x: 0, y: top, width: size.width, height: size.height - top)
        return ZStack(alignment: .topLeading) {
            Color.clear.contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                    .updating($bandTouch) { _, state, _ in state = true }
                    .onChanged { d in
                        guard BareGesture.classify(start: d.startLocation, translation: .zero, size: size, safe: deck.safe) != .none,
                              let band else { return }
                        if case .film(let n) = band.changed(d.translation) {
                            if axis != .film { begin(.film) }
                            finger = d.location
                            film(to: n)
                        }
                    }
                    .onEnded { d in
                        guard let band else { return }
                        switch band.ended(d.translation, inside: rect.contains(d.location)) {
                        case .film: commitFilm()
                        case .gallery: deck.openGallery()   // the deck of this drawing: an older one's screen may not be ready
                        default: break
                        }
                        axis = nil
                        fadeSoon()
                    })
                .onChange(of: bandTouch) { _, now in if !now { band?.cancel() } }   // the system took the touch
            rest(rect)
        }
        .place(rect)
    }

    /// At rest: one hairline lip of glass along the band's top, and the film and frame at the very foot. The film opens the film
    /// sheet; the frame opens the bar of controls.
    private func rest(_ rect: CGRect) -> some View {
        let cap = deck.capture, frame = cap?.frame ?? 0, length = cap?.roll?.length
        let foot = rect.height - max(deck.safe.bottom, 12) - 30
        let film = Button { deck.openFilmSheet() } label: { label(deck.film.name) }.buttonStyle(.plain)
        let count = Button { showBar() } label: {
            label(length.map { "\(frame) / \($0)" } ?? "\(frame)").monospacedDigit()
        }.buttonStyle(.plain)
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(.white.opacity(0.34)).frame(width: rect.width, height: 1)
                .shadow(color: .white.opacity(0.35), radius: 1, y: 1)
                .allowsHitTesting(false)
            Capsule().fill(.white.opacity(0.85)).frame(width: 44, height: 5).shadow(color: .white.opacity(0.6), radius: 7)
                .offset(x: rect.width / 2 - 22, y: -2)
                .allowsHitTesting(false)
            HStack {
                if deck.hand == .right { film; Spacer(); count } else { count; Spacer(); film }
            }
            .padding(.horizontal, 26)
            .frame(width: rect.width, height: 44)
            .offset(y: foot)
            if let length, length > 0 {
                Capsule().fill(.white.opacity(0.22))
                    .overlay(alignment: deck.hand == .right ? .leading : .trailing) {
                        Capsule().fill(.white).frame(width: (rect.width - 60) * min(1, CGFloat(frame) / CGFloat(length)))
                    }
                    .frame(width: rect.width - 60, height: 2)
                    .offset(x: 30, y: foot + 44)
                    .allowsHitTesting(false)
            }
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.system(.subheadline, design: .rounded, weight: .semibold)).foregroundStyle(.white.opacity(0.86))
            .shadow(color: .black.opacity(0.5), radius: 3)
            .lineLimit(1).minimumScaleFactor(0.6)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
    }

    // MARK: - Lens, Pro

    private func lensBegan(_ p: CGPoint) {
        guard BareGesture.classify(start: p, translation: .zero, size: deck.size, safe: deck.safe) != .none else { return }
        axis = nil; lensFrom = p.x; applied = 0; finger = p
        deck.controls.detent()
        show(.lens)
    }
    /// A lens each 60 pt sideways: leftward the next, as film goes.
    private func lensMoved(_ p: CGPoint) {
        guard let from = lensFrom else { return }
        finger = p
        let n = Int((from - p.x) / BareGesture.stock)
        if n != applied { deck.stepLens(n - applied); applied = n }
        show(.lens)
    }
    private func lensEnded() { lensFrom = nil; fadeSoon() }

    private func togglePro() {
        deck.controls.press()
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) { deck.setPro(!deck.controls.isPro) }
        deck.controls.announce(deck.controls.isPro ? "Pro on." : "Pro off, automatic.")
    }

    private func nextKey() {
        let c = deck.controls
        c.light(ControlKey(rawValue: (c.dial.lit.rawValue + 1) % ControlKey.allCases.count) ?? .shutter)
    }

    /// In Pro, the lit key and its value in a glass chip at the top; a tap lights the next key, which a vertical drag then turns.
    private var proChip: some View {
        let face = deck.controls.keys[deck.controls.dial.lit.rawValue]
        return Button { deck.controls.press(); nextKey() } label: {
            HStack(spacing: 8) {
                Text("PRO").font(.system(.caption2, design: .rounded, weight: .heavy)).foregroundStyle(.orange)
                Text(face.name).font(.system(.caption, design: .rounded, weight: .bold)).opacity(0.75)
                Text(face.value).font(.system(.subheadline, design: .rounded, weight: .semibold)).monospacedDigit()
                Image(systemName: "chevron.right").font(.caption2.weight(.bold)).opacity(0.6)
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .glassEffect(.regular, in: .capsule)
        }
        .buttonStyle(.plain)
        .transition(.opacity)
    }

    // MARK: - Read-outs

    private func show(_ r: Readout) {
        fade += 1
        if readout != r { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) { readout = r } }
    }

    /// The read-out stays a second after the finger lifts, then fades; at once under Reduce Motion.
    private func fadeSoon() {
        fade += 1
        let this = fade
        Task {
            try? await Task.sleep(for: .seconds(1))
            guard this == fade else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.4)) { readout = nil }
        }
    }

    /// A lens of glass that rises above the thumb with the value; for film, a pane with the stock's name and one plain sentence.
    @ViewBuilder private func glass(_ r: Readout) -> some View {
        let c = deck.controls, size = deck.size
        switch r {
        case .exposure, .lens:
            let face = c.keys[c.dial.lit.rawValue]
            let (value, name): (String, String) = r == .lens ? (deck.lens?.label ?? "1×", deck.lens?.front == true ? "Front camera" : "Lens")
                : c.isPro ? (face.value, ControlStyle.fullName(face.name) + " · tap PRO for the next key") : (c.biasLabel, "Exposure")
            VStack(spacing: 4) {
                Text(value).font(.system(.largeTitle, design: .rounded, weight: .semibold)).monospacedDigit()
                Text(name).font(.system(.caption, design: .rounded, weight: .medium)).opacity(0.8).multilineTextAlignment(.center)
            }
            .lineLimit(2).minimumScaleFactor(0.5)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .foregroundStyle(.white)
            .padding(18)
            .frame(width: 164, height: 164)
            .glassEffect(.regular, in: .circle)
            .position(above(finger, side: 164, in: size))
            .allowsHitTesting(false)
        case .film(let i):
            let stock = FilmStock.all[i]
            VStack(alignment: .leading, spacing: 6) {
                Text(stock.family.rawValue).font(.system(.caption, design: .rounded, weight: .semibold)).opacity(0.75)
                Text(stock.name).font(.system(.title, design: .default, weight: .bold))
                Text(stock.character).font(.system(.subheadline)).opacity(0.86).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 4) {
                    ForEach(FilmStock.all.indices, id: \.self) { j in
                        Capsule().fill(.white.opacity(j == i ? 1 : 0.4)).frame(width: j == i ? 14 : 5, height: 5)
                    }
                }
                .padding(.top, 4)
            }
            .lineLimit(3).minimumScaleFactor(0.6)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .foregroundStyle(.white)
            .padding(18)
            .frame(width: min(300, size.width - 48), alignment: .leading)
            .glassEffect(.regular, in: .rect(cornerRadius: 26))
            .position(above(finger, side: 170, in: size))
            .allowsHitTesting(false)
        }
    }

    /// Where a read-out `side` across goes: above the finger, clear of it, kept on the screen.
    private func above(_ p: CGPoint, side: CGFloat, in size: CGSize) -> CGPoint {
        let half = side / 2, top = deck.safe.top + half + 8
        let x = min(max(p.x, half + 16), size.width - half - 16)
        let y = p.y - 70 - half < top ? p.y + 70 + half : p.y - 70 - half
        return CGPoint(x: x, y: min(max(y, top), size.height - half - 16))
    }

    // MARK: - VoiceOver

    private var spokenValue: String {
        let c = deck.controls, face = c.keys[c.dial.lit.rawValue]
        let light = c.isPro ? "Pro on, " + ControlStyle.fullName(face.name) + " " + face.value : "Exposure " + c.biasLabel
        return [c.lensIsRefusing, deck.film.name, deck.lens?.spoken, light].compactMap { $0 }.joined(separator: ", ")
    }

    private func act(_ a: Action) {
        let c = deck.controls
        let say = { c.announce(c.isPro ? ControlStyle.fullName(c.keys[c.dial.lit.rawValue].name) + " " + c.keys[c.dial.lit.rawValue].value
                                       : c.biasLabel) }
        switch a {
        case .takePhoto:
            if let why = c.lensIsRefusing { c.announce(why) }
            c.lensRested(); c.lensLifted(fired: true)
        case .brighter: if c.isPro { c.step(1) } else { c.nudgeBias(1) }; say()
        case .darker: if c.isPro { c.step(-1) } else { c.nudgeBias(-1) }; say()
        case .nextFilm: deck.stepFilm(1)
        case .previousFilm: deck.stepFilm(-1)
        case .nextLens: deck.stepLens(1)
        case .pro: togglePro()
        case .gallery: deck.openGallery()
        case .settings: deck.openSettings()
        case .allFilms: deck.openFilmSheet()
        case .nextKey: nextKey(); say()
        }
    }

    // MARK: - The bar

    /// A column of glass keys on the hand's side, from a tap on the frame count: every job without a gesture. It goes 4 s after the
    /// last touch.
    private var bar: some View {
        let rects = BareBar.resolve(size: deck.size, safe: deck.safe, hand: deck.hand)
        let panel = rects.reduce(rects[0]) { $0.union($1) }.insetBy(dx: -6, dy: -6)
        return ZStack(alignment: .topLeading) {
            Color.clear.glassEffect(.regular, in: .rect(cornerRadius: 28)).place(panel).accessibilityHidden(true)
            ForEach(Array(zip(BareBar.items, rects)), id: \.0) { item, rect in
                Button {
                    deck.controls.press(); act(item); showBar()
                    if item == .brighter || item == .darker {   // the value rises in its glass, mid-screen, as under a finger
                        finger = CGPoint(x: deck.size.width / 2, y: deck.size.height / 2 + 152); show(.exposure); fadeSoon()
                    }
                } label: { barFace(item) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item == .pro ? "Pro controls" : item.rawValue)
                    .accessibilityValue(item == .pro ? (deck.controls.isPro ? "on" : "off, automatic") : "")
                    .accessibilityShowsLargeContentViewer { Text(item.rawValue) }
                    .place(rect)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func barFace(_ a: Action) -> some View {
        Group {
            if a == .pro {
                Text(deck.controls.isPro ? "PRO" : "AUTO").font(.system(size: 10, weight: .heavy, design: .rounded))
                    .foregroundStyle(deck.controls.isPro ? .orange : .white)
            } else {
                Image(systemName: BareBar.symbol(a)).font(.system(size: 18, weight: .semibold))
            }
        }
        .foregroundStyle(.white)
        .frame(width: BareBar.side, height: BareBar.side)
        .contentShape(.circle)
    }

    /// Where the bar just was: a tap there brings it back instead of focusing.
    private var barCatch: some View {
        let rects = BareBar.resolve(size: deck.size, safe: deck.safe, hand: deck.hand)
        return Color.clear.contentShape(.rect).onTapGesture { showBar() }.accessibilityHidden(true)
            .place(rects.reduce(rects[0]) { $0.union($1) }.insetBy(dx: -6, dy: -6))
    }

    private func showBar() {
        barTouch += 1
        let this = barTouch
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { barShown = true }
        Task {
            try? await Task.sleep(for: .seconds(BareBar.seconds))
            guard this == barTouch else { return }
            barGone = true
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) { barShown = false }
            try? await Task.sleep(for: .seconds(BareBar.grace))
            if this == barTouch { barGone = false }
        }
    }
}

/// Where Bare's bar of controls goes: one column of 44 pt keys on the hand's side, its foot just above the shutter band, so it is
/// clear of the picture's centre and of the band. The left hand mirrors it.
enum BareBar {
    static let items: [BareScreen.Action] = [.settings, .pro, .brighter, .darker, .nextFilm, .previousFilm, .nextLens, .allFilms, .gallery]
    static let side: CGFloat = 44, gap: CGFloat = 6, margin: CGFloat = 14
    static let seconds = 4.0             // hidden this long after the last touch
    static let grace = 1.5               // and its place still answers a tap

    static func resolve(size: CGSize, safe: Insets, hand: Hand) -> [CGRect] {
        let foot = BareGesture.bandTop(size: size, safe: safe) - margin
        let x = hand == .right ? size.width - safe.right - margin - side : safe.left + margin
        let n = CGFloat(items.count)
        let top = foot - n * side - (n - 1) * gap
        return items.indices.map { CGRect(x: x, y: top + CGFloat($0) * (side + gap), width: side, height: side) }
    }

    static func symbol(_ a: BareScreen.Action) -> String {
        switch a {
        case .settings: "gearshape"
        case .brighter: "sun.max"
        case .darker: "sun.min"
        case .nextFilm: "forward.frame"
        case .previousFilm: "backward.frame"
        case .nextLens: "arrow.triangle.2.circlepath.camera"
        case .allFilms: "film.stack"
        case .gallery: "photo.on.rectangle"
        default: "circle"
        }
    }
}

/// Bare's word at the top, in Classic's words: why the shutter refuses, a notice, a toast, or the lock while the band is held. A
/// capsule of glass; a refusal carries a red dot.
private struct BareWords: View {
    let controls: ControlsModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let c = controls
        let said: (text: String, refused: Bool)? = if let why = c.lensIsRefusing ?? c.refusal { (why, true) }
            else if let notice = c.notice { (notice, false) }
            else if let toast = c.toast { (toast, false) }
            else if c.isLocked { ("AE · AF LOCK", false) }
            else { nil }
        ZStack(alignment: .top) {
            if let said {
                HStack(spacing: 8) {
                    if said.refused { Circle().fill(Color(hex: 0xFF5A4D)).frame(width: 8, height: 8) }
                    Text(said.text).font(.system(.footnote, design: .rounded, weight: .semibold))
                        .lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.leading)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .glassEffect(.regular, in: .capsule)
                .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: said?.text)
        .allowsHitTesting(false)
        .accessibilityHidden(true)   // each is announced where it is raised, or read in the viewfinder's value
    }
}

/// A long press that then follows the finger: reports where it is as it begins, as it moves, and when it ends.
private struct BareLongPress: UIGestureRecognizerRepresentable {
    let began: (CGPoint) -> Void, moved: (CGPoint) -> Void, ended: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let g = UILongPressGestureRecognizer()
        g.minimumPressDuration = 0.45
        g.allowableMovement = BareGesture.slop
        return g
    }

    func handleUIGestureRecognizerAction(_ g: UILongPressGestureRecognizer, context: Context) {
        switch g.state {
        case .began: began(context.converter.localLocation)
        case .changed: moved(context.converter.localLocation)
        case .ended, .cancelled, .failed: ended()
        default: break
        }
    }
}

/// Two fingers anywhere: a tap.
private struct BareTwoFingerTap: UIGestureRecognizerRepresentable {
    let action: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
        let g = UITapGestureRecognizer()
        g.numberOfTouchesRequired = 2
        return g
    }

    func handleUIGestureRecognizerAction(_ g: UITapGestureRecognizer, context: Context) { if g.state == .ended { action() } }
}

/// Two fingers anywhere: a swipe down.
private struct BareTwoFingerSwipe: UIGestureRecognizerRepresentable {
    let action: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UISwipeGestureRecognizer {
        let g = UISwipeGestureRecognizer()
        g.direction = .down
        g.numberOfTouchesRequired = 2
        return g
    }

    func handleUIGestureRecognizerAction(_ g: UISwipeGestureRecognizer, context: Context) { if g.state == .ended { action() } }
}
