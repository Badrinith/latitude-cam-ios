import LatitudeKit
import SwiftUI

/// A panel by the thumb: a title, what scrolls, and one row of keys at the foot. It turns with the phone.
struct BarrelPanel<Content: View, Foot: View>: View {
    let title: String
    let close: () -> Void
    /// Slides in over the content, which moves out of its way; nil when there is nothing more to ask.
    var over: AnyView?
    @ViewBuilder var content: Content
    @ViewBuilder var foot: Foot
    @Environment(\.drawerPull) private var pull
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isCovered = over != nil
        TurnedLayer {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(Barrel.title(30)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 4)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .overlay(alignment: .top) { Capsule().fill(.white.opacity(0.28)).frame(width: 38, height: 4).accessibilityHidden(true) }
                    .contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 6, coordinateSpace: .global).onChanged { pull.moved($0.translation) }.onEnded { pull.ended($0.translation, $0.predictedEndTranslation) })
                    .accessibilityAddTraits(.isHeader)
                ZStack(alignment: .topLeading) {
                    ScrollViewReader { proxy in
                        ScrollView { content }
                            .scrollIndicators(.hidden)
                            .environment(\.panelScroll, proxy)
                    }
                    .visualEffect { c, geo in c.offset(x: isCovered ? -geo.size.width : 0) }
                    .accessibilityHidden(isCovered)
                    if let over { over.transition(reduceMotion ? .opacity : .move(edge: .trailing)) }
                }
                .clipShape(.rect(cornerRadius: 14))
                .animation(Motion.of(Motion.slide, reduceMotion), value: isCovered)
                HStack(spacing: 10) { foot; BarrelIcon(symbol: .back, label: "Back to the camera", action: close) }.arrives(3)
            }
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
    }
}

extension EnvironmentValues { @Entry var panelScroll: ScrollViewProxy? }

