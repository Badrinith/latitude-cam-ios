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

/// What changes from one shoot to the next, in one short list; the rest is in Settings.
struct OptionsPanel: View {
    let capture: CaptureModel?, abilities: StillAbilities
    @Binding var hand: Hand
    /// The front-screen viewfinder, where the phone has a front screen to show it on; nil elsewhere.
    let front: Binding<Bool>?
    let openSettings: () -> Void, close: () -> Void
    @State private var timer = Preferences.timer
    @State private var bracket = Preferences.bracket
    @State private var peaking = Preferences.peaking
    @State private var grid = Preferences.grid
    @State private var warn = Preferences.warnClipping
    @State private var showsPhoto = Preferences.quickPreview
    @Environment(\.feel) private var feel

    var body: some View {
        BarrelPanel(title: "Menu", close: close) {
            VStack(spacing: 10) {
                if let capture {
                    BarrelSegments(label: "Format", options: [(.heif, "HEIF"), (.jpeg, "JPEG"), (.raw, "RAW"), (.rawJPEG, "RAW+J")], selection: Bindable(capture).format).arrives(0)
                    BarrelSegments(label: "Resolution", options: [(.twelve, "12 MP"), (.full, "\(max(48, abilities.fullMegapixels)) MP")],
                                   disabled: abilities.fullMegapixels > 12 ? [] : [.full], selection: Bindable(capture).size).arrives(1)
                }
                group {
                    choice("Self-timer", .timer, [(0, "Off"), (3, "3 s"), (10, "10 s")], $timer) { Preferences.timer = $0 }
                    line
                    choice("Bracket", .bracket, [(0, "Off"), (1, "±1"), (2, "±2")], $bracket) { Preferences.bracket = $0 }
                }
                .arrives(2)
                group {
                    toggle("Focus peaking", .peaking, $peaking) { Preferences.peaking = $0 }
                    line
                    toggle("Grid and level", .grid, $grid) { Preferences.grid = $0 }
                    line
                    toggle("Warn on lost highlights", .zebra, $warn) { Preferences.warnClipping = $0 }
                    line
                    toggle("Show each photo", .slide, $showsPhoto) { Preferences.quickPreview = $0 }
                    if let capture, abilities.depthCamera { line; toggle("Keep depth", .depth, Bindable(capture).keepDepth) { _ in } }
                    if let front {
                        line; toggle("Viewfinder on the front screen", .duo, front) { _ in }
                        line     // on a phone the shutter is in the middle for either hand
                        toggle("Left hand", .leftHand, Binding { hand == .left } set: { hand = $0 ? .left : .right }) { _ in Preferences.hand = hand }
                    }
                }
                .arrives(3)
                Button(action: openSettings) {
                    HStack(spacing: 12) { CameraMark(.settings, size: CameraMark.row).foregroundStyle(ControlStyle.muted); Text("Settings"); Spacer(); CameraMark(.forward, size: 18).foregroundStyle(Barrel.quiet) }
                        .font(.body).foregroundStyle(.white).padding(.horizontal, 14).frame(minHeight: ControlStyle.rowHeight).background(Color(hex: 0x0E0F10), in: .rect(cornerRadius: 14))
                }
                .buttonStyle(PressStyle(click: .keyClick)).arrives(4)
            }
        } foot: { BarrelAction(title: "Done", action: close) }
    }

    private var line: some View { Rectangle().fill(.white.opacity(0.09)).frame(height: 1).padding(.leading, 50) }
    private func group(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: 0, content: content).background(Color(hex: 0x0E0F10), in: .rect(cornerRadius: 14))
    }
    private func row(_ title: String, _ mark: Mark) -> some View {
        HStack(spacing: 12) { CameraMark(mark, size: CameraMark.row).foregroundStyle(ControlStyle.muted); Text(title).font(.body).foregroundStyle(.white) }
    }
    private func choice(_ title: String, _ mark: Mark, _ options: [(Int, String)], _ value: Binding<Int>, _ save: @escaping (Int) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            row(title, mark)
            BarrelSegments(label: title, options: options.map { (value: $0.0, title: $0.1) }, selection: value)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .onChange(of: value.wrappedValue) { _, v in save(v) }
    }
    private func toggle(_ title: String, _ mark: Mark, _ value: Binding<Bool>, _ save: @escaping (Bool) -> Void) -> some View {
        Toggle(isOn: value) { row(title, mark) }.tint(.amber).padding(.horizontal, 14).frame(minHeight: ControlStyle.rowHeight)
            .onChange(of: value.wrappedValue) { _, v in feel(v ? .fullStop : .tick); save(v) }
    }
}
