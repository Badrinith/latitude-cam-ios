import LatitudeKit
import SwiftUI

/// A group of tools on a bar.
protocol BarGroup: Hashable { var title: String { get }; var symbol: Mark { get } }

/// The six groups on the bar, and the part of the photo the edits are for.
enum EditorTab: String, CaseIterable, BarGroup {
    case film, light, colour, detail, frame, repair, area

    static let docked = allCases.filter { $0 != .area }
    var title: String { rawValue.capitalized }
    var symbol: Mark {
        switch self {
        case .film: .film
        case .light: .light
        case .colour: .colour
        case .detail: .detail
        case .frame: .crop
        case .repair: .heal
        case .area: .area
        }
    }
    /// What an area of the photo can change by itself.
    var isLocal: Bool { self == .light || self == .colour || self == .detail }
}

/// One of a tool's words over the strip: it turns the dial, or does something at a tap.
struct BarPart {
    let label: String
    var dial: Dial?
    var on = false                   // a switch that is on, or a setting away from home
    var enabled = true
    var hint = ""
    var run: (() -> Void)?
}

/// One tool on the strip.
struct BarItem: Identifiable {
    enum Icon {
        case glyph(ToolGlyph.Kind, Double = 0, [Color] = [], Int = 0)
        case mark(Mark)
        case film(FilmStock, CGImage?)
    }
    let id: String, label: String, icon: Icon
    /// The dial's words; the first is the tool itself.
    var parts: [BarPart] = []
    var changed = false
    var enabled = true
    var hint = ""
    /// VoiceOver's value where there is no dial.
    var value = ""
    /// In the bar where there is no dial.
    var word: String?
    /// A tap on it does this; a tool with a dial has none.
    var run: (() -> Void)?
}

/// How the bar's parts move: each a spring with its own weight.
enum Liquid {
    static func spring(_ k: Double, _ d: Double) -> Animation { .interpolatingSpring(stiffness: k, damping: d) }
    static let open = spring(190, 21), wheel = spring(230, 24), arrive = spring(120, 16), rest = spring(240, 20)
    static let lift = spring(230, 20), key = spring(260, 18), lean = spring(260, 17), frame = spring(200, 24)
}

// MARK: The bar

/// What the drop at the bar's right end does.
struct BarSide { let mark: Mark, name: String, hint: String; var lit = false; let act: () -> Void }

/// One piece of glass. Closed, it holds the six groups. A tap on one and the glass parts: its icon becomes a drop at the left that leads
/// back, and the rest is the dial. The drop at the right is always there: the part of the photo being edited, or play for a clip.
struct LiquidBar<Tab: BarGroup>: View {
    let tabs: [Tab]
    let tab: Tab?
    /// The left drop goes back a step inside the group rather than closing it.
    let inside: Bool
    let item: BarItem?
    let part: BarPart?
    let spin: DialSpin
    let side: BarSide
    var changed: Set<Tab> = []
    /// Where the figure goes while the dial turns.
    let rise: CGSize
    /// It runs down the screen, its left end at the top.
    var standing = false
    let go: (Tab?) -> Void

