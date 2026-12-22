import LatitudeKit
import SwiftUI

/// The editor's six tabs. Each opens on its `main` group's cells; Curve, Mixer and Grade open from a cell of theirs.
enum EditorTab: CaseIterable {
    case film, light, colour, crop, area, repair

    var title: String {
        switch self {
        case .film: "Film"
        case .light: "Light"
        case .colour: "Colour"
        case .crop: "Crop"
        case .area: "Area"
        case .repair: "Repair"
        }
    }
    var symbol: Mark {
        switch self {
        case .film: .film
        case .light: .light      // exposure compensation's mark
        case .colour: .colour
        case .crop: .crop
        case .area: .area          // spot metering's mark: one part of the frame
        case .repair: .heal
        }
    }
    var groups: [EditorGroup] {
        switch self {
        case .film: [.film, .effects]
        case .light: [.light, .curve, .detail]
        case .colour: [.colour, .mixer, .grade]
        case .crop: [.crop, .optics]
        case .area: [.masks]
        case .repair: [.retouch]
        }
    }
    var main: EditorGroup { groups[0] }
    static func holding(_ g: EditorGroup) -> EditorTab { allCases.first { $0.groups.contains(g) } ?? .film }
}

/// What is engraved round an editing ring: marks at fractions of its run, `units` small divisions in all.
struct RingScale: Equatable {
    var marks: [RingMark], units: Double
    var sweep = 220.0          // degrees of ring from one end to the other

    /// `labels` evenly round the ring, `minor` small divisions from each to the next.
    static func even(_ labels: [String], minor: Int, sweep: Double = 220) -> RingScale {
        let n = (labels.count - 1) * minor
        return RingScale(marks: (0...n).map { RingMark(at: Double($0), label: $0 % minor == 0 ? labels[$0 / minor] : "", isMajor: $0 % minor == 0, tint: nil) },
                         units: Double(n), sweep: sweep)
    }
    static let signed = even(["\u{2212}100", "\u{2212}75", "\u{2212}50", "\u{2212}25", "0", "25", "50", "75", "100"], minor: 5)
    static let hundred = even(stride(from: 0, through: 100, by: 20).map(String.init), minor: 5)
    static let stops = even(["\u{2212}3", "\u{2212}2", "\u{2212}1", "0", "1", "2", "3"], minor: 5)
    static let push = even(["\u{2212}2", "\u{2212}1", "0", "1", "2"], minor: 3)
    static let straighten = even(stride(from: -45, through: 45, by: 5).map { $0 < 0 ? "\u{2212}\(-$0)" : "\($0)" }, minor: 5, sweep: 320)
    static let hues = even(stride(from: 0, through: 360, by: 60).map(String.init), minor: 6)
    static let plain = even(Array(repeating: "", count: 11), minor: 4)
    static let kelvin: RingScale = {
        let figures = [2000.0, 2500, 3000, 3500, 4000, 5000, 6500, 9000, 12000]
        return RingScale(marks: figures.map { RingMark(at: Tool.slider(kelvin: $0) * 40, label: "\(Int($0))", isMajor: true,
                                                      tint: Color(hue: $0 < 5500 ? 0.60 : 0.09, saturation: min(0.85, 0.15 + abs($0 - 5500) / 5000), brightness: 0.95)) }, units: 40)
    }()

    /// The colours the value runs through, in a band under the marks.
    func tinted(_ colours: [Color]) -> RingScale {
        guard colours.count > 1 else { return self }
        var made = self
        for i in made.marks.indices {
            let t = made.marks[i].at / units * Double(colours.count - 1), k = min(colours.count - 2, Int(t))
            made.marks[i].tint = colours[k].mix(with: colours[k + 1], by: t - Double(k))
        }
        return made
    }
}

/// The editor's ring for one tool: turned by a finger it keeps under it, coasts by its own weight when let go, and stops against its
/// ends. A double tap, or the key at its end, takes it home. The same values draw the tool's cell.
struct ToolRing: View {
    let label: String
    let readout: String
    /// 0...1 round the ring.
    let position: Double
    /// Where the value means nothing changed: the centre for −100…+100 tools, the start for 0…100 ones.
    let origin: Double
    let begin: () -> Void
    let move: (Double) -> Void
    let end: () -> Void
    let reset: () -> Void
    /// VoiceOver: one step up (+1) or down (−1).
    let adjust: (Int) -> Void
    var hint: String?
    var scale = RingScale.hundred
    /// Away from home: its cell's value is amber and the ring offers the way back.
    var changed = false
    /// False once something else ended the edit under way (Undo, Reset, Paste): a turn or coast still going must not write over it.
    var isLive: () -> Bool = { true }

