import LatitudeKit
import SwiftUI

/// A perforation with its control in it: an icon and the value, or its name while they are all laid out. Red with a white mark when set by hand.
struct Hole: View {
    let deck: FilmDeck, item: FilmControl, size: CGSize
    var named = false
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let on = deck.isSet(item)
        VStack(spacing: 5) {
            CameraMark(item.mark, size: 21).background { if item == .film { swatch } }
            Text(named ? item.word : deck.brief(item)).font(named ? .system(size: 9.5, weight: .medium) : Barrel.din(14)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
                .frame(width: size.width - 6, height: 15)
        }
        .foregroundStyle(.white)
        .upright(fit: 1)
        .frame(width: size.width, height: size.height)
        .background(on ? Film.red : Film.hole, in: .rect(cornerRadius: 10))
        // The cut edge of the film catches the light along its top.
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(LinearGradient(colors: [.white.opacity(contrast == .increased ? 1 : 0.26), .white.opacity(contrast == .increased ? 1 : 0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 1) }
        .animation(Motion.key, value: on)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.name).accessibilityValue(deck.spoken(item))
        .accessibilityHint(item.isFlip ? "" : "Opens its scale.")
        .accessibilityAddTraits(item.isFlip ? [.isButton, .isToggle] : .isButton)
        .accessibilityAction { deck.pick(item) }
        .accessibilityAdjustableAction { deck.adjust(item, $0 == .increment ? 1 : -1) }
        .accessibilityShowsLargeContentViewer { Label { Text(item.name) } icon: { item.mark.image } }
    }

    /// The loaded film's own colour on its cartridge: the one place it shows.
    private var swatch: some View {
        RoundedRectangle(cornerRadius: 1.5).fill(Barrel.film(deck.stock.id)).frame(width: 7.4, height: 10.8).offset(x: -3.1, y: 1.4)
    }
}

/// Puts what is drawn on the lying edge where the edge is: turned with it, its words still upright.
private struct OnBand: ViewModifier {
    let layout: FilmLayout
    @Environment(\.uprightDegrees) private var degrees
    func body(content: Content) -> some View {
        content
            .environment(\.uprightDegrees, degrees - layout.turn).environment(\.filmLifts, layout.turn == 0 ? nil : layout.flips ? -1 : 1)
            .frame(width: layout.length, height: layout.breadth, alignment: layout.flips ? .bottomLeading : .topLeading)
            .rotationEffect(.degrees(layout.turn))
            .offset(x: layout.band.midX - layout.length / 2, y: layout.band.midY - layout.breadth / 2)
    }
}
extension View { func onBand(_ layout: FilmLayout) -> some View { modifier(OnBand(layout: layout)) } }
extension EnvironmentValues {
    /// The way the standing film pulls out over the picture, 1 to the right, -1 to the left; nil where it lies and pulls up.
    @Entry var filmLifts: CGFloat?
}

/// The film's lower edge: a row of perforations pulled along with a finger, which slides away for one control's scale. In Auto it closes
/// up to plain perforations.
struct FilmBand: View {
    let deck: FilmDeck, layout: FilmLayout
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let slim = deck.isSlim, b = layout.band, height = slim ? FilmLayout.slim : b.height, pitch = layout.pitch
        ZStack(alignment: .topLeading) {
            Film.base
            Perforations(pitch: pitch).frame(height: FilmLayout.slim).opacity(slim ? 1 : 0)
            HStack(spacing: 0) {
                ForEach(deck.items) { item in Hole(deck: deck, item: item, size: layout.hole, named: deck.lift > 0.45).frame(width: pitch, height: b.height) }
            }
            .fixedSize()
            .scaleEffect(y: slim ? 0.3 : 1, anchor: .top).opacity(slim ? 0 : 1)
            .offset(x: -deck.along * pitch - (deck.open != nil && !reduceMotion ? b.width : 0)).opacity(deck.open != nil && reduceMotion ? 0 : 1)
            .accessibilityHidden(deck.open != nil || slim)
            if let open = deck.open {
                FilmScale(deck: deck, item: open, layout: layout).id(open).frame(width: b.width, height: b.height)
                    .transition(reduceMotion ? .opacity : .offset(x: b.width))
            }
        }
        .frame(width: b.width, height: height, alignment: .topLeading)
        .clipped()
        .modifier(BandTouch(deck: deck, per: CGFloat(layout.per), pitch: pitch, off: deck.open != nil) { at in
            let i = Int((at.x / pitch + deck.along).rounded(.down)), items = deck.items
            return items.indices.contains(i) ? items[i] : nil
        })
        .accessibilityElement(children: .contain)
        .accessibilityLabel(slim ? "Controls, automatic" : "Controls")
        .background { Coast(model: deck.controls) }
    }
}