    @State private var arrived = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.feel) private var feel

    private static var h: CGFloat { EditorLayout.barHeight }
    private static var drop: CGFloat { 72 }
    /// The right drop's own group is open.
    private var aside: Bool { tab.map { !tabs.contains($0) } ?? false }
    /// A length along the bar and one across it, as a size; a place along it, as an offset.
    private func size(_ along: CGFloat, _ across: CGFloat = h) -> CGSize { standing ? CGSize(width: across, height: along) : CGSize(width: along, height: across) }
    private func at(_ along: CGFloat) -> CGSize { size(along, 0) }

    var body: some View {
        GeometryReader { g in
            let w = standing ? g.size.height : g.size.width, open = tab != nil, slot = (w - 73) / 6
            let mineAt = CGFloat(tabs.firstIndex { $0 == (tab ?? last) } ?? 0)
            let dialWidth = open ? w - 2 * Self.drop : w - 73, start: Alignment = standing ? .top : .leading, whole = size(w)
            ZStack(alignment: start) {
                GlassEffectContainer(spacing: 10) {
                    ZStack(alignment: start) {
                        // The group's drop: inside the long glass until it opens.
                        Color.clear.frame(width: open ? Self.h : 48, height: open ? Self.h : 48)
                            .glassEffect(.regular.interactive(), in: .circle).offset(at(open ? 0 : mineAt * slot + (slot - 48) / 2))
                        StretchedGlass(spin: spin, width: dialWidth, standing: standing).offset(at(open ? Self.drop : 0))
                        Color.clear.frame(width: Self.h, height: Self.h).glassEffect(.regular.interactive(), in: .circle).offset(at(w - Self.h))
                    }
                    .frame(width: whole.width, height: whole.height, alignment: start)
                }
                .allowsHitTesting(false).accessibilityHidden(true)

                if open {
                    DialCapsule(item: item, part: part, spin: spin, rise: rise, standing: standing)
                        .frame(width: size(dialWidth).width, height: size(dialWidth).height).offset(at(Self.drop))
                        .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.25).delay(0.08)), removal: .opacity.animation(.easeOut(duration: 0.1))))
                }
                ForEach(Array(tabs.enumerated()), id: \.element) { i, t in
                    let mine = t == tab
                    Button { feel(.keyClick); go(open ? nil : t) } label: {
                        icon(mine && inside ? .back : t.symbol, dot: changed.contains(t) && !open)
                            .frame(width: size(open ? Self.h : slot).width, height: size(open ? Self.h : slot).height).contentShape(.rect)
                    }
                    .buttonStyle(PressStyle())
                    .scaleEffect(open && !mine && !reduceMotion ? 0.3 : arrived ? 1 : 0.4)
                    .opacity(open && !mine || !arrived ? 0 : 1)
                    .animation(reduceMotion ? .easeOut(duration: 0.15) : Liquid.key.delay(arrived ? 0 : Double(i) * 0.055), value: arrived)
                    .offset(at(mine ? 0 : CGFloat(i) * slot))
                    .allowsHitTesting(!open || mine)
                    .accessibilityLabel(mine ? "Back" : t.title)
                    .accessibilityValue(changed.contains(t) && !open ? "Edited" : "")
                    .accessibilityHint(mine ? "Leaves \(t.title)." : "")
                    .accessibilityHidden(open && !mine)       // last: a label set after it shows it again
                }
                if aside {
                    Button { feel(.keyClick); go(nil) } label: { icon(.back, dot: false).frame(width: Self.h, height: Self.h).contentShape(.circle) }
                        .buttonStyle(PressStyle())
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.3).combined(with: .opacity))
                        .accessibilityLabel("Back").accessibilityHint("Leaves \(tab?.title ?? "").")
                }
                Button { feel(.keyClick); side.act() } label: {
                    icon(side.mark, dot: false)
                        .foregroundStyle(side.lit ? Color.accentText : .white)
                        .frame(width: Self.h, height: Self.h).contentShape(.circle)
                }
                .buttonStyle(PressStyle())
                .offset(at(w - Self.h))
                .accessibilityLabel(side.name)
                .accessibilityHint(side.hint)
                .accessibilityHidden(aside)          // the left drop does the same
            }
            .frame(width: whole.width, height: whole.height, alignment: start)
            .animation(Motion.of(Liquid.open, reduceMotion), value: tab)
        }
        .foregroundStyle(.white)
        .onAppear { arrived = true }
        .onChange(of: tab) { old, _ in if let old { last = old } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tools")
    }
    /// The group just closed, so its drop runs back to where it came from.
    @State private var last: Tab?

    private func icon(_ m: Mark, dot: Bool) -> some View {
        CameraMark(m, size: 24).contentTransition(.opacity)
            .overlay(alignment: .bottom) { if dot { Circle().fill(Color.accent).frame(width: 4, height: 4).offset(y: 9) } }
    }
}

