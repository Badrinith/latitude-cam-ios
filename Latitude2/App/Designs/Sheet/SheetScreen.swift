import LatitudeKit
import SwiftUI

/// Sheet, "the roll is the camera": the picture is the head of the roll, and under it the strip of the frames just made ends in the
/// next empty frame, which is the shutter. The settings are printed under the picture the way a lab prints them; touching one turns
/// the strip into its ruler. Each shot advances the strip one frame with a short ratchet.
struct SheetScreen: View {
    let deck: CameraDeck
    @State private var ruling: Ruled?
    @State private var recent: [Shot] = []     // the last three shots made on this roll while Sheet was up, oldest first
    @State private var slide: CGFloat = 0      // the strip's offset while it advances
    @State private var ratchet: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What the ruler sets: exposure compensation in auto, a key in Pro.
    enum Ruled: Equatable { case bias, key(ControlKey) }
    struct Shot { let frame: Int; let preview: CaptureModel.Preview }

    var body: some View {
        let l = SheetLayout.resolve(size: deck.size, safe: deck.safe, hand: deck.hand, rulerOpen: ruling != nil)
        let c = deck.controls
        ZStack(alignment: .topLeading) {
            // A tap outside the ruler closes it and still does what it touched: the ground, the picture (which focuses too) and
            // every key close it on the way.
            Sheet.ground.frame(width: deck.size.width, height: deck.size.height)
                .contentShape(.rect).onTapGesture { close() }
                .accessibilityHidden(true)
            deck.picture
                .frame(width: l.picture.width, height: l.picture.height)
                .clipShape(.rect(cornerRadius: 24))
                .simultaneousGesture(TapGesture().onEnded { close() })
                .overlay(RoundedRectangle(cornerRadius: 24).stroke(.white.opacity(0.14), lineWidth: 1).allowsHitTesting(false))
                .offset(x: l.picture.minX, y: l.picture.minY)
            key(l.settings, label: "Settings", action: deck.openSettings) {
                Image(systemName: "gearshape.fill").font(.system(size: 18, weight: .semibold))
            }
            header.place(l.header)
            if c.isPro {
                key(l.reset, label: ControlsModel.resetSentence, clicks: false, action: { c.resetToAutomatic() }) {   // plays its own click
                    Image(systemName: "arrow.counterclockwise").font(.system(size: 17, weight: .semibold))
                }
                .accessibilityHint("Sets every key back to automatic.")
            }
            key(l.gallery, label: "Photos", action: deck.openGallery) {
                Image(systemName: "photo.on.rectangle").font(.system(size: 17, weight: .semibold))
            }
            SheetSlip(controls: c).place(CGRect(x: l.picture.minX + 12, y: l.picture.minY + 12, width: l.picture.width - 24, height: 64))
            Leaf { readout.place(l.readout) }
            lensKey.place(l.lens)
            proKey.place(l.pro)
            if let ruling {
                Leaf { ruler(ruling).place(l.ruler) }.transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                autoKey.place(l.auto)
            } else {
                // Under the frames: a pull down from anywhere on the strip, gaps and an empty roll too.
                Sheet.ground.contentShape(.rect).gesture(pull).place(l.strip).accessibilityHidden(true)
                strip(l).transition(.opacity)
            }
            SheetShutter(controls: c, frame: next, big: ruling == nil).place(l.shutter)   // no part in the strip's pull: only the shutter's own press
        }
        .foregroundStyle(Sheet.paper)
        .frame(width: deck.size.width, height: deck.size.height, alignment: .topLeading)
        .onChange(of: c.isPro) { _, pro in
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { ruling = Self.ruling(ruling, pro: pro) }
        }
        .onChange(of: c.apertureVaries) { _, varies in if !varies, ruling == .key(.aperture) { ruling = nil } }   // a fixed lens: no aperture ruler
        .onChange(of: deck.capture?.roll?.id) { recent = [] }
        .onChange(of: deck.capture?.quick?.id) {
            guard let cap = deck.capture, let shot = cap.quick, shot.roll == cap.roll?.id else { return }
            recent = Array((recent.filter { $0.frame != cap.frame } + [Shot(frame: cap.frame, preview: shot)]).suffix(3))
        }
        .onChange(of: deck.capture?.frame) { was, now in
            if Self.advances(from: was, to: now) { advance(by: l.frames[0].width + SheetLayout.gap) }
        }
    }