    static let height: CGFloat = 62

    private enum Phase: Equatable { case still, held(from: Double, x: CGFloat), coasting(velocity: Double, at: Date) }
    @State private var phase = Phase.still
    @GestureState private var touching = false
    @State private var width: CGFloat = 0
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled

    private var look: RingLook { RingLook(title: label, unit: "", metal: .steel, degrees: scale.sweep / scale.units) }
    private var isCoasting: Bool { if case .coasting = phase { true } else { false } }

    var body: some View {
        TimelineView(.animation(paused: !isCoasting)) { time in
            RingFace(position: position * scale.units, marks: scale.marks, look: look, reading: readout, clear: 28 + CGFloat(label.count) * 7)
                .animation(phase == .still ? Motion.of(Motion.settle, reduceMotion) : nil, value: position)     // home, undo, a step: it turns there
                .onChange(of: time.date) { _, now in coast(to: now) }
        }
        .contentShape(.rect)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .gesture(turn)
        .simultaneousGesture(TapGesture(count: 2).onEnded { home() })
        .overlay(alignment: .leading) { RingTitle(look: look).padding(.leading, 14).offset(y: -Self.height * 0.16) }
        .overlay(alignment: .trailing) {
            Button(action: home) {
                CameraMark(.reset, size: 18).foregroundStyle(Barrel.paper)
                    .frame(width: 27, height: 27).background(Circle().fill(Barrel.ink).stroke(Barrel.quiet, lineWidth: 1.5))
                    .frame(width: 48).frame(maxHeight: .infinity).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .opacity(changed ? 1 : 0).scaleEffect(changed ? 1 : 0.6).animation(Motion.of(Motion.key, reduceMotion), value: changed)
            .allowsHitTesting(changed)
        }
        .frame(height: Self.height)
        .clipShape(.rect(cornerRadius: 6))
        .opacity(enabled ? 1 : 0.38)
        .onChange(of: touching) { _, down in
            // The system took the touch: no onEnded came. A turn of the run loop later, so a normal end always comes first.
            guard !down else { return }
            Task { @MainActor in if case .held = phase { stop() } }
        }
        .onDisappear { if phase != .still { stop() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(readout)
        .accessibilityHint(hint ?? "")
        .accessibilityAdjustableAction { d in
            switch d {
            case .increment: adjust(1)
            case .decrement: adjust(-1)
            @unknown default: break
            }
        }
        .accessibilityAction(named: "Reset", reset)
    }

    private var turn: some Gesture {
        DragGesture(minimumDistance: 2)
            .updating($touching) { _, down, _ in down = true }
            .onChanged { g in
                guard case .held(let from, let x) = phase else {
                    if phase == .still || !isLive() { begin() }                       // a finger on a coasting ring carries on the same turn
                    phase = .held(from: position, x: g.location.x)
                    return
                }
                guard isLive() else { phase = .still; return }
                go(to: from + look.stops(dx: g.location.x - x, width: width) / scale.units)
            }
            .onEnded { g in
                guard case .held = phase else { return }
                let v = look.stops(dx: g.velocity.width, width: width) / scale.units      // of the whole run, a second
                coasted = position
                if reduceMotion || abs(v) < 0.12 { stop() } else { phase = .coasting(velocity: max(-3, min(3, v)), at: .now) }
            }
    }

    private func go(to p: Double) {
        let p = min(1, max(0, p))
        if let f = EditorFeel.slider(from: position, to: p, origin: origin, marks: scale.units) { feel(f) }
        move(p)
    }

    /// Friction takes the speed off a little every millisecond, as the camera's rings lose theirs; an end stops it.
    private func coast(to now: Date) {
        guard case .coasting(let v, let at) = phase else { return }
        guard isLive() else { phase = .still; return }
        let dt = min(0.05, max(0, now.timeIntervalSince(at))), slower = v * pow(0.994, dt * 1000), next = coasted + v * dt
        coasted = next
        go(to: next)
        if abs(slower) < 0.02 || next <= 0 || next >= 1 { stop() } else { phase = .coasting(velocity: slower, at: now) }
    }
    /// Where the coast is, unrounded: the value itself moves in steps, which a slow coast would never leave.
    @State private var coasted = 0.0

    private func stop() { phase = .still; end() }
    private func home() { if phase != .still { stop() }; feel(.autoStop); reset() }
}

/// A cell that does something rather than being turned: Curve, a flip, a switch. `value` stands where a tool's figure does; without
/// one its symbol does.
struct CellAction: Identifiable {
    let title: String
    var symbol: Mark?, value: String?, on = false, enabled = true, hint = ""
    let action: () -> Void
    var id: String { title }
}

extension EnvironmentValues { @Entry var ringSide: Binding<Edge> = .constant(.trailing) }

/// A tab's tools on one grid: the value over the name, every cell the same size. The one the ring turns is amber.
struct ToolCells: View {
    let tools: [ToolRing]
    @Binding var chosen: String
    var actions: [CellAction] = []
    var narrow = false         // five across on a phone, for the tab that also has a strip over its cells
    @Environment(\.ringSide) private var ringSide
    @Namespace private var space
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: narrow ? 70 : 82), spacing: 6)], spacing: 6) {
            ForEach(tools, id: \.label) { t in
                let on = t.label == chosen
                Button { if !on { feel(.fullStop); pick(t.label) } } label: {
                    CellFace(title: t.label, value: t.readout, lit: on, changed: t.changed)
                        .background { if on { RoundedRectangle(cornerRadius: CellFace.radius).fill(Barrel.face(lit: true)).matchedGeometryEffect(id: "lit", in: space) } }
                        .cell()
                }
                .buttonStyle(CellPress())
                .accessibilityLabel(t.label).accessibilityValue(t.readout).accessibilityHint(t.hint ?? "")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            ForEach(actions) { a in ActionCell(cell: a) }
        }
    }

    private func pick(_ label: String) {
        let place = { l in tools.firstIndex { $0.label == l } ?? 0 }
        ringSide.wrappedValue = place(label) < place(chosen) ? .leading : .trailing
        // The side is set a moment before, or the ring leaving would still go by the last one's.
        Task { withAnimation(Motion.of(Motion.slide, reduceMotion)) { chosen = label } }
    }
}

