import LatitudeKit
import SwiftUI

/// Loaded, "the film body": the phone is the back of a loaded camera. A film-memo window with the stock in it, a mechanical frame
/// counter, the amber edge print along the film's rebate as the exposure readout, the negatives (gallery), the shutter release and a
/// wind lever under the thumb. Tapping a value on the edge print pulls a strip of film up into the picture to set it.
struct LoadedScreen: View {
    let deck: CameraDeck
    @State private var ruling: Ruled?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What the ruler sets: exposure compensation in auto, a key in Pro.
    enum Ruled: Equatable { case bias, key(ControlKey) }

    var body: some View {
        let l = LoadedLayout.resolve(size: deck.size, safe: deck.safe, hand: deck.hand)
        let c = deck.controls
        ZStack(alignment: .topLeading) {
            leather(l)
            finder(l)
            key(l.settings, label: "Settings", action: deck.openSettings) {
                Image(systemName: "gearshape.fill").font(.system(size: 19, weight: .semibold))
            }
            proSwitch.place(l.proSwitch)
            if c.isPro {
                key(l.reset, label: ControlsModel.resetSentence, clicks: false, action: { c.resetToAutomatic() }) {   // the reset plays its own click
                    Image(systemName: "arrow.counterclockwise").font(.system(size: 19, weight: .semibold))
                }
                .accessibilityHint("Sets every key back to automatic.")
            }
            lensKey.place(l.lens)
            memo.place(l.memo)
            counter.place(l.counter)
            Leaf {
                ZStack(alignment: .topLeading) {
                    edgePrint.place(l.edgeLine)
                    if let ruling { ruler(ruling).place(l.ruler).transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)) }
                }
            }
            negatives.place(l.gallery)
            LoadedShutter(controls: c).place(l.shutter)
            if let winder = deck.winder { WindLever(winder: winder, controls: c, hand: deck.hand).place(l.lever) }
            LoadedSlip(controls: c).place(CGRect(x: l.picture.minX + 12, y: l.picture.minY + 12, width: l.picture.width - 24, height: 64))
        }
        .foregroundStyle(Loaded.cream)
        .frame(width: deck.size.width, height: deck.size.height, alignment: .topLeading)
        .onChange(of: c.apertureVaries) { _, varies in if !varies, ruling == .key(.aperture) { ruling = nil } }   // a fixed lens: no aperture ruler
        .onChange(of: c.isPro) { close() }
    }

    private func close() { withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { ruling = nil } }
    private func open(_ r: Ruled) { withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { ruling = ruling == r ? nil : r } }

    // MARK: - The body

    /// Black leatherette with a chrome edge where the back meets the finder.
    private func leather(_ l: LoadedLayout) -> some View {
        let seam = l.picture.maxY + 7
        return ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(hex: 0x1C1C1F), Color(hex: 0x0F0F11)], startPoint: .top, endPoint: .bottom)
            Canvas { context, s in
                var y: CGFloat = seam + 6
                while y < s.height {
                    var x: CGFloat = (Int(y) / 7).isMultiple(of: 2) ? 0 : 3.5
                    while x < s.width { context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 2.4, height: 2.4)), with: .color(.black.opacity(0.55))); x += 7 }
                    y += 7
                }
            }
            Loaded.chrome.frame(height: 4).offset(y: seam)
        }
        .frame(width: deck.size.width, height: deck.size.height)
        .accessibilityHidden(true)
    }

    private func finder(_ l: LoadedLayout) -> some View {
        let p = l.picture
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 28).fill(.black)
                .overlay(RoundedRectangle(cornerRadius: 28).stroke(Color(hex: 0x45464A), lineWidth: 2))
                .place(p.insetBy(dx: -5, dy: -5))
                .accessibilityHidden(true)
            deck.picture
                .frame(width: p.width, height: p.height)
                .clipShape(.rect(cornerRadius: 24))
                .offset(x: p.minX, y: p.minY)
        }
    }

    // MARK: - The top plate

    private func key<Label: View>(_ rect: CGRect, label: String, clicks: Bool = true, action: @escaping () -> Void,
                                  @ViewBuilder content: () -> Label) -> some View {
        Button(action: action) { content() }
            .buttonStyle(LoadedKey(shape: Circle()) { if clicks { deck.controls.press() } })
            .accessibilityLabel(label)
            .accessibilityShowsLargeContentViewer { Text(label) }
            .place(rect)
    }

    /// Auto or Pro: a slide switch on the top plate.
    private var proSwitch: some View {
        let pro = deck.controls.isPro
        return Button {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.2)) { deck.setPro(!pro) }
        } label: {
            ZStack(alignment: pro ? .trailing : .leading) {
                HStack { Text("AUTO"); Spacer(); Text("PRO") }
                    .font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(Color(hex: 0x8A877F))
                    .padding(.horizontal, 10)
                Text(pro ? "PRO" : "AUTO")
                    .font(.system(size: 12, weight: .heavy, design: .monospaced))
                    .foregroundStyle(Loaded.ink)
                    .frame(width: 50, height: 30)
                    .background(pro ? Loaded.amber : Loaded.cream, in: .capsule)
                    .padding(5)
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            .dynamicTypeSize(...DynamicTypeSize.large)
        }
        .buttonStyle(LoadedKey(shape: Capsule(), dark: true) { deck.controls.press() })
        .accessibilityLabel("Pro controls")
        .accessibilityValue(pro ? "on" : "off, automatic")
        .accessibilityHint("Puts the manual controls on the edge print. Off, the camera sets exposure, focus and white balance itself.")
        .accessibilityShowsLargeContentViewer { Text(pro ? "PRO" : "AUTO") }
    }

    /// The lens in use; a tap turns to the next, round every lens and the front camera.
    private var lensKey: some View {
        Button { deck.stepLens(1) } label: {
            Group {
                if deck.lens?.front == true { Image(systemName: "arrow.triangle.2.circlepath.camera").font(.system(size: 17, weight: .semibold)) }
                else { Text(deck.lens?.label ?? "1×").font(.system(size: 15, weight: .bold, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.6) }
            }
            .dynamicTypeSize(...DynamicTypeSize.large)
        }
        .buttonStyle(LoadedKey(shape: Capsule(), dark: true) { deck.controls.press() })
        .accessibilityLabel("Lens")
        .accessibilityValue(deck.lens?.spoken ?? "")
        .accessibilityHint("Turns to the next lens. Swipe up or down for every lens, the front camera too.")
        .accessibilityAdjustableAction { direction in
            switch direction { case .increment: deck.stepLens(1); case .decrement: deck.stepLens(-1); @unknown default: break }
        }
        .accessibilityShowsLargeContentViewer { Text(deck.lens?.spoken ?? "Lens") }
    }

    // MARK: - The camera back

    /// The film-memo window: the end of the loaded film's box, with its name and speed. A tap opens the film sheet; a swipe across
    /// steps to the film either side.
    private var memo: some View {
        let stock = deck.film
        let speed = FilmSheet.speed(stock)
        return Button { deck.openFilmSheet() } label: {
            HStack(spacing: 0) {
                Loaded.band(stock.family).frame(width: 12)
                VStack(alignment: .leading, spacing: 3) {
                    Text(stock.name).font(.system(size: 17, weight: .heavy)).foregroundStyle(Loaded.ink)
                    HStack(spacing: 6) {
                        if let speed {
                            Text(speed).font(.system(size: 9, weight: .bold, design: .monospaced)).tracking(1)
                                .foregroundStyle(Loaded.cream).padding(.horizontal, 5).padding(.vertical, 2)
                                .background(Loaded.ink, in: .rect(cornerRadius: 3))
                        }
                        Text(stock.family.rawValue).font(.system(size: 11, weight: .medium)).foregroundStyle(Color(hex: 0x5B5346))
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.6)
                .padding(.horizontal, 10)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Loaded.cream)
            .clipShape(.rect(cornerRadius: 7))
            .padding(6)
            .background(Color(hex: 0x050505), in: .rect(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color(hex: 0x45464A), lineWidth: 2))
            .overlay(LinearGradient(stops: [.init(color: .white.opacity(0.25), location: 0), .init(color: .clear, location: 0.35)],
                                    startPoint: .topLeading, endPoint: .bottomTrailing).clipShape(.rect(cornerRadius: 13)).allowsHitTesting(false))
            .dynamicTypeSize(...DynamicTypeSize.large)
        }
        .buttonStyle(.plain)
        .highPriorityGesture(DragGesture(minimumDistance: 24).onEnded { g in
            guard abs(g.translation.width) > 40, abs(g.translation.width) > abs(g.translation.height) else { return }
            deck.stepFilm(g.translation.width < 0 ? 1 : -1)
        })
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Film")
        .accessibilityValue(stock.name)
        .accessibilityHint("Opens the film sheet. Swipe up or down to change film.")
        .accessibilityAdjustableAction { direction in
            switch direction { case .increment: deck.stepFilm(1); case .decrement: deck.stepFilm(-1); @unknown default: break }
        }
        .accessibilityShowsLargeContentViewer { Text(stock.name) }
    }

    /// The frame counter: a chrome ring round a black dial, the numeral rolling on with each frame.
    private var counter: some View {
        let cap = deck.capture
        let frame = cap?.frame ?? 0, length = cap?.roll?.length
        return ZStack {
            Circle().fill(AngularGradient(colors: [Color(hex: 0x8B8D91), Color(hex: 0xEEF0F2), Color(hex: 0x6F7175), Color(hex: 0xDFE1E4),
                                                   Color(hex: 0x8B8D91)], center: .center))
            Circle().fill(RadialGradient(colors: [Color(hex: 0x232326), Color(hex: 0x070708)], center: UnitPoint(x: 0.5, y: 0.3),
                                         startRadius: 0, endRadius: 30))
                .padding(5)
            VStack(spacing: 0) {
                Text(String(format: "%02d", frame))
                    .font(.system(size: 22, weight: .bold, design: .monospaced)).monospacedDigit()
                    .contentTransition(reduceMotion ? .identity : .numericText(value: Double(frame)))
                    .animation(reduceMotion ? nil : .snappy, value: frame)
                Text(length.map { "OF \($0)" } ?? "EXP").font(.system(size: 7, weight: .semibold)).tracking(1).foregroundStyle(Color(hex: 0x8A877F))
            }
            .foregroundStyle(Color(hex: 0xF6F1E4))
            .dynamicTypeSize(...DynamicTypeSize.large)
            Triangle().fill(Color(hex: 0xE5432E)).frame(width: 8, height: 6).frame(maxHeight: .infinity, alignment: .top).padding(.top, 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Frame")
        .accessibilityValue(length.map { "\(frame) of \($0)" } ?? "\(frame)")
        .accessibilityShowsLargeContentViewer { Text(cap?.roll?.frameLabel(frame) ?? "\(frame)") }
    }

    /// The edge print: the frame, then the exposure in amber where the camera chose it and white where it was set. Auto prints
    /// exposure compensation; Pro prints each key. Tapping a value pulls up its ruler.
    private var edgePrint: some View {
        let c = deck.controls
        return HStack(spacing: 0) {
            Text("▸" + String(format: "%02d", deck.capture?.frame ?? 0))
                .frame(maxWidth: .infinity).accessibilityHidden(true)
            if c.isPro {
                ForEach(c.proKeys([.shutter, .aperture, .iso, .whiteBalance, .focus]), id: \.self) { k in   // aperture only where it varies
                    let face = c.keys[k.rawValue]
                    printed(Self.printed(face), set: face.mark == .none || face.mark == .card, ruled: .key(k),
                            spoken: ControlStyle.fullName(face.name), spokenValue: Self.spoken(face)) { by in if c.dial.lit != k { c.light(k) }; c.step(by) }
                }
            } else {
                Text(deck.film.name.uppercased()).frame(maxWidth: .infinity).opacity(0.55).accessibilityHidden(true)
                printed(c.biasLabel, set: c.bias != 0, ruled: .bias, spoken: "Exposure compensation", spokenValue: c.biasLabel) { c.nudgeBias($0) }
            }
        }
        .font(.system(size: 13, weight: .semibold, design: .monospaced))
        .lineLimit(1).minimumScaleFactor(0.55)
        .foregroundStyle(Loaded.amber)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: [Color(hex: 0x1C130A), Color(hex: 0x120C06)], startPoint: .top, endPoint: .bottom),
                    in: .rect(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: 0x3A2A17), lineWidth: 1))
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityElement(children: .contain)
    }

    /// One value on the edge print: a tap opens or closes its ruler; VoiceOver adjusts it in place.
    private func printed(_ value: String, set: Bool, ruled: Ruled, spoken: String, spokenValue: String,
                         step: @escaping (Int) -> Void) -> some View {
        let on = ruling == ruled
        return Button {
            if case .key(let k) = ruled, deck.controls.dial.lit != k { deck.controls.light(k) }
            deck.controls.press()
            open(ruled)
        } label: {
            Text(value)
                .foregroundStyle(on ? Loaded.ink : (set ? Color.white : Loaded.amber))
                .padding(.horizontal, 5).padding(.vertical, 4)
                .background(on ? Loaded.cream : .clear, in: .rect(cornerRadius: 5))
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken)
        .accessibilityValue(spokenValue)
        .accessibilityHint("Swipe up or down to change it. Double-tap for its film ruler.")
        .accessibilityAdjustableAction { direction in
            switch direction { case .increment: step(1); case .decrement: step(-1); @unknown default: break }
        }
        .accessibilityShowsLargeContentViewer { Text(spoken + " " + value) }
    }

    /// The film-strip ruler for what is ruled: auto steps exposure compensation, Pro the lit key.
    private func ruler(_ r: Ruled) -> some View {
        let c = deck.controls
        return switch r {
        case .bias: FilmRuler(value: c.biasLabel, spoken: "Exposure compensation", spokenValue: c.biasLabel, close: close) { c.nudgeBias($0) }
        case .key(let k):
            FilmRuler(value: Self.printed(c.keys[k.rawValue]), spoken: ControlStyle.fullName(c.keys[k.rawValue].name),
                      spokenValue: Self.spoken(c.keys[k.rawValue]), close: close) { by in if c.dial.lit != k { c.light(k) }; c.step(by) }
        }
    }

    /// A key's value as the edge print writes it.
    static func printed(_ face: KeyFace) -> String {
        switch face.name {
        case "ISO": "ISO " + face.value
        case "FOCUS": face.value == "AF" ? "AF" : "F" + face.value
        default: face.value
        }
    }

    static func spoken(_ face: KeyFace) -> String {
        [ControlStyle.spoken(face.value, focus: face.name == "FOCUS"), ControlStyle.spoken(face.mark)].compactMap { $0 }.joined(separator: ", ")
    }

    /// The negatives: a strip of film; the newest shot sits in its first frame while the quick preview is up, and a tap opens it.
    private var negatives: some View {
        let shot = deck.preview?.shot
        return Button {
            if let shot { deck.openShot(shot) } else { deck.openGallery() }
        } label: {
            HStack(spacing: 4) {
                Group {
                    if let shot { Image(decorative: shot.image, scale: 1).resizable().interpolation(.medium).scaledToFill() }
                    else { LinearGradient(colors: [Color(hex: 0x27455A), Color(hex: 0x7A4A2C), Color(hex: 0xC07A4A)], startPoint: .topLeading, endPoint: .bottomTrailing) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
                LinearGradient(colors: [Color(hex: 0x8A5A36), Color(hex: 0x2B3F52), Color(hex: 0x55301A)], startPoint: .topTrailing, endPoint: .bottomLeading)
            }
            .padding(.horizontal, 5).padding(.vertical, 12)
            .background(Color(hex: 0x3B1C0B))
            .overlay {
                Canvas { context, s in
                    var x: CGFloat = 5
                    while x < s.width - 5 {
                        context.fill(Path(CGRect(x: x, y: 4, width: 6, height: 4)), with: .color(Color(hex: 0x120703)))
                        context.fill(Path(CGRect(x: x, y: s.height - 8, width: 6, height: 4)), with: .color(Color(hex: 0x120703)))
                        x += 11
                    }
                }
                .allowsHitTesting(false)
            }
            .clipShape(.rect(cornerRadius: 5))
            .shadow(color: .black.opacity(0.6), radius: 6, y: 5)
        }
        .buttonStyle(PressDown { deck.controls.press() })
        .accessibilityLabel(shot == nil ? "Photos" : "Last photo")
        .accessibilityHint(shot == nil ? "Opens the gallery." : "Opens it in the gallery.")
        .accessibilityShowsLargeContentViewer { Text("Photos") }
    }
}

/// The shutter release: a knurled chrome collar round a silver button. Pressed it rests the lens (locking exposure and focus);
/// lifted inside, it fires. Unwound, it refuses.
/// Its own view, so the refusal it reads (it changes with every exposure reading) redraws only the shutter.
private struct LoadedShutter: View {
    let controls: ControlsModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let c = controls, down = c.isLocked
        return ZStack {
            Circle().fill(AngularGradient(colors: Array(repeating: [Color(hex: 0x6C6E72), Color(hex: 0xF0F1F3)], count: 30).flatMap { $0 },
                                          center: .center))
                .shadow(color: .black.opacity(0.7), radius: 10, y: 8)
            Circle().fill(RadialGradient(colors: [Color(hex: 0xFAFAFA), Color(hex: 0xB3B5B9), Color(hex: 0x6D6F74)],
                                         center: UnitPoint(x: 0.5, y: 0.28), startRadius: 0, endRadius: 40))
                .overlay(Circle().stroke(Color(hex: 0x2D2E31), lineWidth: 2))
                .padding(8)
                .scaleEffect(down ? 0.94 : 1)
            Circle().fill(RadialGradient(colors: [Color(hex: 0x17171A), Color(hex: 0x55575B)], center: .center, startRadius: 0, endRadius: 14))
                .frame(width: 26, height: 26)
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

/// Loaded's colours and materials.
enum Loaded {
    static let amber = Color(hex: 0xF5B83D), cream = Color(hex: 0xF4ECD8), ink = Color(hex: 0x191613)
    static let chrome = LinearGradient(colors: [Color(hex: 0x77797E), Color(hex: 0xE4E6E9), Color(hex: 0x55575B)], startPoint: .top, endPoint: .bottom)

    /// The coloured band at the end of a film box, by family.
    static func band(_ family: FilmFamily) -> Color {
        switch family {
        case .negative: amber
        case .cinema: Color(hex: 0x3D3A8C)
        case .slide: Color(hex: 0x1F8F8C)
        case .blackAndWhite: Color(hex: 0x22232A)
        case .instant: Color(hex: 0xC7412F)
        }
    }
}

/// A chrome key on the top plate (or a dark one), which sinks a little while pressed; `onPress` fires as the finger lands.
private struct LoadedKey<S: Shape>: ButtonStyle {
    let shape: S
    var dark = false
    var onPress: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed
        configuration.label
            .foregroundStyle(dark ? Loaded.cream : Loaded.ink)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if dark {
                    shape.fill(LinearGradient(colors: [Color(hex: 0x333437), Color(hex: 0x0C0C0D)], startPoint: .top, endPoint: .bottom))
                        .overlay(shape.stroke(.white.opacity(0.18), lineWidth: 1))
                } else {
                    shape.fill(RadialGradient(colors: [Color(hex: 0xF4F5F6), Color(hex: 0x8B8D91)], center: UnitPoint(x: 0.5, y: 0.3),
                                              startRadius: 0, endRadius: 30))
                        .overlay(shape.stroke(Color(hex: 0x55575B), lineWidth: 2))
                }
            }
            .shadow(color: .black.opacity(down ? 0.3 : 0.6), radius: down ? 2 : 6, y: down ? 1 : 4)
            .scaleEffect(down ? 0.95 : 1)
            .contentShape(.rect)
            .animation(reduceMotion ? nil : .spring(response: 0.18, dampingFraction: 0.6), value: down)
            .onChange(of: down) { _, now in if now { onPress() } }
    }
}

/// A plain press: dims a little, `onPress` as the finger lands.
private struct PressDown: ButtonStyle {
    var onPress: () -> Void
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(.rect)
            .onChange(of: configuration.isPressed) { _, now in if now { onPress() } }
    }
}

private struct Triangle: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY)) }
    }
}