/// The dial's glass, pulled a little longer and thinner past either end.
private struct StretchedGlass: View {
    let spin: DialSpin, width: CGFloat, standing: Bool
    var body: some View {
        let over = spin.at.map { max(0, $0 - 1) + max(0, -$0) } ?? 0, pull = min(1, over * 6), left = (spin.at ?? 0) > 1
        let long = width + 18 * pull, thin = EditorLayout.barHeight - 7 * pull, back = left ? -18 * pull : 0
        Color.clear.frame(width: standing ? thin : long, height: standing ? long : thin)
            .glassEffect(.regular, in: .capsule)
            .offset(x: standing ? 0 : back, y: standing ? back : 0)
            .animation(Liquid.rest, value: spin.at == nil)
    }
}

/// What the dial's glass holds: the marks and the figure, or the word of a tool that has no dial.
struct DialCapsule: View {
    let item: BarItem?, part: BarPart?
    let spin: DialSpin
    let rise: CGSize
    var standing = false
    /// Clears itself when the touch ends or is cancelled; onEnded is not called on cancel.
    @GestureState private var touching = false
    @State private var held = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.feel) private var feel

    var body: some View {
        ZStack {
            if let d = part?.dial {
                dial(d).id((item?.id ?? "") + d.label)
                    .transition(reduceMotion ? .opacity : .asymmetric(insertion: .scale(scale: 0.86).combined(with: .opacity), removal: .opacity))
            } else if let item, let word = item.word ?? item.run.map({ _ in item.label }) {
                Button { item.run?() } label: {
                    Text(word).font(.system(size: standing ? 13 : 17, weight: .semibold)).lineLimit(standing ? 3 : 1).multilineTextAlignment(.center).minimumScaleFactor(0.7).padding(.horizontal, standing ? 4 : 14)
                        .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(.capsule)
                }
                .buttonStyle(PressStyle(click: item.run == nil ? nil : .keyClick))
                .disabled(item.run == nil)
                .accessibilityHidden(true)           // the strip's item does the same
                .id(item.id + word)
                .transition(.opacity)
            }
        }
        .animation(Motion.of(Liquid.open, reduceMotion), value: (item?.id ?? "") + (part?.label ?? "") + (item?.word ?? ""))
    }

    private func dial(_ d: Dial) -> some View {
        let up = spin.turning
        return ZStack {
            LiftedFace(lift: up ? 1 : 0, position: spin.at ?? d.position, moving: up, dial: d)
                .animation(Motion.of(Liquid.lift, reduceMotion), value: up)
                .mask { HStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 20); Color.clear.frame(width: d.changed && !up ? 34 : 0) } }
                .modifier(Stood(standing: standing))
                .contentShape(.capsule)
                .gesture(DragGesture(minimumDistance: 0)
                    .updating($touching) { _, t, _ in t = true }
                    .onChanged { g in
                        if !held { held = true; spin.calm = reduceMotion; spin.feel = feel; spin.grab(d) }
                        spin.pull(standing ? g.translation.height : g.translation.width)
                    }
                    .onEnded { g in held = false; spin.release(standing ? g.velocity.height : g.velocity.width) })
                .simultaneousGesture(TapGesture(count: 2).onEnded { reset(d) })
                .onChange(of: touching) { _, t in if !t, held { held = false; spin.finish() } }
            Text(d.readout)
                .font(.system(size: up ? 72 : 21, weight: up ? .light : .semibold)).monospacedDigit()
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : .snappy(duration: 0.16), value: d.readout)
                .foregroundStyle(d.changed ? Color.accentText : .white)
                .shadow(color: .black.opacity(up ? 0.45 : 0), radius: 14)
                .fixedSize()
                .scaleEffect(standing && !up ? min(1, 3.6 / CGFloat(d.readout.count)) : 1)       // it stays inside the narrow glass
                .geometryGroup()                 // digits that roll while it lifts stay with the rest
                .offset(up ? rise : .zero)
                .animation(Motion.of(Liquid.lift, reduceMotion), value: up)
                .allowsHitTesting(false)
            if d.changed, !up {
                Button { reset(d) } label: { CameraMark(.reset, size: 18).frame(width: standing ? 60 : 44, height: standing ? 44 : 60).contentShape(.rect) }
                    .buttonStyle(PressStyle())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: standing ? .bottom : .trailing)
                    .transition(reduceMotion ? .opacity : .modifier(active: TurnedIn(on: false), identity: TurnedIn(on: true)))
            }
        }
        .animation(Motion.of(Liquid.key, reduceMotion), value: d.changed && !up)
        .onDisappear { spin.finish() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(d.label)
        .accessibilityValue(d.readout)
        .accessibilityHint(d.hint ?? "")
        .accessibilityAdjustableAction { a in
            switch a {
            case .increment: d.adjust(1)
            case .decrement: d.adjust(-1)
            @unknown default: break
            }
        }
        .accessibilityAction(named: "Reset") { d.reset() }
    }

    private func reset(_ d: Dial) { spin.finish(); feel(.autoStop); d.reset() }
}

