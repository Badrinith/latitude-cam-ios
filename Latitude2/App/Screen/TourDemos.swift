import LatitudeKit
import SwiftUI

/// The moving examples of the tour and the guide.
enum Demo: Hashable {
    case film, edge, auto, focus, shutter, mode, video, watch, clip, info, pages, flash, timer, lens, helpers, button, duo, roll, look, export, ask, mark, edit(Lesson)
}

/// One of them: it plays by itself while it is up, until a finger takes it over; from then on it is the finger's.
/// `u` scales a drawing 340 × 300 to the room it has.
struct TourDemo: View {
    let demo: Demo
    static let size = CGSize(width: 340, height: 300)

    var body: some View {
        GeometryReader { geo in
            let u = min(geo.size.width / Self.size.width, geo.size.height / Self.size.height, 1.3)
            play(u).frame(width: Self.size.width * u, height: Self.size.height * u)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private func play(_ u: CGFloat) -> some View {
        switch demo {
        case .film: FilmDemo(u: u)
        case .edge: EdgeDemo(u: u)
        case .auto: AutoDemo(u: u)
        case .focus: FocusDemo(u: u)
        case .shutter: ShutterDemo(u: u)
        case .mode: ModeDemo(u: u)
        case .video: VideoDemo(u: u)
        case .watch: WatchDemo(u: u)
        case .info: InfoDemo(u: u)
        case .pages: PagesDemo(u: u)
        case .clip: ClipDemo(u: u)
        case .flash: FlashDemo(u: u)
        case .timer: TimerDemo(u: u)
        case .lens: LensDemo(u: u)
        case .helpers: HelpersDemo(u: u)
        case .button: ButtonDemo(u: u)
        case .duo: DuoDemo(u: u)
        case .roll: RollDemo(u: u)
        case .look: LookDemo(u: u)
        case .export: ExportDemo(u: u)
        case .ask: AskDemo(u: u)
        case .mark: MarkDemo()
        case .edit(let lesson): EditDemo(lesson: lesson, u: u)
        }
    }
}

extension View {
    /// Calls `step` again and again while the view is up and `on`; never under Reduce Motion.
    func plays(_ on: Bool, every seconds: Double, _ step: @escaping @MainActor () -> Void) -> some View {
        modifier(Plays(on: on, seconds: seconds, step: step))
    }
}

private struct Plays: ViewModifier {
    let on: Bool, seconds: Double
    let step: @MainActor () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.task(id: on && !reduceMotion) {
            guard on, !reduceMotion else { return }
            var wait = 0.7      // the page has just arrived; then the demo's own pace
            while true {
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled else { return }
                step()
                wait = seconds
            }
        }
    }
}

/// The scene the tour photographs, as a film draws it.
struct Shot: View {
    let film: String
    var radius: CGFloat = 8
    var body: some View {
        Pond(film: film).clipShape(.rect(cornerRadius: radius))
            .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(.white.opacity(0.16), lineWidth: 1) }
    }
}

// MARK: Film

/// The picture in its holder: the next film's three panes of glass slide in one after another, and its cartridge drops in below.
private struct FilmDemo: View {
    let u: CGFloat
    static let films = ["harvest-200", "petal-160", "slate-400", "neon-500", "seaglass-400", "ember-400", "onyx-100"]
    @State private var at = 0
    @State private var was = 0
    @State private var way = 1.0
    @State private var open = false
    @State private var taken = false
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private func film(_ i: Int) -> String { Self.films[((i % Self.films.count) + Self.films.count) % Self.films.count] }