/// The small plain holes of a film left to itself.
struct Perforations: View {
    let pitch: CGFloat
    var body: some View {
        Canvas { c, size in
            for i in 0..<Int(size.width / pitch * 3 + 1) {
                c.fill(Path(roundedRect: CGRect(x: (CGFloat(i) + 0.5) * pitch / 3 - 5, y: size.height / 2 - 7.5, width: 10, height: 15), cornerRadius: 2.5), with: .color(Film.hole))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The rest of the controls, laid over the picture as lengths of film that come in from either side: dark glass, the scene still moving under it.
struct FilmSheetRows: View {
    let deck: FilmDeck, layout: FilmLayout
    var body: some View {
        let items = deck.items, per = layout.per, rows = (items.count + per - 1) / per, b = layout.band
        ZStack(alignment: .topLeading) {
            if deck.lift > 0 {
                ForEach(1..<max(rows, 2), id: \.self) { r in
                    HStack(spacing: 0) {
                        ForEach(items.dropFirst(r * per).prefix(per)) { item in Hole(deck: deck, item: item, size: layout.hole, named: true).frame(width: layout.pitch) }
                    }
                    .frame(width: b.width, height: b.height, alignment: .leading)
                    .glassEffect(.regular.tint(Film.base.opacity(0.62)), in: .rect(cornerRadius: 6))
                    .modifier(BandTouch(deck: deck, per: CGFloat(per), pitch: layout.pitch, off: false) { at in
                        let i = r * per + Int(at.x / layout.pitch); return items.indices.contains(i) ? items[i] : nil
                    })
                    .offset(x: Self.aside(deck.lift, row: r) * b.width * (r % 2 == 1 ? 1 : -1), y: (layout.flips ? 1 : -1) * CGFloat(r) * (b.height + FilmLayout.gap))
                    .transition(.identity)
                }
            }
        }
    }

    /// How far off to its side a row still is, 1 to 0: one after another, the nearest first.
    static func aside(_ lift: CGFloat, row: Int) -> CGFloat {
        let from = 0.08 * CGFloat(row - 1), t = min(1, max(0, (lift - from) / (1 - 0.16))), s = t * t * (3 - 2 * t)
        return 1 - s
    }
}

/// One finger on the film. Sideways pulls it along, up or down lays it out or puts it back, a tap opens a control, and a hold and slide
/// turns it at once.
struct BandTouch: ViewModifier {
    let deck: FilmDeck, per: CGFloat, pitch: CGFloat
    /// The scale is up and takes its own touches.
    let off: Bool
    let item: (CGPoint) -> FilmControl?

    @MainActor private final class Touch {
        enum Mode { case down, turn(FilmControl), lift, pull }
        var mode = Mode.down, item: FilmControl?, hold: Task<Void, Never>?, isOn = false
        var last: CGFloat = 0, along: CGFloat = 0, lift: CGFloat = 0, slid = false
    }
    @State private var touch = Touch()
    @GestureState private var isDown = false

    func body(content: Content) -> some View {
        content
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .updating($isDown) { _, down, _ in down = true }
                .onChanged(moved).onEnded(ended), isEnabled: !off || isDown)     // a held slide opens the scale and keeps the finger
            .background { GeometryReader { geo in Color.clear.onChange(of: geo.frame(in: .global), initial: true) { _, f in origin = f.origin } } }
            // The system took the touch: nothing stays held.
            .onChange(of: isDown) { _, down in
                guard !down else { return }
                Task { if touch.isOn { finish(.zero) } }
            }
    }
    @State private var origin = CGPoint.zero
    @Environment(\.filmLifts) private var lifts
    /// A move on the screen as one on the lying film.
    private func lying(_ v: CGSize) -> CGSize {
        lifts.map { CGSize(width: v.height, height: -v.width * $0) } ?? v
    }

    private func moved(_ g: DragGesture.Value) {
        if !touch.isOn {
            touch = Touch()
            let t = touch
            t.isOn = true; t.along = deck.along; t.lift = deck.lift
            let at = lying(CGSize(width: g.startLocation.x - origin.x, height: g.startLocation.y - origin.y))
            t.item = item(CGPoint(x: at.width, y: at.height))
            if let c = t.item, !c.isFlip, deck.lift == 0, !deck.isSlim {
                t.hold = Task {
                    try? await Task.sleep(for: .milliseconds(230))
                    guard !Task.isCancelled, t.isOn, case .down = t.mode else { return }
                    t.mode = .turn(c); t.last = 0
                    deck.feel(.keyClick); deck.grab(c)
                }
            }
        }
        let by = lying(g.translation), x = by.width, y = by.height
        if case .down = touch.mode {
            guard hypot(x, y) >= 7 else { return }
            touch.hold?.cancel()
            touch.mode = abs(y) > abs(x) || touch.lift > 0 || deck.isSlim ? .lift : .pull
        }
        switch touch.mode {
        case .turn(let c):
            guard touch.slid || abs(x) >= 4 else { return }
            if !touch.slid { touch.slid = true; touch.last = x; if deck.open != c { deck.unfold(c, per: per) }; return }
            deck.turn(c, by: x - touch.last); touch.last = x
        case .lift: deck.lift = min(1, max(0, touch.lift - y / 220))
        case .pull: deck.along = CGFloat(FilmDeck.give(Double(touch.along - x / pitch), last: Int(deck.furthest(per))))
        case .down: break
        }
    }

    private func ended(_ g: DragGesture.Value) { if touch.isOn { let v = lying(g.velocity); finish(CGPoint(x: v.width, y: v.height)) } }
    private func finish(_ v: CGPoint) {
        let t = touch
        t.isOn = false; t.hold?.cancel()
        switch t.mode {
        case .turn(let c): deck.release(c, velocity: t.slid ? v.x : 0); if !t.slid { deck.unfold(c, per: per) }
        case .lift: deck.layOut(deck.lift - v.y / 900 > 0.4)
        case .pull: deck.settle(along: deck.along - v.x * 0.22 / pitch, per: per)
        case .down: if isDown || v == .zero, let c = t.item, !deck.isSlim { deck.pick(c) } else if deck.isSlim { deck.layOut(true) } else if let c = t.item { deck.pick(c) }
        }
    }
}

/// The length of film with one control's scale on it: back at one end, the camera's own choice at the other.
struct FilmScale: View {
    let deck: FilmDeck, item: FilmControl, layout: FilmLayout
    @GestureState private var isDown = false
    @State private var last: CGFloat?
    @State private var slid = false
    @State private var quick: CGFloat = 1        // a slide on the films' marks runs this many times further than one on their names
    @Environment(\.uprightDegrees) private var degrees
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let controls = deck.controls, position = item.key.map(controls.position) ?? deck.at
        ZStack(alignment: .leading) {
            Film.base
            ScaleFace(position: position, stops: stops, item: item, pitch: deck.pitch(item), inset: layout.pitch, degrees: degrees, films: item == .film ? deck.stocks : [], liked: deck.favourites)
                .animation(isDown || deck.held == item || controls.isCoasting || reduceMotion ? nil : Motion.settle, value: item.key == nil ? 0 : position)
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0)
                    .updating($isDown) { _, down, _ in down = true }
                    .onChanged { g in
                        if last == nil { last = g.startLocation.x; slid = false; quick = item == .film && g.startLocation.y > layout.band.height / 2 ? deck.pitch(item) / ScaleFace.mark : 1; deck.grab(item) }
                        guard slid || abs(g.translation.width) >= 4 else { return }
                        guard slid else { slid = true; last = g.location.x; return }     // it moves from here, so it does not jump
                        deck.turn(item, by: (g.location.x - (last ?? g.location.x)) * quick); last = g.location.x
                    }
                    .onEnded { g in
                        guard last != nil else { return }
                        last = nil
                        deck.release(item, velocity: slid ? g.velocity.width : 0)
                        if !slid { deck.choose(item, Int((position + Double((g.location.x - layout.band.width / 2) / deck.pitch(item))).rounded())) }
                    })
                .onChange(of: isDown) { _, down in if !down { Task { if last != nil { last = nil; deck.release(item, velocity: 0) } } } }
                .accessibilityElement().accessibilityLabel(item.name).accessibilityValue(deck.spoken(item))
                .accessibilityAdjustableAction { deck.adjust(item, $0 == .increment ? 1 : -1) }
            end("Back to the controls") { CameraMark(.back, size: 20) } action: { deck.feel(.keyClick); deck.fold() }
            HStack { Spacer(minLength: 0); trailing }
        }
        .onDisappear { if last != nil { last = nil; deck.release(item, velocity: 0) } }
    }