/// The dial's marks running down their frame instead of along it.
private struct Stood: ViewModifier {
    let standing: Bool
    func body(content: Content) -> some View {
        GeometryReader { g in
            let s = g.size
            content.frame(width: standing ? s.height : s.width, height: standing ? s.width : s.height).rotationEffect(.degrees(standing ? 90 : 0)).position(x: s.width / 2, y: s.height / 2)
        }
    }
}

/// The reset key rolls in from under the glass's end.
private struct TurnedIn: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View { content.rotationEffect(.degrees(on ? 0 : 140)).opacity(on ? 1 : 0).offset(x: on ? 0 : 16) }
}

/// The lift and the position ride separate springs, so a finger's move never cuts the lift short.
private struct LiftedFace: View, Animatable {
    var lift: Double
    let position: Double, moving: Bool, dial: Dial
    nonisolated var animatableData: Double { get { lift } set { lift = newValue } }
    var body: some View {
        DialFace(position: position, lift: lift, dial: dial).animation(moving ? nil : Liquid.rest, value: position)
    }
}

// MARK: The strip and its words

/// The group's tools on a wheel: the one in the middle is the one the dial turns. A tap brings a tool to the middle, or does what it says.
struct ToolStrip: View {
    let items: [BarItem], selected: String
    let choose: (String) -> Void
    /// A tap on a greyed-out tool says why it is.
    var say: (String) -> Void = { _ in }
    /// The wheel starts and stops under the finger: what it passes over is one undo step.
    let rolling: (Bool) -> Void
    /// The wheel runs down the screen.
    var standing = false
    @State private var centre: String?
    @State private var turning = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.feel) private var feel

    private static let pitch: CGFloat = 60

    var body: some View {
        GeometryReader { g in
            let row = standing ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0)), long = standing ? g.size.height : g.size.width
            ScrollView(standing ? .vertical : .horizontal) {
                row {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                        let on = item.id == selected
                        Button { tap(item) } label: { face(item, on: on).frame(width: standing ? g.size.width : Self.pitch, height: standing ? Self.pitch : g.size.height).contentShape(.rect) }
                            .buttonStyle(PressStyle())
                            .opacity(item.enabled ? 1 : 0.38)         // still a button: a tap says why
                            .scrollTransition(.interactive, axis: standing ? .vertical : .horizontal) { [reduceMotion, standing] c, p in
                                let d = min(1, abs(p.value))          // the visible part is the middle place alone: 1 is the next tool
                                return c.scaleEffect(reduceMotion ? 1 : 1.12 - 0.3 * d).opacity(1 - 0.35 * d).offset(y: reduceMotion || standing ? 0 : -3 * (1 - d))
                            }
                            .modifier(Entering(delay: min(8, abs(Double(i - (items.firstIndex { $0.id == selected } ?? 0)))) * 0.035))
                            .accessibilityLabel(item.label)
                            .accessibilityValue(item.parts.first?.dial?.readout ?? (item.value.isEmpty && item.changed ? "Edited" : item.value))
                            .accessibilityHint(item.hint)
                            .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(standing ? .vertical : .horizontal, max(0, (long - Self.pitch) / 2), for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $centre, anchor: .center)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .mask { LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.16), .init(color: .black, location: 0.84), .init(color: .clear, location: 1)], startPoint: standing ? .top : .leading, endPoint: standing ? .bottom : .trailing).padding(standing ? .horizontal : .vertical, -20) }
        }
        .onScrollPhaseChange { _, p in
            let now = p == .interacting || p == .decelerating || p == .tracking
            if now != turning { turning = now; rolling(now) }
        }
        .onAppear { centre = selected }
        .onChange(of: centre) { _, id in if turning, let id, id != selected { feel(.tick); choose(id) } }
        .onChange(of: selected) { _, id in if !turning, centre != id { withAnimation(Motion.of(Liquid.wheel, reduceMotion)) { centre = id } } }
        .onDisappear { if turning { turning = false; rolling(false) } }
    }

    private func tap(_ item: BarItem) {
        guard item.enabled else { feel(.tick); return say(item.hint) }
        feel(item.run == nil ? .tick : .keyClick)
        choose(item.id)
        withAnimation(Motion.of(Liquid.wheel, reduceMotion)) { centre = item.id }
        item.run?()
    }

    private func face(_ item: BarItem, on: Bool) -> some View {
        Group {
            switch item.icon {
            case .glyph(let k, let v, let tints, let place): GlidingGlyph(v: v, kind: k, tints: tints, place: place).animation(Motion.of(Liquid.rest, reduceMotion), value: v)
            case .mark(let m): CameraMark(m, size: 25)
            case .film(let stock, let image):
                Group { if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() } else { FilmSwatch(stock: stock) } }
                    .frame(width: 46, height: 46).clipShape(.rect(cornerRadius: 13))
                    .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(.white, lineWidth: 2).padding(-3).opacity(on ? 1 : 0) }
            }
        }
        .foregroundStyle(.white)
        .overlay(alignment: .topTrailing) { if item.id.hasPrefix("New ") { CameraMark(.plus, size: 11).offset(x: 9, y: -5) } }     // not yet on the photo
        .overlay(alignment: .bottom) { if item.changed { Circle().fill(Color.accent).frame(width: 4, height: 4).offset(y: 9) } }
        .shadow(color: .black.opacity(0.35), radius: 4)
    }
}