    var body: some View {
        let w = 226 * u, h = 152 * u
        VStack(spacing: 26 * u) {
            VStack(spacing: 0) {
                ZStack {
                    Shot(film: film(was), radius: 4)
                    // Over the film before: a third of the new one with each pane.
                    ForEach(0..<3, id: \.self) { k in
                        Shot(film: film(at), radius: 4).overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(.white.opacity(open ? 0.5 : 0), lineWidth: 1) }
                            .opacity(1 / Double(3 - k)).id("\(at) \(k)")
                            .transition(reduceMotion ? .opacity : .asymmetric(insertion: .offset(x: way * (w + 20 * u)).animation(Motion.slide.delay(0.12 * Double(k))), removal: .identity))
                    }
                }
                .frame(width: w, height: h).clipShape(.rect(cornerRadius: 4)).padding([.horizontal, .top], 9 * u)
                Circle().fill(Film.red).frame(width: 6 * u, height: 6 * u).frame(width: w - 8 * u, height: 26 * u, alignment: .leading)
            }
            .background(Film.base, in: .rect(cornerRadius: 12 * u))
            .rotation3DEffect(.degrees(open ? -20 : 0), axis: (0.2, 1, 0), perspective: 0.6)
            .frame(width: 340 * u, height: h + 46 * u)
            ZStack {
                Cartridge(stock: FilmStock.stock(id: film(at)), loaded: false, picked: true).id(at)
                    .transition(reduceMotion ? .opacity : .asymmetric(insertion: .offset(y: -40 * u).combined(with: .opacity), removal: .offset(y: 40 * u).combined(with: .opacity)))
            }
            .frame(width: 330 * u, height: 60)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(.rect)
        .onTapGesture { taken = true; feel(.fullStop); wind(1) }
        .gesture(DragGesture(minimumDistance: 14).onEnded { g in taken = true; feel(.fullStop); wind(g.translation.width < 0 ? 1 : -1) })
        .plays(!taken, every: 1.5) { wind(1) }
    }

    private func wind(_ by: Int) {
        way = Double(by); was = at
        withAnimation(Motion.of(Motion.slide, reduceMotion)) { at += by; open = !reduceMotion }
        Task { try? await Task.sleep(for: .seconds(0.65)); withAnimation(Motion.slide) { open = false } }
    }
}

// MARK: The film's edge

/// Aperture, shutter and ISO as lengths of film that slide, over a picture that gets lighter and darker with them.
private struct EdgeDemo: View {
    let u: CGFloat
    private static let rows: [(name: String, stops: [Stop])] = [
        ("Aperture", stops(["1.4", "2", "2.8", "4", "5.6"], 1)), ("Shutter", stops(["500", "250", "125", "60", "30"], 3)), ("ISO", stops(["100", "200", "400", "800", "1600"], 3)),
    ]
    private static let home = [2.0, 6, 6]
    @State private var at = home
    @State private var from: (row: Int, at: Double)?
    @State private var taken = false
    @State private var beat = 0
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Stops over what the scene asks for: opening up, a slower shutter or a faster ISO each brighten it.
    static func over(_ at: [Double]) -> Double { (home[0] - at[0]) + (at[1] - home[1]) / 3 + (at[2] - home[2]) / 3 }