    /// What the ruler rules once Pro flips: a key's ruler falls back to exposure compensation when Pro goes off (no stale key);
    /// the compensation ruler closes when Pro comes on, where the settings line no longer prints it.
    static func ruling(_ r: Ruled?, pro: Bool) -> Ruled? {
        switch r {
        case .key: pro ? r : .bias
        case .bias: pro ? nil : .bias
        case nil: nil
        }
    }

    /// The strip advances only when the roll moves on by one frame: not when a roll is counted or started, nor on a jump. A refused
    /// shot leaves the frame as it was, so nothing changes and this is not asked.
    static func advances(from was: Int?, to now: Int?) -> Bool {
        guard let was, let now else { return false }
        return now == was + 1
    }

    /// A pull down the strip that opens the gallery: more than 60 pt, more down than sideways.
    static func pullsToGallery(_ t: CGSize) -> Bool { t.height > 60 && abs(t.width) < t.height }

    private var pull: some Gesture {
        DragGesture(minimumDistance: 20).onEnded { g in if Self.pullsToGallery(g.translation) { deck.openGallery() } }
    }

    /// The next empty frame's number.
    private var next: Int { (deck.capture?.frame ?? 0) + 1 }

    private func close() { withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { ruling = nil } }
    private func open(_ r: Ruled) { withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { ruling = ruling == r ? nil : r } }

    /// The strip moves on one frame: the new frame comes out from under the shutter with four quick ticks, a ratchet. One short task,
    /// no timer; the ticks honour the haptics setting, and with Reduce Motion the strip just jumps.
    private func advance(by pitch: CGFloat) {
        if !reduceMotion { slide = deck.hand == .right ? pitch : -pitch }
        let c = deck.controls
        ratchet?.cancel()
        ratchet = Task {
            for i in 0..<4 {
                if i > 0 { try? await Task.sleep(for: .milliseconds(40)) }
                guard !Task.isCancelled else { return }
                c.detent()
                if i == 0, !reduceMotion { withAnimation(.easeOut(duration: 0.14)) { slide = 0 } }
            }
        }
    }

    // MARK: - The header