/// The icon's value moves with the dial's.
private struct GlidingGlyph: View, Animatable {
    var v: Double
    let kind: ToolGlyph.Kind, tints: [Color], place: Int
    nonisolated var animatableData: Double { get { v } set { v = newValue } }
    var body: some View { ToolGlyph(kind: kind, v: v, tints: tints, place: place) }
}

/// Tools swing in from the right and up, the middle one first.
private struct Entering: ViewModifier {
    let delay: Double
    @State private var here = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content
            .scaleEffect(here || reduceMotion ? 1 : 0.5).offset(x: here || reduceMotion ? 0 : 90, y: here || reduceMotion ? 0 : 16).opacity(here ? 1 : 0)
            .onAppear { withAnimation(reduceMotion ? .easeOut(duration: 0.15) : Liquid.arrive.delay(delay)) { here = true } }
    }
}

/// The name of the tool in the middle, or its words when it has more than one thing to turn.
struct ToolWords: View {
    let item: BarItem?
    let part: Int
    let pick: (Int) -> Void
    /// Under each other, against this side of their column; nil: in a row.
    var side: HorizontalAlignment?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.feel) private var feel

    var body: some View {
        ZStack {
            if let item {
                Group {
                    if item.parts.count > 1 {
                        ViewThatFits(in: side == nil ? .horizontal : .vertical) {
                            words(item)
                            ScrollView(side == nil ? .horizontal : .vertical) { words(item) }.scrollIndicators(.hidden)
                        }
                    } else {
                        Text(item.label).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).lineLimit(side == nil ? 1 : 2).multilineTextAlignment(side == .leading ? .leading : side == nil ? .center : .trailing).padding(.horizontal, side == nil ? 20 : 4)
                            .accessibilityHidden(true)       // the strip's item and the dial say it
                    }
                }
                .shadow(color: .black.opacity(0.5), radius: 5)
                .id(item.id)
                .transition(reduceMotion ? .opacity : .asymmetric(insertion: .offset(y: 12).combined(with: .opacity), removal: .opacity.animation(.easeOut(duration: 0.08))))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: side.map { Alignment(horizontal: $0, vertical: .center) } ?? .center)
        .animation(Motion.of(Liquid.wheel, reduceMotion), value: item?.id)
    }

    private func words(_ item: BarItem) -> some View {
        (side.map { AnyLayout(VStackLayout(alignment: $0, spacing: 0)) } ?? AnyLayout(HStackLayout(spacing: 0))) {
            ForEach(Array(item.parts.enumerated()), id: \.element.label) { i, p in
                let on = i == part && p.dial != nil
                Button { feel(p.run == nil ? .tick : .keyClick); if let run = p.run { run() } else { pick(i) } } label: {
                    Text(p.label).font(.system(size: 16, weight: on ? .semibold : .regular)).lineLimit(1).fixedSize()
                        .foregroundStyle(on ? Color.white : p.on ? Color.accentText : .white.opacity(0.62))
                        .padding(.horizontal, side == nil ? 10 : 4).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(PressStyle())
                .disabled(!p.enabled).opacity(p.enabled ? 1 : 0.38)
                .accessibilityHint(p.hint)
                .accessibilityValue(p.dial?.readout ?? (p.on ? "On" : ""))
                .accessibilityAddTraits(on ? .isSelected : [])
                .transition(.opacity)
            }
        }
        .padding(.horizontal, side == nil ? 10 : 0)
        .animation(Motion.of(Liquid.wheel, reduceMotion), value: item.parts.map(\.label))
    }
}