    var body: some View {
        VStack(spacing: 14 * u) {
            Shot(film: "harvest-200").frame(width: 190 * u, height: 126 * u)
                .brightness(max(-0.55, min(0.55, Self.over(at) * 0.13)))
                .clipShape(.rect(cornerRadius: 8))
            VStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { i in
                    row(i).frame(height: 48 * u)
                }
            }
        }
        .plays(!taken, every: 1.1) {
            let moves: [(Int, Double)] = [(1, 9), (2, 9), (0, 4), (1, 6), (2, 6), (0, 2)]
            let m = moves[beat % moves.count]; beat += 1
            withAnimation(.interpolatingSpring(mass: 1.4, stiffness: 70, damping: 15)) { at[m.0] = m.1 }
        }
    }

    private func row(_ i: Int) -> some View {
        let r = Self.rows[i], pitch: CGFloat = (r.stops.count < 9 ? 64 : 22) * u
        return HStack(spacing: 10 * u) {
            Text(r.name).font(.system(size: 13, weight: .medium)).foregroundStyle(ControlStyle.muted).frame(width: 62 * u, alignment: .leading).lineLimit(1).minimumScaleFactor(0.7)
            ScaleFace(position: at[i], stops: r.stops, item: .iso, pitch: pitch).background(Film.base)
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        taken = true
                        if from?.row != i { from = (i, at[i]); feel(.keyClick) }
                        let to = min(Double(r.stops.count - 1), max(0, from!.at - Double(g.translation.width / pitch)))
                        if to.rounded() != at[i].rounded() { feel(r.stops[Int(to.rounded())].isWhole ? .fullStop : .tick) }
                        at[i] = to
                    }
                    .onEnded { _ in from = nil; withAnimation(Motion.of(Motion.settle, reduceMotion)) { at[i] = at[i].rounded() } })
        }
    }

    private static func stops(_ names: [String], _ minor: Int) -> [Stop] {
        (0...((names.count - 1) * minor)).map { Stop(label: $0 % minor == 0 ? names[$0 / minor] : "", value: Double($0), isWhole: $0 % minor == 0) }
    }
}

// MARK: Shutter

/// Rest, and the picture locks; lift, and the curtain falls and the photograph drops into the roll.
private struct ShutterDemo: View {
    let u: CGFloat
    enum Beat { case idle, resting, firing, kept }
    @State private var beat = Beat.idle
    @State private var count = 0
    @State private var taken = false
    @State private var run: Task<Void, Never>?
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let w = 236 * u, h = 158 * u, rests = beat == .resting
        VStack(spacing: 16 * u) {
            ZStack {
                Shot(film: "ember-400")
                if rests { Corners().stroke(Color.accent, style: .init(lineWidth: 3 * u, lineCap: .round)).padding(12 * u).transition(reduceMotion ? .opacity : .scale(scale: 1.14).combined(with: .opacity)) }
                ZStack { if beat == .firing { Color.black.transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .top), removal: .move(edge: .bottom))) } }
                    .clipShape(.rect(cornerRadius: 8))
            }
            .frame(width: w, height: h)
            ZStack {
                VStack(spacing: 2) {     // the roll it is kept on
                    ZStack {
                        RoundedRectangle(cornerRadius: 9).fill(Color(hex: 0x1B1B1B))
                        if count > 0 { Shot(film: "ember-400", radius: 9).id(count).transition(reduceMotion ? .opacity : .offset(x: 90 * u, y: -170 * u).combined(with: .scale(scale: 3))) }
                    }
                    .frame(width: 52 * u, height: 52 * u)
                    .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.35), lineWidth: 1.5) }
                    Text("\(count)").font(Barrel.din(14)).foregroundStyle(ControlStyle.muted).contentTransition(.numericText(value: Double(count))).opacity(count > 0 ? 1 : 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 28 * u)
                ShutterDish().frame(width: 96 * u, height: 96 * u)
                    .overlay { Circle().strokeBorder(.white, lineWidth: 3 * u).opacity(rests ? 1 : 0) }
                    .scaleEffect(rests && !reduceMotion ? 0.93 : 1)
                    .overlay {      // the finger, while it plays by itself
                        if !taken, !reduceMotion {
                            Circle().fill(.black.opacity(0.45)).overlay(Circle().strokeBorder(.white, lineWidth: 2.5)).frame(width: 44 * u, height: 44 * u)
                                .scaleEffect(rests ? 0.86 : 1.2).opacity(rests ? 1 : 0).offset(x: rests ? 0 : 26 * u, y: rests ? 0 : 34 * u)
                        }
                    }
                    .contentShape(.circle)
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { _ in if !taken || beat != .resting { taken = true; run?.cancel(); rest() } }
                        .onEnded { _ in run = Task { await fire() } })
                Text(rests ? FirstRunScreen.lensPress : FirstRunScreen.lensRest).font(.subheadline.weight(.semibold)).foregroundStyle(rests ? Color.accent : ControlStyle.muted)
                    .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                    .contentTransition(.opacity)
                    .frame(width: 84 * u, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 6 * u)
            }
            .frame(height: 104 * u)
        }
        .plays(!taken, every: 2.6) {
            run = Task {
                rest(felt: false)
                try? await Task.sleep(for: .seconds(0.9))
                if !Task.isCancelled { await fire(felt: false) }
            }
        }
        .onDisappear { run?.cancel() }
    }

    private func rest(felt: Bool = true) {
        if felt { feel(.lockBump) }
        withAnimation(Motion.of(Motion.key, reduceMotion)) { beat = .resting }
    }
    private func fire(felt: Bool = true) async {
        if felt { feel(.shutterSnap) }
        withAnimation(.easeIn(duration: 0.09)) { beat = .firing }
        try? await Task.sleep(for: .milliseconds(150))
        withAnimation(.easeOut(duration: 0.1)) { if beat == .firing { beat = .kept } }
        withAnimation(Motion.of(.spring(response: 0.5, dampingFraction: 0.78), reduceMotion)) { count += 1 }
    }
}

