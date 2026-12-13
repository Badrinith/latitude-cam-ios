import LatitudeKit
import SwiftUI

/// Wellglass, a waist-level finder seen from above: a dark body, and down in its hood the ground glass with the picture mirror-reversed
/// as a real finder shows it (MIRROR turns it round; never mirrored under Reduce Motion; the saved photo is never mirrored). Two knurled
/// wheels at the screen's edges: the left focuses (Pro) or reads AF, the right sets exposure compensation, or in Pro the key picked
/// above it. Under the hood the ruby window with the frame number (the film sheet), a match-needle meter and the prints (the
/// gallery); at the foot the lens turret and a quiet shutter.
struct WellglassScreen: View {
    let deck: CameraDeck
    @State private var mirror = Preferences.mirror
    @State private var key: ControlKey = .shutter   // the right wheel's key in Pro
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let c = deck.controls, picker = c.proKeys(WellglassLayout.pickerKeys)
        let l = WellglassLayout.resolve(size: deck.size, safe: deck.safe, hand: deck.hand, keys: picker.count)
        let pro = c.isPro, mirrored = WellglassLayout.mirrored(mirror, reduceMotion: reduceMotion)
        ZStack(alignment: .topLeading) {
            Wellglass.body.frame(width: deck.size.width, height: deck.size.height)
            hood.place(l.hood)
            // Only the view is mirrored: the focus overlay inside the picture mirrors with it, so a tap focuses the scene under the finger.
            deck.picture
                .scaleEffect(x: mirrored ? -1 : 1, y: 1)
                .place(l.picture)
            groundGlass.place(l.picture).allowsHitTesting(false)

            key(l.settings, label: "Settings", action: deck.openSettings) {
                Image(systemName: "gearshape.fill").font(.system(size: 17, weight: .semibold))
            }
            mirrorKey(on: mirrored).place(l.mirror)
            proKey(pro).place(l.pro)

            WellglassWheel(name: "Focus", controls: c, read: focusReading, step: stepFocus).place(l.wheelLeft)
            WellglassWheel(name: rightName(pro), controls: c, read: rightReading, step: stepRight).place(l.wheelRight)
            if pro {
                self.picker(l, keys: picker)
                resetKey.place(l.reset)
            }

            ruby.place(l.ruby)
            WellglassMeter(controls: c, film: deck.liveFilm.name).place(l.meter)
            prints.place(l.prints)
            turret.place(l.turret)
            WellglassShutter(controls: c).place(l.shutter)
        }
        .foregroundStyle(Wellglass.etch)
        .frame(width: deck.size.width, height: deck.size.height, alignment: .topLeading)
    }

    // MARK: - The hood and the glass

    /// The hood seen from above: a dark well whose four flaps fall in as a bevel, lit from the top.
    private var hood: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return shape.fill(LinearGradient(colors: [Wellglass.flapLit, Wellglass.hoodDeep], startPoint: .top, endPoint: .bottom))
            .overlay(shape.inset(by: WellglassLayout.bevel / 2).stroke(.black.opacity(0.7), lineWidth: WellglassLayout.bevel))
            .overlay(shape.strokeBorder(.white.opacity(0.12), lineWidth: 1))
            .shadow(color: .black.opacity(0.7), radius: 14, y: 8)
            .accessibilityHidden(true)
    }

    /// The ground glass over the picture: a soft falloff to the corners, the thirds and a split-prism circle at the centre.
    private var groundGlass: some View {
        ZStack {
            RadialGradient(colors: [.clear, .black.opacity(0.08), .black.opacity(0.5)], center: .center, startRadius: 0, endRadius: 260)
            GeometryReader { g in
                Path { p in
                    for i in 1...2 {
                        let x = g.size.width * CGFloat(i) / 3, y = g.size.height * CGFloat(i) / 3
                        p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: g.size.height))
                        p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: g.size.width, y: y))
                    }
                }
                .stroke(.black.opacity(0.35), lineWidth: 0.5)
            }
            Circle().strokeBorder(.black.opacity(0.45), lineWidth: 1).frame(width: 56, height: 56)
                .overlay(Rectangle().fill(.black.opacity(0.45)).frame(height: 1))
        }
        .accessibilityHidden(true)
    }

    // MARK: - The wheels

    /// The left wheel: Pro's focus; in auto it reads AF and turns nothing.
    private func focusReading() -> (String, String) {
        let c = deck.controls
        guard c.isPro else { return ("AF", "Auto focus. Turn on Pro to focus by hand.") }
        let f = c.keys[ControlKey.focus.rawValue]
        return (LoadedScreen.printed(f), LoadedScreen.spoken(f))
    }

    private func stepFocus(_ by: Int) {
        let c = deck.controls
        guard c.isPro else { return }
        if c.dial.lit != .focus { c.light(.focus) }
        c.step(by)
    }

    /// The right wheel's key: the one picked while it is offered, else the shutter (aperture picked, then a fixed lens chosen).
    private var wheelKey: ControlKey { deck.controls.proKeys(WellglassLayout.pickerKeys).contains(key) ? key : .shutter }

    private func rightName(_ pro: Bool) -> String {
        switch WellglassLayout.rightWheel(pro: pro, key: wheelKey) {
        case .bias: "Exposure compensation"
        case .key(let k): Self.name(k)
        }
    }

    private func rightReading() -> (String, String) {
        let c = deck.controls
        switch WellglassLayout.rightWheel(pro: c.isPro, key: wheelKey) {
        case .bias: return (ControlsModel.biasNumber(Int((c.bias * 3).rounded())), c.biasLabel)
        case .key(let k):
            let f = c.keys[k.rawValue]
            return (LoadedScreen.printed(f).replacingOccurrences(of: "ISO ", with: ""), LoadedScreen.spoken(f))
        }
    }

    private func stepRight(_ by: Int) {
        let c = deck.controls
        switch WellglassLayout.rightWheel(pro: c.isPro, key: wheelKey) {
        case .bias: c.nudgeBias(by)
        case .key(let k): if c.dial.lit != k { c.light(k) }; c.step(by)
        }
    }

    /// Pro's key picker over the right wheel: shutter, aperture (where the lens's varies), ISO, white balance. A tap picks the wheel's
    /// key and lights it.
    private func picker(_ l: WellglassLayout, keys: [ControlKey]) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(keys.enumerated()), id: \.element) { i, k in
                let on = k == wheelKey
                Button {
                    key = k
                    if deck.controls.dial.lit != k { deck.controls.light(k) } else { deck.controls.press() }   // lighting plays its own click
                } label: {
                    Text(Self.short(k)).font(.system(size: 12, weight: .bold)).tracking(0.5)
                        .foregroundStyle(on ? Color.black : Wellglass.etch)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(on ? AnyShapeStyle(Wellglass.chrome) : AnyShapeStyle(Color.white.opacity(0.08)), in: .rect(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.14), lineWidth: 1))
                        .contentShape(.rect)
                }
                .buttonStyle(WellglassPress())
                .dynamicTypeSize(...DynamicTypeSize.large)
                .accessibilityLabel(Self.name(k))
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityHint("Sets the right wheel to it.")
                .place(l.keys[i])
            }
        }
    }

    /// A key's spoken name, without reading the live keys (that would redraw the whole design with every reading).
    static func name(_ k: ControlKey) -> String {
        switch k { case .shutter: "Speed"; case .iso: "ISO"; case .whiteBalance: "White balance"; case .focus: "Focus"; case .aperture: "Aperture" }
    }

    static func short(_ k: ControlKey) -> String {
        switch k { case .shutter: "S"; case .iso: "ISO"; case .whiteBalance: "WB"; case .focus: "F"; case .aperture: "A" }
    }

    // MARK: - The keys at the top

    private func mirrorKey(on: Bool) -> some View {
        Button {
            mirror.toggle()
            Preferences.mirror = mirror
        } label: {
            Text("MIRROR").font(.system(size: 12, weight: .bold)).tracking(1.2)
                .foregroundStyle(on ? Color.black : Wellglass.etch)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(on ? AnyShapeStyle(Wellglass.chrome) : AnyShapeStyle(Color.white.opacity(0.08)), in: .capsule)
                .overlay(Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 1))
                .contentShape(.capsule)
        }
        .buttonStyle(WellglassPress { deck.controls.press() })
        .disabled(reduceMotion)
        .opacity(reduceMotion ? 0.45 : 1)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityLabel("Mirror")
        .accessibilityValue(reduceMotion ? "off, Reduce Motion is on" : on ? "on, the picture is reversed as on a waist-level finder" : "off")
        .accessibilityHint(reduceMotion ? "" : "Turns the picture round. The photo is never mirrored.")
    }

    /// Every key back to automatic: an edged key like the picker's above the wheel, unlit (it acts, it does not stay on).
    private var resetKey: some View {
        Button { deck.controls.resetToAutomatic() } label: {   // the reset plays its own click
            Image(systemName: "arrow.counterclockwise").font(.system(size: 16, weight: .bold))
                .foregroundStyle(Wellglass.etch)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.white.opacity(0.08), in: .rect(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.14), lineWidth: 1))
                .contentShape(.rect)
        }
        .buttonStyle(WellglassPress())
        .accessibilityLabel(ControlsModel.resetSentence)
        .accessibilityHint("Sets every key back to automatic.")
        .accessibilityShowsLargeContentViewer { Text(ControlsModel.resetSentence) }
    }

    private func proKey(_ pro: Bool) -> some View {
        Button { deck.setPro(!pro) } label: {
            Text("PRO").font(.system(size: 12, weight: .bold)).tracking(1.2)
                .foregroundStyle(pro ? Color.black : Wellglass.etch)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(pro ? AnyShapeStyle(Wellglass.chrome) : AnyShapeStyle(Color.white.opacity(0.08)), in: .capsule)
                .overlay(Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 1))
                .contentShape(.capsule)
        }
        .buttonStyle(WellglassPress { deck.controls.press() })
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityLabel("Pro controls")
        .accessibilityValue(pro ? "on" : "off, automatic")
        .accessibilityHint("Focus by hand on the left wheel; shutter, ISO and white balance on the right. Off, the camera sets them itself.")
    }

    private func key<Label: View>(_ rect: CGRect, label: String, clicks: Bool = true, action: @escaping () -> Void,
                                  @ViewBuilder content: () -> Label) -> some View {
        Button(action: action) {
            content().frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.white.opacity(0.08), in: .circle).contentShape(.circle)
        }
        .buttonStyle(WellglassPress { if clicks { deck.controls.press() } })
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer { Text(label) }
        .place(rect)
    }

    // MARK: - Under the hood

    /// The ruby window: the next frame's number through red glass. A tap opens the film sheet.
    private var ruby: some View {
        Button(action: deck.openFilmSheet) {
            Leaf {
                Text(frameNumber ?? "–")
                    .font(.system(size: 20, weight: .heavy, design: .rounded)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .foregroundStyle(Color(hex: 0x2A0603))
                    .padding(6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Circle().fill(RadialGradient(colors: [Color(hex: 0xFF7A5C), Color(hex: 0xC11F10), Color(hex: 0x7A0F08)],
                                                              center: UnitPoint(x: 0.4, y: 0.3), startRadius: 0, endRadius: 30)).padding(5))
                    .background(Circle().fill(.black))
                    .overlay(Circle().strokeBorder(Color(hex: 0x3A3B40), lineWidth: 3))
                    .contentShape(.circle)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Film")
                    .accessibilityValue(deck.liveFilm.name + (frameNumber.map { ", frame " + $0 } ?? ""))
            }
        }
        .buttonStyle(WellglassPress { deck.controls.press() })
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityHint("Opens the film sheet.")
    }

    /// The next frame's label on the roll; nil without a capture model.
    private var frameNumber: String? {
        guard let cap = deck.capture else { return nil }
        let next = cap.frame + 1
        return cap.roll?.frameLabel(next) ?? "\(next)"
    }

    /// The prints: a small stack of them. A tap opens the gallery.
    private var prints: some View {
        Button(action: deck.openGallery) {
            ZStack {
                ForEach(0..<3, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(i == 2 ? Wellglass.cream : Wellglass.cream.opacity(0.55 + 0.15 * Double(i)))
                        .overlay(i == 2 ? RoundedRectangle(cornerRadius: 1).fill(LinearGradient(colors: [Color(hex: 0x333333), Color(hex: 0x9A9A9A)],
                                                                                              startPoint: .topLeading, endPoint: .bottomTrailing)).padding(4) : nil)
                        .frame(width: 36, height: 40)
                        .rotationEffect(.degrees(Double(i - 2) * 6))
                        .offset(x: CGFloat(i - 2) * 3, y: CGFloat(2 - i) * 2)
                        .shadow(color: .black.opacity(0.5), radius: 3, y: 2)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(WellglassPress { deck.controls.press() })
        .accessibilityLabel("Photos")
        .accessibilityShowsLargeContentViewer { Text("Photos") }
    }

    /// The lens turret: every lens in a dark rail, the one in use in chrome. A tap turns it to the next; VoiceOver swipes either way.
    private var turret: some View {
        let lenses = deck.lenses.isEmpty ? [deck.lens ?? Lens(id: "", zoom: 1)] : deck.lenses
        return Button { deck.stepLens(1) } label: {
            HStack(spacing: 2) {
                ForEach(lenses, id: \.self) { lens in
                    let on = lens == deck.lens || deck.lenses.isEmpty
                    Group {
                        if lens.front { Image(systemName: "arrow.triangle.2.circlepath.camera").font(.system(size: 13, weight: .semibold)) }
                        else { Text(lens.label).font(.system(size: 13, weight: .bold, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.6) }
                    }
                    .foregroundStyle(on ? Color.black : Wellglass.etch.opacity(0.7))
                    .frame(maxWidth: 44, maxHeight: 38)
                    .background(on ? AnyShapeStyle(Wellglass.chrome) : AnyShapeStyle(Color.clear), in: .capsule)
                }
            }
            .padding(.horizontal, 7)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(hex: 0x060607), in: .capsule)
            .overlay(Capsule().strokeBorder(.white.opacity(0.1), lineWidth: 1))
            .contentShape(.capsule)
        }
        .buttonStyle(WellglassPress())   // the lens step plays its own detent
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Lens")
        .accessibilityValue(deck.lens?.spoken ?? "")
        .accessibilityHint("Tap for the next lens, or swipe up or down.")
        .accessibilityAdjustableAction { direction in
            switch direction { case .increment: deck.stepLens(1); case .decrement: deck.stepLens(-1); @unknown default: break }
        }
    }
}

/// Wellglass's colours: a near-black body, a cream meter plate, chrome and the ruby window.
enum Wellglass {
    static let body = Color(hex: 0x111113), hood = Color(hex: 0x2C2D31), hoodDeep = Color(hex: 0x0A0A0B), flapLit = Color(hex: 0x3A3B40)
    static let cream = Color(hex: 0xF1ECDF), etch = Color(hex: 0xE8E6DE), knurl = Color(hex: 0x47484D), ruby = Color(hex: 0xC11F10)
    static let needle = Color(hex: 0x111111), mark = Color(hex: 0xD4391F)
    static let chrome = LinearGradient(colors: [Color(hex: 0xE9EAEC), Color(hex: 0xA6A9AD)], startPoint: .top, endPoint: .bottom)
}

/// A plain press: dims a little, `onPress` as the finger lands.
private struct WellglassPress: ButtonStyle {
    var onPress: () -> Void = {}
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .onChange(of: configuration.isPressed) { _, now in if now { onPress() } }
    }
}

/// An edge wheel, drawn flat as a knurled strip seen edge-on: a vertical drag sets one stop every 16 pt, up for more; the knurl rolls
/// under the finger. Its value sits on a plate at its middle. Its own view, so the reading it shows redraws only the wheel.
private struct WellglassWheel: View {
    let name: String
    let controls: ControlsModel
    let read: () -> (String, String)    // printed, spoken
    let step: (Int) -> Void
    @GestureState private var drag = Drag()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    struct Drag { var moved = 0; var along: CGFloat = 0 }

    var body: some View {
        let (printed, spoken) = read()
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return ZStack {
            shape.fill(Color(hex: 0x08080A))
            Canvas { ctx, size in
                // The ridges roll with the finger; under Reduce Motion they hold still.
                let pitch: CGFloat = 6, phase = reduceMotion ? 0 : drag.along.truncatingRemainder(dividingBy: pitch)
                var y = phase - pitch
                while y < size.height + pitch {
                    let t = abs(y - size.height / 2) / (size.height / 2)    // ridges thin out toward the ends: a drum turning away
                    ctx.fill(Path(CGRect(x: 4, y: y, width: size.width - 8, height: max(1, 2.6 * (1 - t * 0.6)))),
                             with: .color(Wellglass.knurl.opacity(1 - t * 0.55)))
                    y += pitch
                }
            }
            .clipShape(shape)
            LinearGradient(colors: [.black.opacity(0.7), .clear, .clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                .clipShape(shape)
            Text(printed)
                .font(.system(size: 12, weight: .bold, design: .monospaced)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.5)
                .foregroundStyle(Wellglass.etch)
                .padding(.horizontal, 3).padding(.vertical, 5)
                .frame(maxWidth: .infinity)
                .background(.black.opacity(0.8), in: .rect(cornerRadius: 6))
                .padding(.horizontal, 3)
        }
        .overlay(shape.strokeBorder(.black, lineWidth: 2))
        .overlay(shape.inset(by: 2).strokeBorder(.white.opacity(0.08), lineWidth: 1))
        .contentShape(shape)
        // Global: a stable space, so the stops counted never jump as anything round the wheel redraws.
        .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .updating($drag) { g, d, _ in
                d.along = g.translation.height
                let (by, moved) = WellglassLayout.steps(along: g.translation.height, moved: d.moved)
                if by != 0 { step(by); d.moved = moved }
            })
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name + " wheel")
        .accessibilityValue(spoken)
        .accessibilityHint("Swipe up or down to turn it.")
        .accessibilityAdjustableAction { direction in
            switch direction { case .increment: step(1); case .decrement: step(-1); @unknown default: break }
        }
        .accessibilityShowsLargeContentViewer { Text(name + " " + printed) }
    }
}

/// The match-needle meter on a cream plate: a needle swinging on an arc, up to ±3 stops, with the reading and the film's name. It reads
/// `DesignNeedle.reading`. A meter, not a control; VoiceOver hears the same reading from the right wheel.
private struct WellglassMeter: View {
    let controls: ControlsModel
    let film: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let c = controls
        let (stops, label) = DesignNeedle.reading(pro: c.isPro, exposureAuto: c.dial.stop(for: .shutter).value == nil && c.dial.stop(for: .iso).value == nil,
                                                  bias: c.bias, meter: c.meterStops, ev: c.ev)
        let angle = Angle.degrees(Double(min(max(stops, -3), 3)) / 3 * 38)
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return GeometryReader { g in
            let pivot = CGPoint(x: g.size.width / 2, y: g.size.height + 34), r = g.size.height + 22
            ZStack(alignment: .topLeading) {
                shape.fill(LinearGradient(colors: [Color(hex: 0xF3EAD2), Color(hex: 0xDCCFAE)], startPoint: .top, endPoint: .bottom))
                Canvas { ctx, _ in
                    for i in -3...3 {   // a tick a stop; the centre one is the match
                        let a = Angle.degrees(Double(i) / 3 * 38).radians - .pi / 2
                        let len: CGFloat = i == 0 ? 11 : 6
                        var p = Path()
                        p.move(to: CGPoint(x: pivot.x + cos(a) * r, y: pivot.y + sin(a) * r))
                        p.addLine(to: CGPoint(x: pivot.x + cos(a) * (r - len), y: pivot.y + sin(a) * (r - len)))
                        ctx.stroke(p, with: .color(i == 0 ? Wellglass.mark : Color(hex: 0x1D1A14)), lineWidth: i == 0 ? 2 : 1.2)
                    }
                    let n = angle.radians - .pi / 2
                    var needle = Path()
                    needle.move(to: CGPoint(x: pivot.x + cos(n) * (r - 30), y: pivot.y + sin(n) * (r - 30)))
                    needle.addLine(to: CGPoint(x: pivot.x + cos(n) * (r + 2), y: pivot.y + sin(n) * (r + 2)))
                    ctx.stroke(needle, with: .color(Wellglass.needle), lineWidth: 2)
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: stops)
                HStack(alignment: .lastTextBaseline) {
                    Text(film).font(.system(size: 10, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                    Spacer(minLength: 4)
                    Text(label).font(.system(size: 12, weight: .bold, design: .monospaced)).monospacedDigit().lineLimit(1)
                }
                .foregroundStyle(Color(hex: 0x1D1A14))
                .padding(.horizontal, 10)
                .padding(.bottom, 6)
                .frame(width: g.size.width, height: g.size.height, alignment: .bottom)
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color(hex: 0x2C2D31), lineWidth: 3))
        .dynamicTypeSize(...DynamicTypeSize.large)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The quiet shutter: a knurled chrome button. Pressed it rests the lens; lifted inside, it fires. Its own view, so the refusal it reads
/// redraws only the shutter.
private struct WellglassShutter: View {
    let controls: ControlsModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let c = controls, down = c.isLocked
        return ZStack {
            Circle().fill(AngularGradient(colors: Array(repeating: [Color(hex: 0x5D5F64), Color(hex: 0xE6E8EA)], count: 30).flatMap { $0 }, center: .center))
            Circle().fill(RadialGradient(colors: [Color(hex: 0x5A5B60), Color(hex: 0x101012)], center: UnitPoint(x: 0.42, y: 0.28), startRadius: 0, endRadius: 34))
                .overlay(Circle().strokeBorder(.black, lineWidth: 2))
                .padding(9)
                .scaleEffect(down ? 0.9 : 1)
        }
        .shadow(color: .black.opacity(0.7), radius: 10, y: 8)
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