/// A panel's one main action, amber.
struct BarrelAction: View {
    let title: String
    let action: () -> Void
    @Environment(\.feel) private var feel
    var body: some View {
        Button(action: action) { Roller(text: title).font(.system(size: 17, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 14) }
            .buttonStyle(BarrelKeyStyle(lit: true, onPress: { feel(.keyClick) })).frame(height: 48)
    }
}

/// A round 48 pt key with a glyph.
struct BarrelIcon: View {
    let symbol: Mark, label: String
    var lit = false
    let action: () -> Void
    @Environment(\.feel) private var feel
    var body: some View {
        Button(action: action) { CameraMark(symbol) }
            .buttonStyle(BarrelKeyStyle(lit: lit, onPress: { feel(.keyClick) })).frame(width: 48, height: 48)
            .accessibilityLabel(label).accessibilityShowsLargeContentViewer { Label { Text(label) } icon: { symbol.image } }
    }
}

/// One of a few choices side by side; the chosen one stands up as metal.
struct BarrelSegments<Value: Hashable>: View {
    let label: String
    let options: [(value: Value, title: String)]
    var disabled: Set<Value> = []
    @Binding var selection: Value
    @State private var width: CGFloat = 0
    @Namespace private var space
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { o in
                let on = o.value == selection
                Button { choose(o.value) } label: {
                    Text(o.title).font(.system(size: 15, weight: on ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(on ? .white : Barrel.quiet)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .matchedGeometryEffect(id: o.value, in: space)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(disabled.contains(o.value)).opacity(disabled.contains(o.value) ? 0.4 : 1)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        // One plate under all the labels, so it passes beneath them.
        .background { RoundedRectangle(cornerRadius: 10).fill(LinearGradient(colors: [Color(hex: 0x5B5E62), Color(hex: 0x3A3C3F)], startPoint: .top, endPoint: .bottom)).matchedGeometryEffect(id: selection, in: space, isSource: false) }
        .padding(2)
        .background(Color(hex: 0x0E0F10), in: .rect(cornerRadius: 12))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // The plate can be pushed along its slot, clicking into each place it passes.
        .simultaneousGesture(DragGesture(minimumDistance: 10).onChanged { g in
            guard width > 0, abs(g.translation.width) > abs(g.translation.height) else { return }
            choose(options[min(options.count - 1, max(0, Int(g.location.x / width * CGFloat(options.count))))].value)
        })
        .accessibilityElement(children: .contain).accessibilityLabel(label)
    }

    private func choose(_ value: Value) {
        guard value != selection, !disabled.contains(value) else { return }
        feel(.fullStop)
        withAnimation(Motion.of(Motion.slide, reduceMotion)) { selection = value }
    }
}

/// A film as its cartridge lying down: metal caps, the film's colour, its name and what it is like.
struct Cartridge: View {
    let stock: FilmStock, loaded: Bool, picked: Bool
    var body: some View {
        let ink = Barrel.filmInk(stock.id)
        HStack(spacing: 0) {
            cap
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(stock.name).font(Barrel.title(22)).lineLimit(1).minimumScaleFactor(0.7)
                    Text(stock.character).font(.system(.footnote, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8).opacity(0.9)
                }
                .foregroundStyle(ink)
                Spacer(minLength: 0)
                if picked { CameraMark(.check, size: 18).foregroundStyle(Color.amber).frame(width: 28, height: 28).background(Barrel.ink, in: .circle) }
                else if loaded { Text("Loaded").font(.system(.caption, weight: .semibold)).foregroundStyle(ink) }
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 58, maxHeight: .infinity)
            .background {
                Barrel.film(stock.id).overlay(LinearGradient(stops: [.init(color: .black.opacity(0.42), location: 0), .init(color: .white.opacity(0.28), location: 0.22),
                                                                    .init(color: .clear, location: 0.55), .init(color: .black.opacity(0.4), location: 1)], startPoint: .top, endPoint: .bottom))
            }
            cap
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .fixedSize(horizontal: false, vertical: true)
        .clipShape(.rect(cornerRadius: 6))
        .overlay { if picked { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.amber, lineWidth: 2.5) } }
    }

    private var cap: some View {
        LinearGradient(gradient: Barrel.stops([(0x232426, 0), (0x8D9093, 0.25), (0xB4B6B8, 0.35), (0x55585B, 0.6), (0x101112, 1)]), startPoint: .top, endPoint: .bottom).frame(width: 20)
    }
}

/// The rack: every film as a cartridge, by family. A tap picks one.
struct FilmRack: View {
    let loaded: String
    @Binding var picked: String
    @Environment(\.feel) private var feel
    @Environment(\.panelScroll) private var scroll

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 6) {
            ForEach(FilmFamily.allCases, id: \.self) { family in
                Text(family.rawValue).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Barrel.quiet).padding(.leading, 4).padding(.top, family == FilmFamily.allCases.first ? 0 : 10)
                    .accessibilityAddTraits(.isHeader)
                ForEach(FilmStock.all.filter { $0.family == family }) { stock in
                    Button { if picked != stock.id { feel(.fullStop); withAnimation(Motion.key) { picked = stock.id } } } label: {
                        // The picked one is pulled out of the rack.
                        Cartridge(stock: stock, loaded: stock.id == loaded, picked: stock.id == picked).padding(.trailing, 12).offset(x: stock.id == picked ? 12 : 0)
                    }
                        .buttonStyle(PressStyle()).id(stock.id)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(stock.name), \(stock.character)")
                        .accessibilityValue(stock.id == loaded ? "on this roll" : "")
                        .accessibilityAddTraits(stock.id == picked ? [.isButton, .isSelected] : .isButton)
                }
            }
        }
        .onAppear { scroll?.scrollTo(picked, anchor: .center) }
    }
}

/// The camera's films: the picture beside the panel shows the film you tap; Load puts it in, asking first when it ends a roll.
struct FilmsPanel: View {
    let loaded: String, frame: Int
    let preview: (FilmStock) -> Void
    let load: (FilmStock) -> Void
    let close: () -> Void
    @State private var picked: String
    @State private var asking = false

    init(loaded: String, frame: Int, preview: @escaping (FilmStock) -> Void, load: @escaping (FilmStock) -> Void, close: @escaping () -> Void) {
        self.loaded = loaded; self.frame = frame; self.preview = preview; self.load = load; self.close = close
        _picked = State(initialValue: loaded)
    }