// MARK: Rolls

/// A contact sheet: a frame lifts out, is developed again on another film, and goes back changed.
private struct RollDemo: View {
    let u: CGFloat
    private static let films = ["harvest-200", "slate-400", "petal-160", "neon-500", "canyon-50", "glacier-100", "onyx-100"]
    @State private var kept = [0, 0, 0, 0, 0, 0, 0, 0, 0]
    @State private var lifted: Int?
    @State private var beat = 0
    @State private var taken = false
    @State private var run: Task<Void, Never>?
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let w = 100 * u, h = 74 * u, gap = 8 * u
        ZStack {
            ForEach(0..<9, id: \.self) { i in
                let up = lifted == i, x = CGFloat(i % 3 - 1) * (w + gap), y = CGFloat(i / 3 - 1) * (h + gap)
                Shot(film: Self.films[kept[i]], radius: 6)
                    .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accent, lineWidth: 2.5).opacity(up ? 1 : 0) }
                    .frame(width: up ? w * 2.1 : w, height: up ? h * 2.1 : h)
                    .shadow(color: .black.opacity(up ? 0.7 : 0), radius: 18, y: 12)
                    .opacity(lifted == nil || up ? 1 : 0.4)
                    .offset(x: up ? 0 : x, y: up ? 0 : y)
                    .zIndex(up ? 1 : 0)
                    .onTapGesture { taken = true; feel(.keyClick); develop(i) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .plays(!taken, every: 2.4) { develop([4, 0, 5, 6, 2][beat % 5]); beat += 1 }
        .onDisappear { run?.cancel() }
    }

    private func develop(_ i: Int) {
        run?.cancel()
        let slide = Motion.of(.spring(response: 0.46, dampingFraction: 0.76), reduceMotion)
        run = Task {
            withAnimation(slide) { lifted = i }
            try? await Task.sleep(for: .seconds(0.65)); if Task.isCancelled { return }
            if taken { feel(.lockBump) }
            withAnimation(.easeInOut(duration: 0.35)) { kept[i] = (kept[i] + i % 3 + 1) % Self.films.count }
            try? await Task.sleep(for: .seconds(0.75)); if Task.isCancelled { return }
            withAnimation(slide) { lifted = nil }
        }
    }
}

// MARK: Lenses