/// The wind lever: a chrome arm on a pivot under the thumb. A stroke along its arc winds the film on, a ratchet tick each fifth of the
/// way; it springs back when let go. Wound, it will not move and the end stop is felt. VoiceOver has a "Wind on" action.
private struct WindLever: View {
    let winder: Winder
    let controls: ControlsModel
    let hand: Hand
    @State private var progress = 0.0
    @State private var ticks = 0
    @State private var stroke: Bool?      // this touch winds (true) or met a wound lever (false); nil between touches
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let sweep = Double.pi / 2   // the whole stroke, 90°
    private static let rest = Double.pi * 5 / 6   // the arm at rest points down and in, 150° (y down), for the right hand

    var body: some View {
        GeometryReader { geo in
            let pivot = CGPoint(x: hand == .right ? geo.size.width - 26 : 26, y: geo.size.height / 2)
            Canvas { context, s in
                let base = hand == .right ? Self.rest : Double.pi - Self.rest
                let angle = base + (hand == .right ? 1 : -1) * progress * Self.sweep
                var arm = context
                arm.translateBy(x: pivot.x, y: pivot.y)
                arm.rotate(by: .radians(angle))
                arm.fill(Path(roundedRect: CGRect(x: 0, y: -8, width: 62, height: 16), cornerRadius: 8),
                         with: .linearGradient(Gradient(colors: [Color(hex: 0xF1F2F4), Color(hex: 0x9A9CA0)]),
                                               startPoint: CGPoint(x: 0, y: -8), endPoint: CGPoint(x: 0, y: 8)))
                arm.fill(Path(roundedRect: CGRect(x: 38, y: -11, width: 30, height: 22), cornerRadius: 10),
                         with: .linearGradient(Gradient(colors: [Color(hex: 0x333437), Color(hex: 0x0C0C0D)]),
                                               startPoint: CGPoint(x: 0, y: -11), endPoint: CGPoint(x: 0, y: 11)))
                let knob = CGRect(x: pivot.x - 20, y: pivot.y - 20, width: 40, height: 40)
                context.fill(Path(ellipseIn: knob), with: .radialGradient(Gradient(colors: [Color(hex: 0xF4F5F6), Color(hex: 0x8B8D91)]),
                                                                       center: CGPoint(x: pivot.x, y: pivot.y - 8), startRadius: 0, endRadius: 22))
                context.stroke(Path(ellipseIn: knob.insetBy(dx: 4, dy: 4)), with: .color(Color(hex: 0x55575B)), lineWidth: 2)
            }
            .overlay(alignment: hand == .right ? .bottomTrailing : .bottomLeading) {
                if !winder.wound {
                    Text("WIND").font(.system(size: 9, weight: .heavy, design: .monospaced)).tracking(1.2)
                        .foregroundStyle(Loaded.ink).padding(.horizontal, 5).padding(.vertical, 2)
                        .background(Loaded.amber, in: .capsule)
                        .dynamicTypeSize(...DynamicTypeSize.large)
                }
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 4)
                .onChanged { g in moved(from: g.startLocation, to: g.location, pivot: pivot) }
                .onEnded { _ in letGo() })
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Wind lever")
        .accessibilityValue(winder.auto ? "Winds on automatically" : (winder.wound ? "Wound" : "Not wound"))
        .accessibilityHint("Stroke it to wind on to the next frame.")
        .accessibilityAction(named: "Wind on") {
            guard !winder.wound else { return controls.wall() }
            controls.detent()
            winder.wind(progress: 1)
            controls.announce("Wound.")
        }
    }