    private var stops: [Stop] { item.key.flatMap { deck.controls.dial.ladders[$0]?.stops } ?? deck.labels(item).map { Stop(label: $0, value: 0, isWhole: true) } }

    /// Set by hand: the A that gives it back. White left to the camera: a grey card to set it by.
    @ViewBuilder private var trailing: some View {
        let controls = deck.controls
        if item == .film {
            let on = deck.favourites.contains(deck.seen.id)
            end(on ? "Favourite, on" : "Favourite, off", lit: on) { CameraMark(.star, size: 20) } action: { deck.toggleFavourite() }
        } else if let key = item.key, deck.isSet(item) {
            end(key == .exposure || key == .tint ? "Back to 0" : "Automatic") { if key == .exposure || key == .tint { CameraMark(.reset, size: 18) } else { Text("A").font(Barrel.din(20)) } }
                action: { controls.toggleAutomatic(key); deck.later() }.transition(.scale(scale: 0.6).combined(with: .opacity))
        } else if item == .white, controls.greyCardSample != nil {
            end("Measure from a grey card", lit: controls.asksWhite) { CameraMark(.greyCard, size: 20) } action: { controls.press(); controls.asksWhite.toggle(); deck.later() }
        }
    }

    private func end(_ name: String, lit: Bool = false, @ViewBuilder _ label: () -> some View, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            label().foregroundStyle(.white).upright().frame(width: layout.hole.width, height: layout.hole.height)
                .background(lit ? Film.red : Film.hole, in: .rect(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(LinearGradient(colors: [.white.opacity(0.26), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 1) }
                .frame(width: layout.pitch, height: layout.band.height)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(name)
    }
}

/// A scale printed on the film: a few stops as words, many as marks with the whole stops named, the films with their colours. The one under
/// the red point is in use.
struct ScaleFace: View, Animatable {
    var position: Double
    let stops: [Stop], item: FilmControl, pitch: CGFloat
    /// The ends the keys cover.
    var inset: CGFloat = 0, degrees = 0.0
    /// Every stop as a word, however many there are.
    var words = false
    /// The films themselves, and the ones with a star.
    var films: [FilmStock] = [], liked: Set<String> = []
    /// From one film's mark to the next, along the lower edge: all of them in one slide.
    static let mark: CGFloat = 15
    nonisolated var animatableData: Double { get { position } set { position = newValue } }

    var body: some View {
        Canvas { c, size in
            let mid = size.width / 2, reach = Int(mid / pitch) + 1, here = Int(position.rounded()), few = words || stops.count <= 8 || item == .film
            guard !stops.isEmpty else { return }
            let ids = films, named = few ? [] : Self.named(stops, pitch: pitch)
            for i in max(0, here - reach)...max(0, min(stops.count - 1, max(0, here + reach))) where stops.indices.contains(i) && (few || stops[i].value != nil) {
                let x = mid + (CGFloat(i) - CGFloat(position)) * pitch, on = i == here
                let near: CGFloat = item == .film ? 16 : 0      // a film's name is long: it has gone before the key covers it
                let fade = min(1, max(0, (x - inset - near + 26) / 52)) * min(1, max(0, (size.width - inset - near + 26 - x) / 52))
                if item == .film {
                    c.fill(Path(CGRect(x: x - pitch / 2 - 0.75, y: 0, width: 1.5, height: size.height)), with: .color(.black))
                    // Turned a quarter, the colour is still over the name: along the film, which is then up.
                    let up: CGFloat = Int(degrees) % 180 == 0 ? 0 : degrees < 0 ? -1 : 1
                    let dot = up == 0 ? CGPoint(x: x, y: size.height * 0.24 + 3) : CGPoint(x: x + up * 12, y: size.height / 2)
                    let label = CGRect(x: dot.x - 7, y: dot.y - 7, width: 14, height: 14)
                    c.fill(liked.contains(ids[i].id) ? Self.star.applying(.init(translationX: dot.x - 9, y: dot.y - 9)) : Path(roundedRect: label, cornerRadius: 4), with: .color(Barrel.film(ids[i].id).opacity(fade)))
                    write(c, ids[i].name, room: pitch - 10, at: up == 0 ? CGPoint(x: x, y: size.height * 0.55) : CGPoint(x: x - up * 10, y: size.height / 2), size: up == 0 ? 15 : 11, colour: Film.print.opacity((on ? 1 : 0.62) * fade))
                } else if few {
                    write(c, stops[i].label, at: CGPoint(x: x, y: size.height / 2), size: on ? 19 : 16, colour: (on ? Film.red : Film.print.opacity(0.6)).opacity(fade))
                } else {
                    let whole = stops[i].isWhole, h: CGFloat = whole ? 17 : 9
                    c.fill(Path(CGRect(x: x - 0.75, y: size.height - 12 - h, width: 1.5, height: h)), with: .color((on ? Film.red : Film.print.opacity(whole ? 1 : 0.5)).opacity(fade)))
                    if named.contains(i) { write(c, Self.label(stops[i].label), at: CGPoint(x: x, y: min(size.height * 0.4, size.height - 39)), size: 14, colour: (abs(Double(i) - position) < 1 ? Film.red : Film.print.opacity(0.72)).opacity(fade)) }
                }
            }
            if item == .film {
                let long: CGFloat = Int(degrees) % 180 == 0 ? 9 : 5
                let turned = Int(degrees) % 180 != 0, first = mid - CGFloat(position) * pitch - (degrees < 0 ? -10 : 10)      // the first name's middle
                for i in stops.indices {
                    let x = mid + (CGFloat(i) - CGFloat(position)) * Self.mark, fade = min(1, max(0, (x - inset) / 30)) * min(1, max(0, (size.width - inset - x) / 30))
                    if turned, abs(x - first - ((x - first) / pitch).rounded() * pitch) < 11 { continue }      // a name runs through here
                    c.fill(Path(CGRect(x: x - 0.75, y: size.height - 6 - long, width: 1.5, height: long)), with: .color((i == here ? Film.red : Film.print.opacity(0.5)).opacity(fade)))
                }
            }
            c.fill(Path { $0.move(to: CGPoint(x: mid - 6, y: 0)); $0.addLine(to: CGPoint(x: mid + 6, y: 0)); $0.addLine(to: CGPoint(x: mid, y: 8)) }, with: .color(Film.red))
            if !few { c.fill(Path(CGRect(x: mid - 1.2, y: size.height - 34, width: 2.4, height: 34)), with: .color(Film.red)) }
        }
    }

    /// A favourite's label: a star of the film's colour, 18 points across.
    private static let star = Mark.paths[.star]!.line.applying(.init(scaleX: 0.75, y: 0.75))
    private func write(_ c: GraphicsContext, _ text: String, room: CGFloat = .infinity, at p: CGPoint, size: CGFloat, colour: Color) {
        var c = c, size = size
        // The owner's own names can be long.
        if room < .infinity { size = max(9, min(size, size * room / max(1, c.resolve(Text(text).font(Barrel.din(size))).measure(in: CGSize(width: 1000, height: 100)).width))) }
        c.translateBy(x: p.x, y: p.y); c.rotate(by: .degrees(degrees))
        c.draw(Text(text).font(Barrel.din(size)).foregroundStyle(colour), at: .zero)
    }
    /// Without the part every stop of the scale shares.
    static func label(_ s: String) -> String { s.hasPrefix("1/") ? String(s.dropFirst(2)) : s.hasSuffix("K") ? String(s.dropLast()) : s }
    /// The whole stops with room for their names, counted from the one that is home (0) or the first.
    static func named(_ stops: [Stop], pitch: CGFloat) -> Set<Int> {
        let whole = stops.indices.filter { stops[$0].isWhole }
        guard whole.count > 1 else { return Set(whole) }
        let every = max(1, Int((46 / (CGFloat(whole[1] - whole[0]) * pitch)).rounded(.up))), home = whole.firstIndex { stops[$0].value == 0 } ?? 0
        return Set(whole.indices.filter { ($0 - home) % every == 0 }.map { whole[$0] })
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

/// What is engraved along the edge under the picture: the film, the number of the frame, and what the frame is being taken with.
struct EdgePrint: View {
    let film: String, number: Int
    var data = ""
    /// Filming: the clip's time in the number's place.
    var time: String?
    /// In the camera now: a red point before its name.
    var isLive = false
    /// While films are being chosen: what this one is like, in place of the rest.
    var about: String?
    var body: some View {
        ZStack {
            HStack { if isLive { Circle().fill(Film.red).frame(width: 6, height: 6) }; Text(film.uppercased()).lineLimit(1); Spacer(minLength: about == nil ? 60 : 14)
                if let about { Text(about).font(.system(size: 11)).opacity(0.72).lineLimit(1).minimumScaleFactor(0.6) } else { Text(data).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7) } }
            if let time { HStack(spacing: 6) { Circle().fill(Film.red).frame(width: 7, height: 7); Text(time).monospacedDigit() } }
            else if about == nil { Text("▸ \(number)").monospacedDigit().contentTransition(.numericText(value: Double(number))) }
        }
        .font(Barrel.din(13)).foregroundStyle(Film.print).padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
/// The live one, on its own so the camera's reports draw only it.
struct LiveEdge: View {
    let deck: FilmDeck, number: Int
    var body: some View {
        EdgePrint(film: deck.seen.name, number: number, data: data, time: deck.films ? ClipModel.time(deck.rolls ? deck.clips?.seconds ?? 0 : 0) : nil, isLive: true, about: deck.open == .film || deck.asks != nil ? deck.seen.character : nil)
            .accessibilityElement().accessibilityLabel(deck.films ? "\(deck.stock.name), video" : "\(deck.stock.name), frame \(number)").accessibilityValue(deck.print || deck.films ? data : "")
            .accessibilityAddTraits(.isButton).accessibilityHint("Opens the films.").accessibilityAction { deck.nameTapped() }
    }
    /// What the perforations in sight do not say already.
    private var data: String {
        if let clips = deck.clips, clips.isOn { return "4K \(clips.rate)" + (clips.kind == .hevc ? "" : "  \(clips.kind.title)") + (clips.minutesLeft.map { "   \($0) min \(clips.driveName == nil ? "left" : "on drive")" } ?? "") }
        guard deck.print else { return "" }
        let c = deck.controls
        if deck.along < 1, deck.open == nil, !deck.isSlim, deck.lift < 0.5 { return "\(c.face(.whiteBalance).value)   \(deck.value(.format))" }
        return [ControlKey.shutter, .aperture, .iso].map { c.face($0).value }.joined(separator: "   ")
    }
}

/// A frame already taken, on the same film, as it went past.
struct TakenFrame: View {
    let deck: FilmDeck, frame: ReelFrame, layout: FilmLayout
    /// In the gate or next to it, so its picture is wanted.
    let isNear: Bool
    /// Its picture is on its way into the bin.
    var isGone = false
    var body: some View {
        let p = layout.picture, b = layout.band
        ZStack(alignment: .topLeading) {
            Film.base.place(layout.turn == 0 ? CGRect(x: b.minX, y: layout.base.minY, width: b.width, height: b.minY + (deck.isSlim ? FilmLayout.slim : b.height) - layout.base.minY) : layout.base)
            EdgePrint(film: frame.film, number: frame.number).place(layout.print)
            ZStack {
                Color.black
                if let image = frame.image ?? frame.small, !isGone { Image(decorative: image, scale: 1).resizable().interpolation(.medium).scaledToFit() }
            }
            .place(p)
            ZStack(alignment: layout.flips ? .bottomLeading : .topLeading) { if deck.isSlim { Film.base.frame(height: FilmLayout.slim).overlay { Perforations(pitch: layout.pitch) } } else { Film.base; Canvas { c, size in
                for i in 0..<layout.per {
                    c.fill(Path(roundedRect: CGRect(x: (CGFloat(i) + 0.5) * layout.pitch - layout.hole.width / 2, y: (size.height - layout.hole.height) / 2, width: layout.hole.width, height: layout.hole.height), cornerRadius: 10), with: .color(Film.hole))
                }
            } } }
            .onBand(layout)
        }
        .accessibilityElement().accessibilityLabel("Photo \(frame.number), \(frame.film)")
        .task(id: isNear && (frame.image == nil || (frame.isQuick && deck.isWound))) { if isNear, frame.image == nil || deck.isWound { await deck.see(frame.id) } }      // again once an edit has cleared it
    }
}

/// The film's edge wound back: the roll in its perforations, oldest first, the one in the gate ringed red. It slides, and a tap winds to a photo.
struct RollEdge: View {
    let deck: FilmDeck, layout: FilmLayout, leaving: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let lies = layout.turn == 0, here = deck.shown?.id
        ScrollViewReader { roll in
            ScrollView(lies ? .horizontal : .vertical) {
                line {
                    ForEach(Array(deck.frames.enumerated()), id: \.element.id) { i, f in
                        Button { deck.feel(.fullStop); deck.settle(wind: CGFloat(deck.frames.count - i)) } label: { window(f, isHere: f.id == here) }
                            .buttonStyle(PressStyle())
                            .accessibilityLabel("Photo \(f.number), \(f.film)").accessibilityAddTraits(f.id == here ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.hidden)
            .onChange(of: here, initial: true) { was, now in
                guard let now else { return }
                if was == now || was == nil { roll.scrollTo(now, anchor: .center) } else { withAnimation(Motion.of(Motion.slide, reduceMotion)) { roll.scrollTo(now, anchor: .center) } }
            }
        }
        .background(Film.base, ignoresSafeAreaEdges: [])
        .accessibilityElement(children: .contain).accessibilityLabel("Photos on the film")
    }

    /// Lazy: only the pictures in sight are developed, and the one in the gate does not wait for a whole roll.
    @ViewBuilder private func line(@ViewBuilder _ what: () -> some View) -> some View {
        if layout.turn == 0 { LazyHStack(spacing: 0, content: what) } else { LazyVStack(spacing: 0, content: what) }
    }
    /// A perforation with a photo in it.
    private func window(_ f: ReelFrame, isHere: Bool) -> some View {
        let lies = layout.turn == 0, hole = lies ? layout.hole : CGSize(width: layout.hole.height, height: layout.hole.width), shape = RoundedRectangle(cornerRadius: 10)
        return Film.hole
            .overlay { if let image = f.small ?? f.image, f.id.uuidString != leaving { Image(decorative: image, scale: 1).resizable().interpolation(.medium).scaledToFill().transition(.opacity) } }
            .animation(Motion.of(Motion.slide, reduceMotion), value: f.small == nil)
            .frame(width: hole.width, height: hole.height).clipShape(shape)
            .overlay { shape.strokeBorder(isHere ? Film.red : .white.opacity(0.16), lineWidth: isHere ? 2.5 : 1) }
            .frame(width: lies ? layout.pitch : layout.breadth, height: lies ? layout.breadth : layout.pitch).contentShape(.rect)
            .task(id: deck.isWound && f.small == nil) { if deck.isWound, f.small == nil { await deck.seeSmall(f.id) } }
    }
}

/// The photograph in the gate, with the film as it winds: pinch or tap twice to look closer.
private struct GatePhoto: View {
    let deck: FilmDeck, frame: ReelFrame
    @Binding var isClose: Bool
    @State private var sharp: UIImage?
    @State private var deep = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        ZoomingImage(image: sharp ?? (frame.image ?? frame.small).map { UIImage(cgImage: $0) }, animates: !reduceMotion, onTap: {}, onDeep: { deep = true },
                     onShallow: { deep = false; sharp = nil }, onClose: { isClose = $0 })
            .task(id: deep ? frame.id : nil) {
                sharp = nil
                guard deep, let big = await deck.develop(frame, 4096), !Task.isCancelled else { return }
                sharp = UIImage(cgImage: big)
            }
            .onDisappear { isClose = false }
    }
}

/// Seen only once the film stands: until then the photograph is the one on the film, which passes under it. Never quite gone, or a pinch would lose it.
private struct AtRest: ViewModifier, Animatable {
    var wind: CGFloat
    let at: CGFloat
    nonisolated var animatableData: CGFloat { get { wind } set { wind = newValue } }
    func body(content: Content) -> some View { content.opacity(abs(wind - at) < 0.004 ? 1 : 0.011).transaction { $0.animation = nil } }      // at once: the wind's own animation would fade it
}

/// Winding the film by hand: from the edge with its name at any time, from anywhere on a frame already taken. Pulled right, or down where
/// the film stands, it goes back. From the live frame the same edge pulled the other way, or tapped, changes the film.
struct WindTouch: View {
    let deck: FilmDeck, layout: FilmLayout
    @State private var from: CGFloat?
    @State private var turned: CGFloat?          // how far the finger had gone when the film was last turned
    @State private var isFlat = true             // it is turned by a slide along the name, not up and down
    @State private var isClose = false           // the photograph is being looked at closer, and a slide moves it, not the film
    @GestureState private var isDown = false

    var body: some View {
        let p = layout.print, all = layout.film, edge = max(44, p.height + 8), standing = layout.turn != 0
        let travel = standing ? layout.travel.height : layout.travel.width
        ZStack(alignment: .topLeading) {
            Color.clear.contentShape(.rect).onTapGesture { if deck.wind == 0 { deck.nameTapped() } }
                .place(deck.isWound ? all : CGRect(x: p.minX, y: p.maxY + FilmLayout.gap - edge, width: p.width, height: edge))
            // Round the condition: a photograph that has just come has no wind to move from.
            ZStack(alignment: .topLeading) {
                if let frame = deck.shown { GatePhoto(deck: deck, frame: frame, isClose: $isClose).place(layout.picture).transition(.identity) }
            }
            .modifier(AtRest(wind: deck.wind, at: deck.wind.rounded()))
        }
            .gesture(DragGesture(minimumDistance: 8, coordinateSpace: .global)
                .updating($isDown) { _, down, _ in down = true }
                .onChanged { g in
                    if let was = turned { let gone = isFlat ? g.translation.width : g.translation.height; deck.turn(.film, by: gone - was); turned = gone; return }
                    let flat = !standing || abs(g.translation.width) > abs(g.translation.height), gone = flat ? g.translation.width : g.translation.height
                    if from == nil, deck.wind == 0, deck.open == .film || gone < 0 || standing && flat {
                        isFlat = flat
                        if deck.open != .film { deck.unfold(.film) }
                        if deck.open == .film { deck.grab(.film); turned = gone }
                        return
                    }
                    if from == nil { from = deck.wind; if deck.open != nil { deck.fold() }; if deck.lift > 0 { deck.layOut(false) } }
                    deck.wind = CGFloat(FilmDeck.give(Double(from! + (standing ? g.translation.height : g.translation.width) / travel), last: deck.frames.count))
                }
                .onEnded { g in if turned != nil { turned = nil; return deck.release(.film, velocity: isFlat ? g.velocity.width : g.velocity.height) }; guard from != nil else { return }; let v = (standing ? g.predictedEndTranslation.height : g.predictedEndTranslation.width) / travel; finish(from.map { min(max($0 + v, ($0 - 1)), $0 + 1) }) }, isEnabled: !isClose)
            .onChange(of: isClose) { _, close in if close, let was = from { finish(was) } }      // the first finger of a pinch had begun to wind
            .onChange(of: isDown) { _, down in if !down { Task { if turned != nil { turned = nil; deck.release(.film, velocity: 0) }; if from != nil { finish(nil) } } } }
            .accessibilityHidden(true)
    }
    private func finish(_ to: CGFloat?) { from = nil; deck.feel(.fullStop); deck.settle(wind: to ?? deck.wind) }
}

/// A slide across the picture sets the exposure: to the right is brighter. While the films are open it changes the film instead.
struct ExposureSlide: ViewModifier {
    let deck: FilmDeck, isOn: Bool
    @State private var last: CGFloat?
    @State private var turns = FilmControl.exposure
    @GestureState private var isDown = false
    func body(content: Content) -> some View {
        content
            .simultaneousGesture(DragGesture(minimumDistance: 14)
                .updating($isDown) { _, down, _ in down = true }
                .onChanged { g in
                    if last == nil, deck.held == nil { turns = deck.open == .film ? .film : .exposure; deck.grab(turns); last = g.location.x }
                    guard let was = last else { return }
                    deck.turn(turns, by: turns == .film ? g.location.x - was : was - g.location.x); last = g.location.x
                }
                .onEnded { g in end(turns == .film ? g.velocity.width : 0) }, isEnabled: isOn)
            .onChange(of: isDown) { _, down in if !down { Task { end(0) } } }      // the system took the touch
    }
    private func end(_ velocity: CGFloat) { if last != nil { last = nil; deck.release(turns, velocity: velocity) } }
}

/// Asked over the picture when another film would end the roll in the camera.
struct RollQuestion: View {
    let deck: FilmDeck
    var body: some View {
        PictureQuestion(text: deck.asks.flatMap { FilmSheet.cameraQuestion($0, frame: 1) } ?? "", no: "Keep this film", yes: "New roll") { deck.answer($0) }
    }
}

/// A question over the picture, turned with the phone: the red key does it.
struct PictureQuestion: View {
    let text: String, no: String, yes: String, answer: (Bool) -> Void
    var body: some View {
        TurnedLayer {
            VStack(spacing: 14) {
                Text(text).font(.callout.weight(.medium)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    CapsuleKey(title: no, fill: true) { answer(false) }
                    CapsuleKey(title: yes, lit: true, fill: true) { answer(true) }
                }
            }
            .foregroundStyle(.white).dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .padding(18).frame(maxWidth: 360)
            .glassEffect(.regular.tint(Film.base.opacity(0.6)), in: .rect(cornerRadius: 26))
            .padding(12).frame(maxHeight: .infinity, alignment: .bottom)
            .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
        }
    }
}