/// The lens row over a picture that closes in and opens out with it.
private struct LensDemo: View {
    let u: CGFloat
    private static let zooms: [(name: String, scale: CGFloat)] = [(".5", 1), ("1", 1.45), ("2", 2.3), ("4", 3.6), ("8", 5.6)]
    @State private var at = 1
    @State private var beat = 0
    @State private var taken = false
    @Namespace private var space
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let w = 280 * u, h = 196 * u, z = Self.zooms[at].scale
        VStack(spacing: 20 * u) {
            // Drawn at the size it is seen at, closing in on Gerald, so it stays sharp all the way in.
            Pond(film: "harvest-200").frame(width: w * z, height: h * z)
                .offset(x: min((z - 1) / 2, (0.5 - Gerald.place.x) * z) * w, y: -min((z - 1) / 2, (Gerald.place.y - 0.5) * z) * h)
                .frame(width: w, height: h).clipShape(.rect(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.16), lineWidth: 1) }
            HStack(spacing: 0) {
                ForEach(Self.zooms.indices, id: \.self) { i in
                    let on = i == at
                    Text(Self.zooms[i].name + "×").font(Barrel.din(19 * u)).foregroundStyle(on ? Color.onAccent : .white)
                        .frame(width: 54 * u, height: 54 * u)
                        .background { if on { Circle().fill(Barrel.face(lit: true)).padding(2).matchedGeometryEffect(id: "lens", in: space) } }
                        .contentShape(.rect)
                        .onTapGesture { guard i != at else { return }; taken = true; feel(.fullStop); go(i) }
                }
            }
            .padding(3).background(Capsule().fill(Color(hex: 0x1B1B1B)))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .plays(!taken, every: 1.3) { go([2, 3, 4, 2, 0, 1][beat % 6]); beat += 1 }
    }
    private func go(_ i: Int) { withAnimation(Motion.of(.spring(response: 0.55, dampingFraction: 0.84), reduceMotion)) { at = i } }
}

// MARK: Duo

/// The Duo on its hinge: closed, half open with the controls below the picture, and flat with the picture across it.
private struct DuoDemo: View {
    let u: CGFloat
    private static let holds: [(name: String, angle: Double)] = [("Closed", 172), ("Half open", 62), ("Open", 0)]
    @State private var at = 0
    @State private var taken = false
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let w = 230 * u, h = 118 * u
        VStack(spacing: 14 * u) {
            VStack(spacing: 0) {
                half(top: true, w: w, h: h).rotation3DEffect(.degrees(-Self.holds[at].angle), axis: (1, 0, 0), anchor: .bottom, perspective: 0.45).zIndex(1)
                half(top: false, w: w, h: h)
            }
            Text(Self.holds[at].name).font(Barrel.din(20)).foregroundStyle(ControlStyle.text).contentTransition(.opacity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(.rect)
        .onTapGesture { taken = true; feel(.fullStop); turn() }
        .plays(!taken, every: 1.7, turn)
        .onAppear { if reduceMotion { at = 2 } }
    }
    private func turn() { withAnimation(Motion.of(.spring(response: 0.7, dampingFraction: 0.8), reduceMotion)) { at = (at + 1) % Self.holds.count } }

    private func half(top: Bool, w: CGFloat, h: CGFloat) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: top ? 18 : 3, bottomLeadingRadius: top ? 3 : 18, bottomTrailingRadius: top ? 3 : 18, topTrailingRadius: top ? 18 : 3)
        return ZStack {
            shape.fill(.black)
            if top || at == 2 {
                Pond(film: "glacier-100").frame(width: w - 12, height: at == 2 ? 2 * h - 12 : h - 10)
                    .frame(width: w - 12, height: h - 6, alignment: top ? .top : .bottom).clipped()
                    .transition(.opacity)
            } else {
                HStack(spacing: 16 * u) {
                    FilmCan(stockID: "glacier-100").frame(width: 28 * u, height: 36 * u)
                    ShutterDish().frame(width: 56 * u, height: 56 * u)
                    Text("A").font(Barrel.din(18 * u)).foregroundStyle(.white).frame(width: 36 * u, height: 36 * u).background(Circle().fill(Barrel.face(lit: false)))
                }
                .transition(.opacity)
            }
        }
        .frame(width: w, height: h).clipShape(shape)
        .overlay { shape.strokeBorder(Color(hex: 0x6B6E72), lineWidth: 2) }
    }
}

// MARK: The mark