/// One of the grid's cells for an action; also stands in a row of its own (the Area and Repair tabs).
struct ActionCell: View {
    let cell: CellAction
    @Environment(\.feel) private var feel
    var body: some View {
        Button { feel(.keyClick); cell.action() } label: { CellFace(title: cell.title, value: cell.value, symbol: cell.symbol, changed: cell.on).cell() }
            .buttonStyle(CellPress())
            .opacity(cell.enabled ? 1 : 0.38).disabled(!cell.enabled)
            .accessibilityLabel(cell.title).accessibilityValue(cell.value ?? "").accessibilityHint(cell.hint)
            .accessibilityAddTraits(cell.on ? .isSelected : [])
    }
}

private struct CellFace: View {
    static let radius: CGFloat = 10
    let title: String
    var value: String?, symbol: Mark?, lit = false, changed = false
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Group {
                if let value { Text(value).font(Barrel.din(18)).contentTransition(.numericText()) } else if let symbol { CameraMark(symbol, size: CameraMark.cell) }
            }
            .frame(height: 22, alignment: .leading)
            .foregroundStyle(lit ? Barrel.amberInk : changed ? Color.amber : ControlStyle.text)
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(lit ? Barrel.amberInk : ControlStyle.muted)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .padding(.horizontal, 9)
        .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
        .contentShape(.rect)
    }
}

private extension View {
    /// The cell's own dark plate, under whatever lights it.
    func cell() -> some View { background(RoundedRectangle(cornerRadius: CellFace.radius).fill(ControlStyle.plate)) }
}

struct CellPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1).brightness(configuration.isPressed ? -0.06 : 0)
            .animation(Motion.key, value: configuration.isPressed)
    }
}

/// A panel: its cells, which scroll if they must, over the one ring, which stays at the foot under the thumb.
struct Deck<Content: View>: View {
    let ring: ToolRing?
    @ViewBuilder let content: Content
    @State private var side = Edge.trailing         // where the next ring comes in: the side its cell lies on
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 6) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) { content }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
            }
            .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
            // Rows fade at the panel's edges instead of being cut, so it reads as a list that scrolls.
            .mask(VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 6)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 10)
            })
            if let ring { ring.id(ring.label).transition(reduceMotion ? .opacity : .rail(from: side)) }
        }
        .environment(\.ringSide, $side)
        .clipped()
    }
}