    /// The roll's line: the film loaded and the next frame. A tap opens the film sheet, whose rules for a roll under way apply.
    private var header: some View {
        let cap = deck.capture
        let number = cap?.roll?.frameLabel(next) ?? String(format: "%02d", next)
        return Button { close(); deck.openFilmSheet() } label: {
            HStack {
                Text("ROLL · " + deck.film.name.uppercased()).lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 8)
                if cap != nil { Text(number + " ▸").monospacedDigit() }
            }
            .font(.system(size: 13, weight: .semibold, design: .monospaced)).tracking(1.2)
            .foregroundStyle(Sheet.accent)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
            .dynamicTypeSize(...DynamicTypeSize.large)
        }
        .buttonStyle(SheetPress { deck.controls.press() })
        .accessibilityLabel("Film")
        .accessibilityValue(deck.film.name + (cap == nil ? "" : ", next frame \(next)" + (cap?.roll?.length.map { " of \($0)" } ?? "")))
        .accessibilityHint("Opens the film sheet. Swipe up or down to change film.")
        .accessibilityAdjustableAction { direction in
            switch direction { case .increment: deck.stepFilm(1); case .decrement: deck.stepFilm(-1); @unknown default: break }
        }
        .accessibilityShowsLargeContentViewer { Text(deck.film.name) }
    }

    // MARK: - Keys

    private func key<Label: View>(_ rect: CGRect, label: String, clicks: Bool = true, action: @escaping () -> Void,
                                  @ViewBuilder content: () -> Label) -> some View {
        Button { close(); action() } label: { content().frame(maxWidth: .infinity, maxHeight: .infinity).background(Sheet.glass, in: .capsule) }
            .buttonStyle(SheetPress { if clicks { deck.controls.press() } })
            .accessibilityLabel(label)
            .accessibilityShowsLargeContentViewer { Text(label) }
            .place(rect)
    }

    /// The lens in use, printed last on the settings line; a tap turns to the next, round every lens and the front camera.
    private var lensKey: some View {
        Button { close(); deck.stepLens(1) } label: {
            Group {
                if deck.lens?.front == true { Image(systemName: "arrow.triangle.2.circlepath.camera").font(.system(size: 16, weight: .semibold)) }
                else { Text(deck.lens?.label ?? "1×").font(.system(size: 14, weight: .semibold, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.6) }
            }
            .foregroundStyle(Sheet.paper)
            .dynamicTypeSize(...DynamicTypeSize.large)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Sheet.paper.opacity(0.25), lineWidth: 1))
            .contentShape(.rect)
        }
        .buttonStyle(SheetPress { deck.controls.press() })
        .accessibilityLabel("Lens")
        .accessibilityValue(deck.lens?.spoken ?? "")
        .accessibilityHint("Turns to the next lens. Swipe up or down for every lens, the front camera too.")
        .accessibilityAdjustableAction { direction in
            switch direction { case .increment: deck.stepLens(1); case .decrement: deck.stepLens(-1); @unknown default: break }
        }
        .accessibilityShowsLargeContentViewer { Text(deck.lens?.spoken ?? "Lens") }
    }

    /// Auto or Pro: a small key at the end of the settings line.
    private var proKey: some View {
        let pro = deck.controls.isPro
        return Button { deck.setPro(!pro) } label: {
            Text(pro ? "PRO" : "AUTO")
                .font(.system(size: 11, weight: .bold, design: .monospaced)).tracking(0.8)
                .foregroundStyle(pro ? Sheet.ground : Sheet.accent)
                .lineLimit(1).minimumScaleFactor(0.7)
                .dynamicTypeSize(...DynamicTypeSize.large)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(pro ? AnyShapeStyle(Sheet.accent) : AnyShapeStyle(Sheet.glass), in: .rect(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Sheet.accent.opacity(0.6), lineWidth: 1))
        }
        .buttonStyle(SheetPress { deck.controls.press() })
        .accessibilityLabel("Pro controls")
        .accessibilityValue(pro ? "on" : "off, automatic")
        .accessibilityHint("Shows the manual settings under the frame. Off, the camera sets exposure, focus and white balance itself.")
        .accessibilityShowsLargeContentViewer { Text(pro ? "PRO" : "AUTO") }
    }

    /// TAP FOR AUTO, above the shrunk shutter while the ruler is out: every setting back to automatic.
    private var autoKey: some View {
        Button { deck.controls.resetToAutomatic() } label: {
            Text("TAP FOR AUTO")
                .font(.system(size: 10, weight: .bold, design: .monospaced)).tracking(0.6)
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.6)
                .foregroundStyle(Sheet.accent)
                .dynamicTypeSize(...DynamicTypeSize.large)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Sheet.glass, in: .rect(cornerRadius: 12))
        }
        .buttonStyle(SheetPress())   // the reset clicks itself
        .accessibilityLabel("Reset to automatic")
        .accessibilityShowsLargeContentViewer { Text("Tap for auto") }
    }

    // MARK: - The settings line

    /// Pro's settings line, in print order; aperture only where the lens's varies (`ControlsModel.proKeys`).
    static let proKeys: [ControlKey] = [.shutter, .aperture, .iso, .whiteBalance, .focus]

    /// One printed setting: what it reads, what it is called aloud, what its ruler sets and how it steps.
    private struct Entry: Identifiable {
        let id: String, printed: String, spoken: String, spokenValue: String, set: Bool, ruled: Ruled, step: (Int) -> Void
    }

    /// Auto prints shutter, ISO and exposure compensation, and every one of them rules the compensation. Pro prints shutter, aperture
    /// (where the lens's varies), ISO, white balance and focus, each ruling its own key.
    private var entries: [Entry] {
        let c = deck.controls
        func face(_ k: ControlKey) -> KeyFace { c.keys[k.rawValue] }
        func keyed(_ k: ControlKey) -> Entry {
            let f = face(k)
            return Entry(id: f.name, printed: LoadedScreen.printed(f), spoken: ControlStyle.fullName(f.name), spokenValue: LoadedScreen.spoken(f),
                         set: f.mark == .none || f.mark == .card, ruled: .key(k)) { by in if c.dial.lit != k { c.light(k) }; c.step(by) }
        }
        if c.isPro { return c.proKeys(Self.proKeys).map(keyed) }
        let bias: (Int) -> Void = { c.nudgeBias($0) }
        return [ControlKey.shutter, .iso].map { k in
            let f = face(k)
            return Entry(id: f.name, printed: LoadedScreen.printed(f), spoken: ControlStyle.fullName(f.name), spokenValue: LoadedScreen.spoken(f),
                         set: false, ruled: .bias, step: bias)
        } + [Entry(id: "EV", printed: c.bias == 0 ? "±0" : c.biasLabel.replacingOccurrences(of: " EV", with: ""), spoken: "Exposure compensation",
                   spokenValue: c.biasLabel, set: c.bias != 0, ruled: .bias, step: bias)]
    }

    private var readout: some View {
        let pro = deck.controls.isPro
        return HStack(spacing: 2) {
            ForEach(entries) { e in
                let on = ruling == e.ruled && (pro || e.id == "EV")
                Button {
                    if case .key(let k) = e.ruled, deck.controls.dial.lit != k { deck.controls.light(k) }
                    deck.controls.press()
                    open(e.ruled)
                } label: {
                    Text(e.printed)
                        .lineLimit(1).minimumScaleFactor(0.55)
                        .foregroundStyle(on ? Sheet.ground : (e.set ? Sheet.accent : Sheet.paper))
                        .padding(.horizontal, 6).padding(.vertical, 6)
                        .background(on ? Sheet.accent : .clear, in: .rect(cornerRadius: 8))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(e.spoken)
                .accessibilityValue(e.spokenValue)
                .accessibilityHint(pro || e.id == "EV" ? "Swipe up or down to change it. Double-tap for its ruler."
                                   : "Set by the camera. Swipe up or down to change exposure compensation. Double-tap for its ruler.")
                .accessibilityAdjustableAction { direction in
                    switch direction { case .increment: e.step(1); case .decrement: e.step(-1); @unknown default: break }
                }
                .accessibilityShowsLargeContentViewer { Text(e.spoken + " " + e.printed) }
            }
        }
        .font(.system(size: 14, weight: .semibold, design: .monospaced)).monospacedDigit()
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityElement(children: .contain)
    }

    /// The ruler for what is ruled: auto steps exposure compensation a third at a time, Pro the lit key a stop of its ladder.
    private func ruler(_ r: Ruled) -> some View {
        let c = deck.controls
        return switch r {
        case .bias: SheetRuler(value: c.biasLabel, spoken: "Exposure compensation", spokenValue: c.biasLabel, close: close) { c.nudgeBias($0) }
        case .key(let k):
            SheetRuler(value: LoadedScreen.printed(c.keys[k.rawValue]), spoken: ControlStyle.fullName(c.keys[k.rawValue].name),
                       spokenValue: LoadedScreen.spoken(c.keys[k.rawValue]), close: close) { by in if c.dial.lit != k { c.light(k) }; c.step(by) }
        }
    }

    // MARK: - The strip

    /// The last three frames before the empty one: a shot made while Sheet was up shows its picture, an older one a numbered blank.
    /// A tap opens it (or the gallery); a pull down on the strip opens the gallery.
    private func strip(_ l: SheetLayout) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(l.frames.enumerated()), id: \.offset) { i, rect in
                let number = next - 1 - i
                if number >= 1 { frame(number).place(rect).opacity(1 - Double(i) * 0.15) }
            }
        }
        .offset(x: slide)
        .simultaneousGesture(pull)
    }

    private func frame(_ number: Int) -> some View {
        let shot = recent.first { $0.frame == number }?.preview
        return Button { if let shot { deck.openShot(shot) } else { deck.openGallery() } } label: {
            VStack(spacing: 6) {
                Group {
                    if let shot { Image(decorative: shot.image, scale: 1).resizable().interpolation(.medium).scaledToFill() }
                    else { Sheet.blank }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
                .clipShape(.rect(cornerRadius: 12))
                Text(String(format: "%02d", number))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced)).monospacedDigit()
                    .foregroundStyle(Sheet.accent.opacity(0.8))
                    .dynamicTypeSize(...DynamicTypeSize.large)
            }
            .background(Sheet.ground)
        }
        .buttonStyle(SheetPress())
        .accessibilityLabel("Frame \(number)")
        .accessibilityHint(shot == nil ? "Opens the gallery." : "Opens it in the gallery.")
    }
}

