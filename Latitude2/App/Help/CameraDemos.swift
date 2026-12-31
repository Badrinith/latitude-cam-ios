import LatitudeKit
import SwiftUI

/// Where a finger is, while a demonstration plays by itself.
private struct Finger: View {
    let u: CGFloat, down: Bool
    var body: some View {
        Circle().fill(.black.opacity(0.4)).overlay(Circle().strokeBorder(.white, lineWidth: 2.5)).frame(width: 38 * u, height: 38 * u)
            .scaleEffect(down ? 0.85 : 1.2).opacity(down ? 1 : 0).allowsHitTesting(false)
    }
}

/// What the picture is showing, in a line under it.
private struct Says: View {
    let text: String, u: CGFloat
    var body: some View {
        Text(text).font(Barrel.din(18 * u)).foregroundStyle(ControlStyle.text).contentTransition(.opacity).lineLimit(1).minimumScaleFactor(0.7).frame(height: 26 * u)
    }
}

// MARK: Auto

/// A closes the holes and sets everything; A again brings the settings back.
struct AutoDemo: View {
    let u: CGFloat
    private static let set: [(mark: Mark, value: String)] = [(.light, "+0.7"), (.speed, "250"), (.grains, "400"), (.area, "2 m")]
    @State private var auto = false
    @State private var taken = false
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 16 * u) {
            VStack(spacing: 0) {
                Shot(film: "harvest-200", radius: 2).frame(width: 246 * u, height: 150 * u).padding(6 * u).brightness(auto ? 0 : 0.1)
                HStack(spacing: 6 * u) {
                    ForEach(Self.set.indices, id: \.self) { i in
                        RoundedRectangle(cornerRadius: auto ? 3 : 9).fill(auto ? FirstRunScreen.stage : Color.accent)
                            .frame(width: auto ? 14 * u : 56 * u, height: auto ? 10 * u : 48 * u)
                            .overlay {
                                VStack(spacing: 3 * u) { CameraMark(Self.set[i].mark, size: 19 * u); Text(Self.set[i].value).font(Barrel.din(12 * u)) }
                                    .foregroundStyle(Color.onAccent).fixedSize().opacity(auto ? 0 : 1).scaleEffect(auto ? 0.4 : 1)
                            }
                            .frame(maxWidth: .infinity)
                            .animation(Motion.of(.spring(response: 0.42, dampingFraction: 0.8).delay(Double(i) * 0.04), reduceMotion), value: auto)
                    }
                }
                .frame(height: auto ? 18 * u : 60 * u).padding(.horizontal, 8 * u).clipped()
            }
            .frame(width: 262 * u).background(Film.base)
            HStack(spacing: 14 * u) {
                Text("A").font(Barrel.din(22 * u)).foregroundStyle(auto ? Color.onAccent : .white).frame(width: 52 * u, height: 52 * u).background(Circle().fill(Barrel.face(lit: auto)))
                    .contentShape(.circle).onTapGesture { taken = true; feel(.keyClick); turn() }
                Says(text: auto ? "The camera drives" : "You drive", u: u).frame(width: 150 * u, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .plays(!taken, every: 2, turn)
    }
    private func turn() { withAnimation(Motion.of(.spring(response: 0.42, dampingFraction: 0.82), reduceMotion)) { auto.toggle() } }
}

// MARK: Focus

/// A tap on Gerald and he is sharp; a slide across, and he is lighter or darker; by hand, what is sharp wears a red edge.
struct FocusDemo: View {
    let u: CGFloat
    private enum Beat: CaseIterable { case far, near, lighter, darker, hand
        var says: String { switch self { case .far: "Tap what should be sharp"; case .near: "Gerald, in focus"; case .lighter: "Slide right: lighter"; case .darker: "Slide left: darker"; case .hand: "By hand: sharp edges turn red" } }
    }
    @State private var beat = Beat.far
    @State private var taken = false
    @State private var light = 0.0
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let w = 280 * u, h = 206 * u, near = beat != .far
        VStack(spacing: 18 * u) {
            ZStack {
                FilmSwatch(stock: FilmStock.stock(id: "petal-160")).blur(radius: near ? 7 * u : 0, opaque: true)
                ZStack {
                    if beat == .hand { Duck().colorMultiply(.black).colorInvert().colorMultiply(Color.accent).scaleEffect(1.045).transition(.opacity) }
                    Duck()
                }
                .frame(width: 128 * u, height: 128 * u).blur(radius: near ? 0 : 6 * u).offset(x: -46 * u, y: 32 * u)
                Corners().stroke(Color.accent, style: .init(lineWidth: 2.5 * u, lineCap: .round))
                    .frame(width: near ? 104 * u : 76 * u, height: near ? 104 * u : 76 * u).offset(x: near ? -44 * u : 66 * u, y: near ? 28 * u : -34 * u)
                    .opacity(beat == .hand ? 0 : 1)
                if !taken, !reduceMotion {
                    Finger(u: u, down: beat == .near || beat == .lighter || beat == .darker).offset(x: beat == .lighter ? 60 * u : beat == .darker ? -100 * u : -30 * u, y: 40 * u)
                }
            }
            .brightness(light)
            .frame(width: w, height: h).clipShape(.rect(cornerRadius: 8))
            .contentShape(.rect)
            .onTapGesture { p in taken = true; feel(.lockBump); light = 0; to(p.x < w * 0.62 && p.y > h * 0.3 ? .near : .far) }
            .gesture(DragGesture(minimumDistance: 12).onChanged { g in taken = true; light = min(0.3, max(-0.4, Double(g.translation.width / w) * 0.5)); withAnimation(.easeOut(duration: 0.15)) { beat = light < 0 ? .darker : .lighter } })
            Says(text: beat.says, u: u)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .plays(!taken, every: 1.5) { let all = Beat.allCases, i = all.firstIndex(of: beat) ?? 0; to(all[(i + 1) % all.count]) }
        .onAppear { if reduceMotion { beat = .near } }
    }
    private func to(_ b: Beat) { withAnimation(Motion.of(.spring(response: 0.55, dampingFraction: 0.85), reduceMotion)) { beat = b; light = b == .lighter ? 0.2 : b == .darker ? -0.28 : 0 } }
}

// MARK: Flash

/// Gerald after dark: a flash that lights him for the photo, then a light that stays on.
struct FlashDemo: View {
    let u: CGFloat
    private static let all: [(name: String, says: String)] = [("Off", "Where is Gerald?"), ("Auto", "Dark? It fires by itself"), ("50%", "A light that stays on"), ("100%", "Brighter")]
    @State private var at = 0
    @State private var lit = 0.0
    @State private var run: Task<Void, Never>?
    @State private var taken = false
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 14 * u) {
            Pond(film: "harvest-200").brightness(-0.1)
                .overlay { GeometryReader { g in
                    RadialGradient(colors: [.black.opacity(0.86 * (1 - lit)), .black.opacity(0.86 - 0.3 * lit)], center: UnitPoint(x: Gerald.place.x, y: Gerald.place.y), startRadius: 0, endRadius: g.size.width * 0.5)
                } }
                .frame(width: 270 * u, height: 180 * u).clipShape(.rect(cornerRadius: 8))
            Says(text: Self.all[at].says, u: u)
            HStack(spacing: 8 * u) {
                CameraMark(.flash, size: 22 * u).foregroundStyle(at == 0 ? ControlStyle.muted : Color.accent)
                ForEach(Self.all.indices, id: \.self) { i in
                    Text(Self.all[i].name).font(Barrel.din(16 * u)).foregroundStyle(i == at ? Color.onAccent : .white)
                        .frame(width: 54 * u, height: 44 * u).background(RoundedRectangle(cornerRadius: 10 * u).fill(i == at ? Color.accent : Color(hex: 0x1B1B1B)))
                        .onTapGesture { taken = true; feel(.keyClick); to(i) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .plays(!taken, every: 1.9) { to((at + 1) % Self.all.count) }
        .onDisappear { run?.cancel() }
    }
    private func to(_ i: Int) {
        run?.cancel()
        withAnimation(Motion.of(.easeInOut(duration: 0.3), reduceMotion)) { at = i; lit = [0, 0, 0.6, 1][i] }
        guard i == 1 else { return }
        // One soft swell, never a hard flash.
        run = Task {
            try? await Task.sleep(for: .milliseconds(500)); guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { lit = 0.95 }
            try? await Task.sleep(for: .milliseconds(700)); guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.4)) { lit = 0 }
        }
    }
}

// MARK: Timer and bracket

/// Three, two, one, while Gerald hurries into the picture; then three frames of it, darker, as metered and lighter.
struct TimerDemo: View {
    let u: CGFloat
    @State private var left = 3
    @State private var shots = 0
    @State private var dark = false
    @State private var run: Task<Void, Never>?
    @State private var taken = false
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 14 * u) {
            frame(shot: nil).frame(width: 264 * u, height: 172 * u)
                .overlay { Color.black.opacity(dark ? 1 : 0) }
                .overlay { if left > 0 { Text("\(left)").font(Barrel.din(84 * u)).foregroundStyle(.white).shadow(radius: 6).contentTransition(.numericText(countsDown: true)).transition(.opacity) } }
                .clipShape(.rect(cornerRadius: 8))
            HStack(spacing: 9 * u) {
                ForEach(0..<3, id: \.self) { i in
                    VStack(spacing: 4 * u) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 5).fill(Color(hex: 0x1B1B1B))
                            if shots > i { frame(shot: i).clipShape(.rect(cornerRadius: 5)).transition(reduceMotion ? .opacity : .offset(y: -80 * u).combined(with: .scale(scale: 2)).combined(with: .opacity)) }
                        }
                        .frame(width: 82 * u, height: 56 * u)
                        Text(["−1", "0", "+1"][i]).font(Barrel.din(14 * u)).foregroundStyle(shots > i ? Color.accent : ControlStyle.muted)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(.rect).onTapGesture { taken = true; feel(.keyClick); go() }
        .plays(!taken, every: 5.6, go)
        .onAppear { if reduceMotion { left = 0; shots = 3 } }
        .onDisappear { run?.cancel() }
    }

    /// The picture, or one of the bracket's three.
    private func frame(shot: Int?) -> some View {
        GeometryReader { g in
            FilmSwatch(stock: FilmStock.stock(id: "canyon-50"))
            Duck().frame(width: g.size.width * 0.34).rotationEffect(.degrees(shot == nil && left > 0 && left < 3 && !reduceMotion ? (left == 2 ? 12 : -8) : 0))
                .offset(x: g.size.width * (shot != nil ? 0.33 : [0.33, 0.16, -0.06, -0.4][min(3, max(0, left))]), y: g.size.height * 0.42)
        }
        .brightness(shot.map { [-0.24, 0, 0.2][$0] } ?? 0)
        .clipped()
    }

    private func go() {
        run?.cancel()
        run = Task {
            @MainActor func after(_ s: Double, _ a: Animation, _ act: () -> Void) async { try? await Task.sleep(for: .seconds(s)); if !Task.isCancelled { withAnimation(Motion.of(a, reduceMotion), act) } }
            withAnimation(.easeOut(duration: 0.2)) { shots = 0; left = 3 }
            for n in [2, 1, 0] { await after(0.8, .spring(response: 0.6, dampingFraction: 0.6)) { left = n } }
            for n in 1...3 { await after(0.16, .linear(duration: 0.05)) { dark = true }; await after(0.09, .spring(response: 0.4, dampingFraction: 0.8)) { dark = false; shots = n } }
        }
    }
}