// MARK: Fingers on the photo

/// Hold for the photo before its edits; slide sideways to turn the dial, up or down for the next tool; tap where a tool asks for a place.
struct PhotoTouch: View {
    let spin: DialSpin
    let dial: Dial?
    let hold: (Bool) -> Void
    let step: (Int) -> Void
    var tap: ((CGPoint, CGSize) -> Void)?

    private enum Way { case none, still, holding, turning, stepping }
    @State private var way = Way.none
    @State private var stepped = 0
    @State private var waiting: Task<Void, Never>?
    @GestureState private var touching = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.feel) private var feel

    static let rung: CGFloat = 62

    var body: some View {
        GeometryReader { g in
            Color.clear.contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0)
                    .updating($touching) { _, t, _ in t = true }
                    .onChanged { v in moved(v.translation) }
                    .onEnded { v in
                        if way == .still { tap?(v.startLocation, g.size) }
                        if way == .turning { spin.release(v.velocity.width); way = .none }
                        over()
                    })
        }
        .onChange(of: touching) { _, t in if !t { over() } }
        .onDisappear(perform: over)
        .accessibilityHidden(true)
    }

    private func moved(_ t: CGSize) {
        switch way {
        case .none:
            way = .still; stepped = 0
            waiting = Task {
                try? await Task.sleep(for: .milliseconds(230))
                guard !Task.isCancelled, way == .still else { return }
                way = .holding; feel(.lockBump); hold(true)
            }
        case .still where hypot(t.width, t.height) > 10:
            waiting?.cancel()
            if abs(t.width) > abs(t.height), let dial { way = .turning; spin.calm = reduceMotion; spin.feel = feel; spin.grab(dial); spin.pull(t.width) } else { way = .stepping }
        case .turning: spin.pull(t.width)
        case .stepping:
            let n = Int(-t.height / Self.rung)
            if n != stepped { step(n - stepped); stepped = n }
        case .still, .holding: break
        }
    }

    /// Idempotent: a lift, a cancel and the view going away all end here.
    private func over() {
        waiting?.cancel(); waiting = nil
        if way == .holding { hold(false) }
        if way == .turning { spin.finish() }
        way = .none
    }
}

/// The photo gives a little with the finger that turns the dial.
struct Leaning: ViewModifier {
    let spin: DialSpin, on: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        let x = on && !reduceMotion ? spin.lean : 0
        content
            .rotation3DEffect(.degrees(2.4 * x), axis: (0, 1, 0), perspective: 0.5).offset(x: 9 * x)
            .animation(Liquid.lean, value: x)
    }
}