/// Sheet's colours: near-black, off-white and the orange of the roll's edge print.
enum Sheet {
    static let ground = Color(hex: 0x0D0B09), paper = Color(hex: 0xF3F1EC), accent = Color(hex: 0xFF7A45)
    static let glass = Color.black.opacity(0.5)
    static let blank = LinearGradient(colors: [Color(hex: 0x221C17), Color(hex: 0x15110E)], startPoint: .top, endPoint: .bottom)
}

/// A plain press: dims a little, `onPress` as the finger lands.
private struct SheetPress: ButtonStyle {
    var onPress: () -> Void = {}
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .onChange(of: configuration.isPressed) { _, now in if now { onPress() } }
    }
}

/// The next empty frame on the roll, which is the shutter: a dashed frame round a white disc, its number under it. While a ruler is
/// out it shrinks to the disc at the ruler's end. Pressed it rests the lens (locking exposure and focus); lifted inside, it fires.
/// Its own view, so the refusal it reads (it changes with every exposure reading) redraws only the shutter.
private struct SheetShutter: View {
    let controls: ControlsModel
    let frame: Int
    let big: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let c = controls, down = c.isLocked
        return ZStack {
            if big {
                RoundedRectangle(cornerRadius: 12).fill(Sheet.ground)
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Sheet.accent.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                    .padding(.bottom, 17)
                Text(String(format: "%02d", frame))
                    .font(.system(size: 11, weight: .bold, design: .monospaced)).monospacedDigit()
                    .foregroundStyle(Sheet.accent)
                    .dynamicTypeSize(...DynamicTypeSize.large)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
            Circle().fill(.white)
                .shadow(color: .white.opacity(0.25), radius: 12)
                .overlay(Circle().inset(by: -6).stroke(.white, lineWidth: 2))
                .padding(big ? 14 : 8)
                .frame(maxWidth: 78, maxHeight: 78)
                .padding(.bottom, big ? 17 : 0)
                .scaleEffect(down ? 0.9 : 1)
        }
        .animation(reduceMotion ? nil : .spring(response: 0.18, dampingFraction: 0.6), value: down)
        .contentShape(.rect)
        .designShutter(c)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Shutter")
        .accessibilityValue(c.lensIsRefusing ?? (down ? "Exposure and focus locked." : "Frame \(frame)"))
        .accessibilityHint("Press to take the picture.")
        .accessibilityAction {
            if let why = c.lensIsRefusing { c.announce(why) }   // said first, as Loaded's shutter does
            c.lensRested(); c.lensLifted(fired: true)
        }
    }
}