    var body: some View {
        let stock = FilmStock.stock(id: picked), question = FilmSheet.cameraQuestion(stock, frame: frame)
        let ask: AnyView? = asking ? question.map { q in
            AnyView(VStack(alignment: .leading, spacing: 14) {
                Cartridge(stock: stock, loaded: false, picked: true)
                Text(q).font(.body).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading))
        } : nil
        BarrelPanel(title: "Films", close: { if asking { asking = false } else { close() } }, over: ask) {
            FilmRack(loaded: loaded, picked: $picked).arrives(0)
        } foot: {
            BarrelAction(title: asking ? "Start new roll" : picked == loaded ? "Keep this film" : "Load") {
                if picked == loaded { close() } else if question != nil, !asking { asking = true } else { load(stock) }
            }
        }
        .onChange(of: picked) { _, id in preview(FilmStock.stock(id: id)) }
    }
}

/// What changes from one shoot to the next, on one plate with nothing to scroll: four dials that show their setting, the open one's
/// choices in the slot under them, and a round switch for each thing that is on or off. The rest is in Settings.
struct OptionsPanel: View {
    let capture: CaptureModel?, abilities: StillAbilities
    @Binding var hand: Hand
    /// The front-screen viewfinder, where the phone has a front screen to show it on; nil elsewhere.
    let front: Binding<Bool>?
    let openSettings: () -> Void, close: () -> Void
    @State private var open: Dial?
    @State private var timer = Preferences.timer
    @State private var bracket = Preferences.bracket
    @State private var peaking = Preferences.peaking
    @State private var grid = Preferences.grid
    @State private var warn = Preferences.warnClipping
    @State private var showsPhoto = Preferences.quickPreview
    @Namespace private var space
    @Environment(\.feel) private var feel
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Dial: Int, CaseIterable { case format, size, timer, bracket }

    private static let formats: [(value: StillFormat, title: String)] = [(.heif, "HEIF"), (.jpeg, "JPEG"), (.raw, "RAW"), (.rawJPEG, "RAW+J")]
    private static let timers: [(value: Int, title: String)] = [(0, "Off"), (3, "3 s"), (10, "10 s")]
    private static let brackets: [(value: Int, title: String)] = [(0, "Off"), (1, "±1"), (2, "±2")]
    private var sizes: [(value: StillSize, title: String)] { [(.twelve, "12 MP"), (.full, "\(max(48, abilities.fullMegapixels)) MP")] }