/// The splash's ring and letter once more, for the last page.
private struct MarkDemo: View {
    @State private var began = Date.now
    @State private var isStill = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        TimelineView(.animation(paused: isStill || reduceMotion)) { time in
            LaunchArt(t: isStill || reduceMotion ? 10 : time.date.timeIntervalSince(began) - 0.2)
        }
        .padding(20)
        .task { try? await Task.sleep(for: .seconds(LaunchArt.still + 0.3)); isStill = true }
    }
}

// MARK: Video

/// A clip being filmed: the dish draws in to a square, the frame is edged in red and its time runs. A tap starts and stops it.
/// A clip being cut: the red ends of its film close in, and the picture and the time follow.
private struct ClipDemo: View {
    let u: CGFloat
    @State private var cut = false
    @State private var taken = false
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let wide = 272 * u, from = cut ? 0.22 : 0, to = cut ? 0.7 : 1
        VStack(spacing: 18 * u) {
            Shot(film: "ember-400", radius: 6).frame(width: 256 * u, height: 144 * u)
                .overlay(alignment: .bottom) { Text(cut ? "0:06" : "0:12").font(.system(size: 14 * u, weight: .semibold)).monospacedDigit().contentTransition(.numericText()).foregroundStyle(.white).padding(8 * u) }
            Button { taken = true; pull(); feel(.tick) } label: {
                HStack(spacing: 0) { ForEach(0..<6, id: \.self) { _ in Shot(film: "ember-400", radius: 0).frame(width: wide / 6, height: 48 * u).clipped() } }
                    .overlay { HStack(spacing: 0) { Color.black.opacity(0.65).frame(width: wide * from); Spacer(minLength: 0); Color.black.opacity(0.65).frame(width: wide * (1 - to)) } }
                    .overlay(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 6 * u).strokeBorder(Film.red, lineWidth: 4 * u).frame(width: wide * (to - from)).offset(x: wide * from)
                    }
                    .clipShape(.rect(cornerRadius: 6 * u)).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityLabel(cut ? "Whole clip" : "Cut the clip")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .plays(!taken, every: 2.4) { pull() }
    }
    private func pull() { withAnimation(Motion.of(Motion.slide, reduceMotion)) { cut.toggle() } }
}

private struct VideoDemo: View {
    let u: CGFloat
    @State private var rolls = false
    @State private var seconds = 0
    @State private var taken = false
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 18 * u) {
            VStack(spacing: 6 * u) {
                HStack(spacing: 6 * u) { Circle().fill(Film.red).frame(width: 7 * u, height: 7 * u); Text(ClipModel.time(seconds)).font(Barrel.din(14 * u)).monospacedDigit().foregroundStyle(Film.print) }
                Shot(film: "ember-400", radius: 3).overlay { if rolls { Rectangle().strokeBorder(Film.red, lineWidth: 3 * u).transition(.opacity) } }
                    .frame(width: 256 * u, height: 144 * u)
            }
            .padding(8 * u).background(Film.base)
            Button { taken = true; press(); feel(rolls ? .shutterSnap : .fullStop) } label: {
                RoundedRectangle(cornerRadius: rolls ? 8 * u : 32 * u).fill(Film.button).padding(rolls ? 17 * u : 0)
                    .overlay { if !rolls { CameraMark(.video, size: 24 * u).foregroundStyle(.white).transition(.opacity) } }
                    .frame(width: 64 * u, height: 64 * u).padding(5 * u).overlay { Circle().strokeBorder(.white.opacity(0.35), lineWidth: 2) }.contentShape(.circle)
            }
            .buttonStyle(.plain).accessibilityLabel(rolls ? "Stop filming" : "Start filming")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .plays(!taken, every: 4.2) { press() }
        .plays(rolls, every: 1) { seconds += 1 }
    }
    private func press() { withAnimation(Motion.of(Film.bead, reduceMotion)) { rolls.toggle(); if rolls { seconds = 0 } } }
}