/// The strip turned ruler: ticks along it under a fixed orange needle, the value large in the middle. A drag steps once every 24 pt
/// (left for more, as the ticks move under the needle); a tap on either half steps once; VoiceOver adjusts it. Strata's sheets use it in
/// their own colours.
struct SheetRuler: View {
    let value: String
    let spoken: String, spokenValue: String
    let close: () -> Void
    var ink = Sheet.accent, ground = Sheet.ground, shade = Color(hex: 0x1A1512)
    let step: (Int) -> Void
    @GestureState private var moved = 0
    private let pitch: CGFloat = 24

    var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(colors: [ground, shade, shade, ground], startPoint: .leading, endPoint: .trailing)
                Canvas { context, s in
                    let shift = (CGFloat(moved) * pitch).truncatingRemainder(dividingBy: pitch * 3)
                    var x = s.width / 2 - shift - pitch * 3 * ceil(s.width / (pitch * 6)) - pitch * 3
                    var i = 0
                    while x < s.width + pitch {
                        let major = i % 3 == 0
                        context.stroke(Path { p in p.move(to: CGPoint(x: x, y: major ? 10 : 14)); p.addLine(to: CGPoint(x: x, y: major ? 36 : 30)) },
                                       with: .color(Sheet.paper.opacity(major ? 0.8 : 0.4)), lineWidth: major ? 2 : 1.3)
                        x += pitch; i += 1
                    }
                    context.stroke(Path { p in p.move(to: CGPoint(x: s.width / 2, y: 4)); p.addLine(to: CGPoint(x: s.width / 2, y: 46)) },
                                   with: .color(ink), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                }
                Text(value)
                    .font(.system(size: 34, weight: .semibold, design: .monospaced)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.4)
                    .padding(.horizontal, 12).padding(.top, 40)
            }
            .clipShape(.rect(cornerRadius: 14))
            .dynamicTypeSize(...DynamicTypeSize.large)
            .contentShape(.rect)
            .onTapGesture { at in step(at.x < geo.size.width / 2 ? -1 : 1) }
            .gesture(DragGesture(minimumDistance: 6)
                .updating($moved) { g, applied, _ in
                    let now = Int(-g.translation.width / pitch)
                    if now != applied { step(now - applied); applied = now }
                })
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken + " ruler")
        .accessibilityValue(spokenValue)
        .accessibilityHint("Swipe up or down to change it.")
        .accessibilityAdjustableAction { direction in
            switch direction { case .increment: step(1); case .decrement: step(-1); @unknown default: break }
        }
        .accessibilityAction(.escape, close)
        .accessibilityShowsLargeContentViewer { Text(value) }
    }
}