    private func moved(from start: CGPoint, to now: CGPoint, pivot: CGPoint) {
        if stroke == nil {
            stroke = !winder.wound
            if stroke == false { controls.wall() }
        }
        guard stroke == true else { return }
        var d = atan2(now.y - pivot.y, now.x - pivot.x) - atan2(start.y - pivot.y, start.x - pivot.x)
        if d > .pi { d -= 2 * .pi } else if d < -.pi { d += 2 * .pi }
        let p = min(max((hand == .right ? d : -d) / Self.sweep, 0), 1)
        let n = Int(p / 0.2)
        if n > ticks { for _ in ticks..<n { controls.detent() }; ticks = n }
        progress = p
        winder.wind(progress: p)
    }

    private func letGo() {
        stroke = nil; ticks = 0
        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.8)) { progress = 0 }
    }
}

/// The film-strip ruler: the value in a glass gate over a strip of film whose sprockets run as it is dragged sideways (left steps on, as the dial does).
/// A tap on its left or right end steps once; VoiceOver adjusts it and its escape puts it away.
private struct FilmRuler: View {
    let value: String
    let spoken: String, spokenValue: String
    let close: () -> Void
    let step: (Int) -> Void
    @GestureState private var moved = 0
    private let pitch: CGFloat = 30

    var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(colors: [Color(hex: 0x22160A).opacity(0.92), Color(hex: 0x120B05).opacity(0.95)], startPoint: .top, endPoint: .bottom)
                Canvas { context, s in
                    let shift = (CGFloat(moved) * 12).truncatingRemainder(dividingBy: 24)
                    var x = -24 - shift
                    while x < s.width {
                        let hole = Color(hex: 0xFFECC8).opacity(0.8)
                        context.fill(Path(roundedRect: CGRect(x: x, y: 6, width: 13, height: 8), cornerRadius: 2), with: .color(hole))
                        context.fill(Path(roundedRect: CGRect(x: x, y: s.height - 14, width: 13, height: 8), cornerRadius: 2), with: .color(hole))
                        x += 24
                    }
                }
                HStack {
                    Image(systemName: "minus").accessibilityHidden(true)
                    Spacer()
                    Image(systemName: "plus").accessibilityHidden(true)
                }
                .font(.system(size: 15, weight: .bold)).foregroundStyle(Loaded.amber.opacity(0.8))
                .padding(.horizontal, 16)
                Text(value)
                    .font(.system(size: 24, weight: .bold, design: .monospaced)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .foregroundStyle(.white)
                    .frame(width: min(140, geo.size.width * 0.5), height: geo.size.height - 6)
                    .background(.white.opacity(0.08), in: .rect(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.55), lineWidth: 1.5))
            }
            .clipShape(.rect(cornerRadius: 10))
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

/// Loaded's word over the picture, in Classic's words: why the shutter refuses (wind on first, among them), a notice, a toast, the
/// lock while the shutter rests, or the value while it turns. A slip of amber edge print; a refusal carries a red dot.
private struct LoadedSlip: View {
    let controls: ControlsModel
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
                .foregroundStyle(Loaded.amber)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(LinearGradient(colors: [Color(hex: 0x1C130A), Color(hex: 0x120C06)], startPoint: .top, endPoint: .bottom),
                            in: .rect(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: 0x3A2A17), lineWidth: 1))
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