    var body: some View {
        let dials = Dial.allCases.filter { capture != nil || $0 == .timer || $0 == .bracket }, chosen = open ?? dials[0]
        BarrelPanel(title: "Menu", close: close) {
            VStack(spacing: 16) {
                VStack(spacing: 8) {
                    HStack(spacing: 6) { ForEach(dials, id: \.self) { dial($0, open: $0 == chosen) } }
                        // One amber plate over the wells and under all the words, so it passes beneath them.
                        .background { RoundedRectangle(cornerRadius: 12).fill(Barrel.face(lit: true)).matchedGeometryEffect(id: chosen, in: space, isSource: false) }
                        .background { HStack(spacing: 6) { ForEach(dials, id: \.self) { _ in RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x0E0F10)) } } }
                        .arrives(0)
                    // Every dial's choices lie on one strip that slides along under the slot.
                    ZStack {
                        ForEach(dials, id: \.self) { d in
                            let away = CGFloat(d.rawValue - chosen.rawValue)
                            choices(d).visualEffect { [reduceMotion] c, geo in c.offset(x: reduceMotion ? 0 : away * geo.size.width).opacity(reduceMotion && away != 0 ? 0 : 1) }
                                .allowsHitTesting(away == 0).accessibilityHidden(away != 0)
                        }
                    }
                    .clipShape(.rect(cornerRadius: 12)).arrives(1)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4, alignment: .top), count: type.isAccessibilitySize ? 3 : 4), spacing: 12) {
                    toggle("Peaking", "Focus peaking", .peaking, $peaking) { Preferences.peaking = $0 }
                    toggle("Grid", "Grid and level", .grid, $grid) { Preferences.grid = $0 }
                    toggle("Highlights", "Warn on lost highlights", .zebra, $warn) { Preferences.warnClipping = $0 }
                    toggle("Preview", "Show each photo", .slide, $showsPhoto) { Preferences.quickPreview = $0 }
                    if let capture, abilities.depthCamera { toggle("Depth", "Keep depth", .depth, Bindable(capture).keepDepth) { _ in } }
                    if let front {
                        toggle("Front", "Viewfinder on the front screen", .duo, front) { _ in }
                        // on a phone the shutter is in the middle for either hand
                        toggle("Left hand", "Left hand", .leftHand, Binding { hand == .left } set: { hand = $0 ? .left : .right }) { _ in Preferences.hand = hand }
                    }
                }
                .arrives(2)
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        } foot: { CapsuleKey(title: "Settings", symbol: .settings, fill: true, action: openSettings) }
        .onChange(of: timer) { _, v in Preferences.timer = v }
        .onChange(of: bracket) { _, v in Preferences.bracket = v }
    }

    private func dial(_ d: Dial, open isOpen: Bool) -> some View {
        let (name, mark, value): (String, Mark, String?) = switch d {
        case .format: ("Format", .negative, Self.formats.first(where: { $0.value == capture?.format })?.title)
        case .size: ("Size", .size, sizes.first(where: { $0.value == capture?.size })?.title)
        case .timer: ("Timer", .timer, Self.timers.first(where: { $0.value == timer })?.title)
        case .bracket: ("Bracket", .bracket, Self.brackets.first(where: { $0.value == bracket })?.title)
        }
        return Button {
            guard !isOpen else { return }
            feel(.keyClick)
            withAnimation(Motion.of(Motion.slide, reduceMotion)) { open = d }
        } label: {
            VStack(spacing: 3) {
                CameraMark(mark, size: CameraMark.row)
                Roller(text: value ?? "").font(Barrel.din(18)).lineLimit(1).minimumScaleFactor(0.7)
                Text(name).font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8).opacity(0.75)
            }
            .foregroundStyle(isOpen ? Barrel.amberInk : .white)
            .padding(.vertical, 9).padding(.horizontal, 4).frame(maxWidth: .infinity)
            .matchedGeometryEffect(id: d, in: space)
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(d == .size ? "Resolution" : d == .timer ? "Self-timer" : name).accessibilityValue(value ?? "").accessibilityHint("Shows its choices below.")
        .accessibilityAddTraits(isOpen ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private func choices(_ d: Dial) -> some View {
        switch d {
        case .format: if let capture { BarrelSegments(label: "Format", options: Self.formats, selection: Bindable(capture).format) }
        case .size: if let capture { BarrelSegments(label: "Resolution", options: sizes, disabled: abilities.fullMegapixels > 12 ? [] : [.full], selection: Bindable(capture).size) }
        case .timer: BarrelSegments(label: "Self-timer", options: Self.timers, selection: $timer)
        case .bracket: BarrelSegments(label: "Bracket", options: Self.brackets, selection: $bracket)
        }
    }

    /// `name` stands under the key; `label` says it in full.
    private func toggle(_ name: String, _ label: String, _ mark: Mark, _ value: Binding<Bool>, _ save: @escaping (Bool) -> Void) -> some View {
        VStack(spacing: 5) {
            BarrelIcon(symbol: mark, label: label, lit: value.wrappedValue) { value.wrappedValue.toggle() }
                .accessibilityAddTraits(.isToggle).accessibilityValue(value.wrappedValue ? "On" : "Off")
            Text(name).font(.system(.caption, weight: .medium)).foregroundStyle(value.wrappedValue ? .white : ControlStyle.muted).lineLimit(1).minimumScaleFactor(0.75)
                .onTapGesture { value.wrappedValue.toggle() }.accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
        .animation(Motion.of(Motion.key, reduceMotion), value: value.wrappedValue)
        .onChange(of: value.wrappedValue) { _, v in feel(v ? .fullStop : .tick); save(v) }
    }
}