/// Sheet's word over the picture, in Classic's words: why the shutter refuses, a notice, a toast, the lock while the shutter rests,
/// or the value while a key turns. Orange mono on near-black (Strata's: white on black); a refusal carries a red dot.
struct SheetSlip: View {
    let controls: ControlsModel
    var ink = Sheet.accent, ground = Sheet.ground
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let c = controls
        let said: (text: String, refused: Bool)? = if let why = c.lensIsRefusing ?? c.refusal { (why, true) }
            else if let notice = c.notice { (notice, false) }
            else if let toast = c.toast { (toast, false) }
            else if c.isLocked { ("AE · AF LOCK", false) }
            else if c.isTurning { (ScreenText.chip(c.keys[c.dial.lit.rawValue]), false) }
            else { nil }
        ZStack(alignment: .top) {
            if let said {
                HStack(spacing: 8) {
                    if said.refused { Circle().fill(Color(hex: 0xE5432E)).frame(width: 8, height: 8) }
                    Text(said.text).font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.leading)
                }
                .foregroundStyle(ink)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(ground.opacity(0.85), in: .rect(cornerRadius: 10))
                .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: said?.text)
        .allowsHitTesting(false)
        .accessibilityHidden(true)   // each is announced where it is raised, or read by the shutter
    }
}