// MARK: Helpers

/// What can be laid over the picture to help: the grid with its level, the histogram, stripes on what is too bright, edges on what is sharp.
struct HelpersDemo: View {
    let u: CGFloat
    private static let all: [(mark: Mark, name: String)] = [(.grid, "Grid and level"), (.histogram, "Histogram"), (.zebra, "Clipping: too bright"), (.peaking, "Peaking: what is sharp")]
    @State private var at = 0
    @State private var taken = false
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let w = 270 * u, h = 180 * u
        VStack(spacing: 12 * u) {
            ZStack {
                Pond(film: "harvest-200")
                Canvas { c, s in draw(c, s) }.id(at).transition(.opacity)
            }
            .frame(width: w, height: h).clipShape(.rect(cornerRadius: 8))
            Says(text: Self.all[at].name, u: u)
            HStack(spacing: 10 * u) {
                ForEach(Self.all.indices, id: \.self) { i in
                    CameraMark(Self.all[i].mark, size: 24 * u).foregroundStyle(i == at ? Color.onAccent : .white)
                        .frame(width: 52 * u, height: 44 * u).background(RoundedRectangle(cornerRadius: 10 * u).fill(i == at ? Color.accent : Color(hex: 0x1B1B1B)))
                        .onTapGesture { taken = true; feel(.keyClick); to(i) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .plays(!taken, every: 1.7) { to((at + 1) % Self.all.count) }
    }
    private func to(_ i: Int) { withAnimation(Motion.of(.easeInOut(duration: 0.25), reduceMotion)) { at = i } }

    private func draw(_ c: GraphicsContext, _ s: CGSize) {
        switch at {
        case 0:
            for k in [1.0, 2.0] { c.stroke(Path { $0.move(to: CGPoint(x: s.width * k / 3, y: 0)); $0.addLine(to: CGPoint(x: s.width * k / 3, y: s.height)); $0.move(to: CGPoint(x: 0, y: s.height * k / 3)); $0.addLine(to: CGPoint(x: s.width, y: s.height * k / 3)) }, with: .color(.white.opacity(0.55)), lineWidth: 1) }
            c.stroke(Path { $0.move(to: CGPoint(x: s.width * 0.34, y: s.height / 2)); $0.addLine(to: CGPoint(x: s.width * 0.66, y: s.height / 2)) }, with: .color(.accent), lineWidth: 2.5)
        case 1:
            let bars = [0.2, 0.34, 0.5, 0.72, 0.9, 1, 0.82, 0.6, 0.66, 0.8, 0.55, 0.36, 0.24, 0.42], bw = 6 * u
            let plate = CGRect(x: s.width - CGFloat(bars.count) * (bw + 1.5) - 22 * u, y: 10 * u, width: CGFloat(bars.count) * (bw + 1.5) + 12 * u, height: 58 * u)
            c.fill(Path(roundedRect: plate, cornerRadius: 8), with: .color(.black.opacity(0.55)))
            for (i, b) in bars.enumerated() { c.fill(Path(CGRect(x: plate.minX + 6 * u + CGFloat(i) * (bw + 1.5), y: plate.maxY - 7 * u - b * 44 * u, width: bw, height: b * 44 * u)), with: .color(i == bars.count - 1 ? .accent : .white)) }
        case 2:
            var on = c
            // The sun and the sky round it, down to the ridge.
            on.clip(to: Path { p in p.addLines([(0.5, 0), (0.5, 0.25), (0.7, 0.45), (0.85, 0.36), (0.85, 0)].map { CGPoint(x: $0.0 * s.width, y: $0.1 * s.height) }); p.closeSubpath() })
            on.clip(to: Path(ellipseIn: CGRect(x: s.width * 0.56, y: s.height * 0.32, width: s.width * 0.2, height: s.width * 0.2)))
            for i in stride(from: -s.height, to: s.width, by: 9 * u) { on.stroke(Path { $0.move(to: CGPoint(x: i, y: s.height)); $0.addLine(to: CGPoint(x: i + s.height, y: 0)) }, with: .color(.accent), lineWidth: 3 * u) }
        default:
            let box = Gerald.box(in: s).insetBy(dx: -s.width * 0.006, dy: -s.width * 0.006)
            c.withCGContext { g in Gerald.draw(g, in: box) { _ in UIColor(Color.accent).cgColor }; Gerald.draw(g, in: Gerald.box(in: s)) { UIColor(FilmSwatch.look($0, FilmStock.stock(id: "harvest-200"))).cgColor } }
        }
    }
}

// MARK: Camera Control

/// A finger slides on the button and what it is set to turns: zoom, light, film.
struct ButtonDemo: View {
    let u: CGFloat
    private static let turns: [(name: String, stops: [String])] = [("Zoom", ["1×", "2×", "4×"]), ("Exposure", ["0", "+1", "−1"]), ("Film", ["Harvest 200", "Slate 400", "Neon 500"])]
    private static let films = ["harvest-200", "slate-400", "neon-500"]
    @State private var at = 0
    @State private var taken = false
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let turn = at / 3, stop = at % 3, z: CGFloat = turn == 0 ? [1, 2, 4][stop] : 1, w = 280 * u, h = 158 * u
        VStack(spacing: 22 * u) {
            VStack(spacing: 0) {
                // Held sideways, the button is on the top edge at the right.
                UnevenRoundedRectangle(topLeadingRadius: 4 * u, topTrailingRadius: 4 * u).fill(Color(hex: 0x6B6E72)).frame(width: 74 * u, height: 7 * u)
                    .overlay { if !reduceMotion { Finger(u: u, down: true).offset(x: CGFloat(stop - 1) * 18 * u, y: -10 * u) } }
                    .padding(.top, 26 * u).offset(x: 72 * u)
                Pond(film: turn == 2 ? Self.films[stop] : "harvest-200").frame(width: w * z, height: h * z)
                    .offset(x: min((z - 1) / 2, (0.5 - Gerald.place.x) * z) * w, y: -min((z - 1) / 2, (Gerald.place.y - 0.5) * z) * h)
                    .brightness(turn == 1 ? [0, 0.2, -0.25][stop] : 0)
                    .frame(width: w, height: h).clipShape(.rect(cornerRadius: 12 * u))
                    .padding(7 * u).background(RoundedRectangle(cornerRadius: 19 * u).fill(.black)).overlay { RoundedRectangle(cornerRadius: 19 * u).strokeBorder(Color(hex: 0x6B6E72), lineWidth: 2) }
            }
            HStack(spacing: 10 * u) {
                Text(Self.turns[turn].name).foregroundStyle(ControlStyle.muted)
                Text(Self.turns[turn].stops[stop]).foregroundStyle(Color.accent).contentTransition(.numericText())
            }
            .font(Barrel.din(20 * u))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(.rect).onTapGesture { taken = true; feel(.fullStop); next() }
        .plays(!taken, every: 1.15, next)
    }
    private func next() { withAnimation(Motion.of(.spring(response: 0.5, dampingFraction: 0.86), reduceMotion)) { at = (at + 1) % 9 } }
}

// MARK: Looks

/// One photo's look, as a card, laid on the ones beside it.
struct LookDemo: View {
    let u: CGFloat
    private static let films = ["ember-400", "onyx-100", "seaglass-400"]
    @State private var film = 0
    @State private var given = 3            // how many of the small ones have it
    @State private var run: Task<Void, Never>?
    @State private var taken = false
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let w = 92 * u, gap = 10 * u, to = min(given, 2)
        ZStack(alignment: .top) {
            Shot(film: Self.films[film]).frame(width: 220 * u, height: 146 * u)
            HStack(spacing: gap) {
                ForEach(0..<3, id: \.self) { i in Shot(film: given > i ? Self.films[film] : "glacier-100", radius: 6).frame(width: w, height: 64 * u) }
            }
            .offset(y: 196 * u)
            HStack(spacing: 7 * u) { CameraMark(.recipe, size: 18 * u); Text("My look").font(Barrel.din(15 * u)) }
                .foregroundStyle(Color.onAccent).padding(.horizontal, 12 * u).frame(height: 34 * u).background(Capsule().fill(Color.accent)).shadow(color: .black.opacity(0.5), radius: 8, y: 4)
                .offset(x: given < 0 ? 0 : CGFloat(to - 1) * (w + gap), y: given < 0 ? 130 * u : 211 * u)
                .opacity(given >= 3 ? 0 : 1)
        }
        .frame(height: 270 * u, alignment: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(.rect).onTapGesture { taken = true; feel(.keyClick); go() }
        .plays(!taken, every: 4.4, go)
        .onDisappear { run?.cancel() }
    }

    private func go() {
        run?.cancel()
        run = Task {
            withAnimation(.easeInOut(duration: 0.3)) { film = (film + 1) % Self.films.count; given = -1 }
            for n in 0...3 {
                try? await Task.sleep(for: .seconds(n == 0 ? 0.9 : 0.55)); if Task.isCancelled { return }
                if taken { feel(.tick) }
                withAnimation(Motion.of(.spring(response: 0.45, dampingFraction: 0.8), reduceMotion)) { given = n }
            }
        }
    }
}

// MARK: Export

/// The same photo made ready for four places.
struct ExportDemo: View {
    let u: CGFloat
    private static let all: [(name: String, says: String)] = [("Web", "Opens anywhere"), ("Wide", "Richer colour"), ("HDR", "The sun really shines"), ("Print", "Every last pixel")]
    @State private var at = 0
    @State private var taken = false
    @Namespace private var space
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let print = at == 3, small = at == 0
        VStack(spacing: 14 * u) {
            Shot(film: "ember-400", radius: 3).saturation(at == 0 ? 0.8 : at == 1 ? 1.35 : 1)
                .overlay { GeometryReader { g in Circle().fill(RadialGradient(colors: [.white, .white.opacity(0)], center: .center, startRadius: 0, endRadius: 46 * u)).frame(width: 92 * u, height: 92 * u).position(x: g.size.width * 0.66, y: g.size.height * 0.47).opacity(at == 2 ? 0.95 : 0).blendMode(.plusLighter) } }
                .padding(print ? 12 * u : 0).background(print ? .white : .clear)
                .frame(width: (small ? 176 : 256) * u, height: (small ? 117 : 170) * u)
                .rotationEffect(.degrees(print && !reduceMotion ? -3 : 0)).shadow(color: .black.opacity(0.6), radius: print ? 14 : 0, y: 8)
                .frame(height: 178 * u)
            Says(text: Self.all[at].says, u: u)
            HStack(spacing: 0) {
                ForEach(Self.all.indices, id: \.self) { i in
                    Text(Self.all[i].name).font(Barrel.din(16 * u)).foregroundStyle(i == at ? Color.onAccent : .white).frame(width: 68 * u, height: 42 * u)
                        .background { if i == at { Capsule().fill(Barrel.face(lit: true)).padding(2).matchedGeometryEffect(id: "on", in: space) } }
                        .contentShape(.rect).onTapGesture { taken = true; feel(.keyClick); to(i) }
                }
            }
            .background(Capsule().fill(Color(hex: 0x1B1B1B)))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .plays(!taken, every: 1.7) { to((at + 1) % Self.all.count) }
    }
    private func to(_ i: Int) { withAnimation(Motion.of(.spring(response: 0.48, dampingFraction: 0.82), reduceMotion)) { at = i } }
}

// MARK: Ask

/// Gerald takes questions.
struct AskDemo: View {
    let u: CGFloat
    private static let asked = ["What is this hole for?", "Where did my photo go?", "Why is it red?", "Is that my good side?", "Got any bread?"]
    @State private var at = 0
    @State private var nod = false
    @State private var taken = false
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Duck().frame(width: 176 * u, height: 176 * u).rotationEffect(.degrees(nod ? -7 : 3), anchor: .bottom).offset(x: -44 * u, y: 54 * u)
            Text(Self.asked[at]).font(Barrel.din(20 * u)).foregroundStyle(.black).padding(.horizontal, 18 * u).frame(height: 50 * u)
                .background(alignment: .bottom) {
                    Capsule().fill(.white)
                    Path { p in p.move(to: CGPoint(x: 26 * u, y: 0)); p.addLine(to: CGPoint(x: 12 * u, y: 24 * u)); p.addLine(to: CGPoint(x: 48 * u, y: 0)) }.fill(.white).frame(width: 48 * u, height: 24 * u).offset(y: 20 * u)
                }
                .id(at).transition(reduceMotion ? .opacity : .scale(scale: 0.6, anchor: .bottom).combined(with: .opacity))
                .offset(x: 34 * u, y: -92 * u)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(.rect).onTapGesture { taken = true; feel(.tick); next() }
        .plays(!taken, every: 1.9, next)
    }
    private func next() { withAnimation(Motion.of(.spring(response: 0.4, dampingFraction: 0.62), reduceMotion)) { at = (at + 1) % Self.asked.count; nod.toggle() } }
}
