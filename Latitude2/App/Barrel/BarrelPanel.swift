import LatitudeKit
import SwiftUI

/// A panel by the thumb: its name and keys in one row, what scrolls, and its one action if it has one. It turns with the phone.
struct BarrelPanel<Content: View, Foot: View>: View {
    let title: String
    let close: () -> Void
    /// A key beside the close key.
    var key: (symbol: Mark, label: String, action: () -> Void)?
    /// Slides in over the content, which moves out of its way; nil when there is nothing more to ask.
    var over: AnyView?
    @ViewBuilder var content: Content
    @ViewBuilder var foot: Foot
    @Environment(\.drawerPull) private var pull
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isCovered = over != nil
        TurnedLayer {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 0) {
                    Text(title).font(Barrel.title(19)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(.rect)
                        .gesture(DragGesture(minimumDistance: 6, coordinateSpace: .global).onChanged { pull.moved($0.translation) }.onEnded { pull.ended($0.translation, $0.predictedEndTranslation) })
                        .accessibilityAddTraits(.isHeader)
                    if let key { BarrelIcon(symbol: key.symbol, label: key.label, action: key.action) }
                    BarrelIcon(symbol: .close, label: "Back to the camera", action: close)
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                ZStack(alignment: .topLeading) {
                    ScrollViewReader { proxy in
                        ScrollView { content }
                            .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
                            .environment(\.panelScroll, proxy)
                    }
                    .visualEffect { c, geo in c.offset(x: isCovered ? -geo.size.width : 0) }
                    .accessibilityHidden(isCovered)
                    if let over { over.transition(reduceMotion ? .opacity : .move(edge: .trailing)) }
                }
                .clipped()
                .animation(Motion.of(Motion.slide, reduceMotion), value: isCovered)
                foot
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
        Button(action: action) { Text(title).font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 14) }
            .buttonStyle(BarrelKeyStyle(lit: true, onPress: { feel(.keyClick) })).frame(height: ControlStyle.keySide)
    }
}

/// A panel's own key: a mark alone.
struct BarrelIcon: View {
    let symbol: Mark, label: String
    let action: () -> Void
    @Environment(\.feel) private var feel
    var body: some View {
        Button(action: action) { CameraMark(symbol, size: CameraMark.cell).foregroundStyle(.white).frame(width: 44, height: 44) }
            .buttonStyle(PressStyle(onPress: { feel(.keyClick) }))
            .accessibilityLabel(label).accessibilityShowsLargeContentViewer { Label { Text(label) } icon: { symbol.image } }
    }
}

/// A film: its cartridge, its name and what it is like.
struct Cartridge: View {
    let stock: FilmStock, loaded: Bool, picked: Bool
    var body: some View {
        HStack(spacing: 14) {
            FilmCan(stockID: stock.id).frame(width: 24, height: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(stock.name).font(.system(.callout, weight: .medium)).foregroundStyle(picked ? Color.amber : .white).lineLimit(1).minimumScaleFactor(0.7)
                Text(stock.character).font(.footnote).foregroundStyle(ControlStyle.muted).lineLimit(2).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            if picked { CameraMark(.check, size: 18).foregroundStyle(Color.amber) }
            else if loaded { Text("Loaded").font(.footnote).foregroundStyle(ControlStyle.muted) }
        }
        .frame(maxWidth: .infinity, minHeight: 52)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .contentShape(.rect)
    }
}

/// Every film, by family. A tap picks one.
struct FilmRack: View {
    let loaded: String
    @Binding var picked: String
    @Environment(\.feel) private var feel
    @Environment(\.panelScroll) private var scroll

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(FilmFamily.allCases, id: \.self) { family in
                Text(family.rawValue).font(.footnote).foregroundStyle(ControlStyle.muted).dynamicTypeSize(...DynamicTypeSize.accessibility2).padding(.top, family == FilmFamily.allCases.first ? 0 : 16).padding(.bottom, 4)
                    .accessibilityAddTraits(.isHeader)
                ForEach(FilmStock.all.filter { $0.family == family }) { stock in
                    Button { if picked != stock.id { feel(.fullStop); withAnimation(Motion.key) { picked = stock.id } } } label: {
                        Cartridge(stock: stock, loaded: stock.id == loaded, picked: stock.id == picked)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
            FilmRack(loaded: loaded, picked: $picked)
        } foot: {
            if picked != loaded {
                BarrelAction(title: asking ? "Start new roll" : "Load \(stock.name)") { if question != nil, !asking { asking = true } else { load(stock) } }
                    .transition(.opacity)
            }
        }
        .animation(Motion.of(Motion.slide, reduceMotion), value: picked != loaded)
        .onChange(of: picked) { _, id in preview(FilmStock.stock(id: id)) }
    }
}

/// What changes from one shoot to the next, all of it in sight: four rows of choices in one set of columns, and a mark for each thing that
/// is on or off. The rest is in Settings.
struct OptionsPanel: View {
    let capture: CaptureModel?, abilities: StillAbilities
    /// The front-screen viewfinder, where the phone has a front screen to show it on; nil elsewhere.
    let front: Binding<Bool>?
    let openSettings: () -> Void, close: () -> Void
    @State private var timer = Preferences.timer
    @State private var bracket = Preferences.bracket
    @State private var peaking = Preferences.peaking
    @State private var grid = Preferences.grid
    @State private var warn = Preferences.warnClipping
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDifferentiateWithoutColor) private var noColour

    var body: some View {
        BarrelPanel(title: "Menu", close: close, key: (.settings, "Settings", openSettings)) {
            VStack(spacing: 0) {
                if let capture {
                    @Bindable var capture = capture
                    ChoiceRow(name: "Format", options: [(StillFormat.heif, "HEIF"), (.jpeg, "JPEG"), (.raw, "RAW"), (.rawJPEG, "RAW+J")], selection: $capture.format)
                    ChoiceRow(name: "Size", label: "Resolution", options: [(StillSize.twelve, "12 MP"), (.full, "\(max(48, abilities.fullMegapixels)) MP")],
                              disabled: abilities.fullMegapixels > 12 ? [] : [.full], selection: $capture.size)
                }
                ChoiceRow(name: "Timer", label: "Self-timer", options: [(0, "Off"), (3, "3 s"), (10, "10 s")], selection: $timer)
                ChoiceRow(name: "Bracket", options: [(0, "Off"), (1, "±1"), (2, "±2")], selection: $bracket)
                HStack(alignment: .top, spacing: 0) {
                    toggle("Peaking", "Focus peaking", .peaking, $peaking) { Preferences.peaking = $0 }
                    toggle("Grid", "Grid and level", .grid, $grid) { Preferences.grid = $0 }
                    toggle("Clipping", "Warn on lost highlights", .zebra, $warn) { Preferences.warnClipping = $0 }
                    if let capture, abilities.depthCamera { toggle("Depth", "Keep depth", .depth, Bindable(capture).keepDepth) { _ in } }
                    if let front { toggle("Front", "Viewfinder on the front screen", .duo, front) { _ in } }
                }
                .padding(.top, 14)
            }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        } foot: { EmptyView() }
        .onChange(of: timer) { _, v in Preferences.timer = v }
        .onChange(of: bracket) { _, v in Preferences.bracket = v }
    }

    /// `name` stands under the mark; `label` says it in full.
    private func toggle(_ name: String, _ label: String, _ mark: Mark, _ value: Binding<Bool>, _ save: @escaping (Bool) -> Void) -> some View {
        let on = value.wrappedValue
        return Button { value.wrappedValue.toggle() } label: {
            VStack(spacing: 6) {
                CameraMark(mark)
                Text(name).font(.caption).lineLimit(1).minimumScaleFactor(0.75).underline(on && noColour)
            }
            .foregroundStyle(on ? Color.amber : ControlStyle.muted)
            .frame(maxWidth: .infinity, minHeight: 56).contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label).accessibilityValue(on ? "On" : "Off").accessibilityAddTraits([.isButton, .isToggle])
        .accessibilityShowsLargeContentViewer { Label { Text(label) } icon: { mark.image } }
        .animation(Motion.of(Motion.key, reduceMotion), value: on)
        .onChange(of: on) { _, v in feel(v ? .fullStop : .tick); save(v) }
    }
}

/// A name and its choices in plain words, in columns that line up from row to row; a line slides under the one chosen.
private struct ChoiceRow<Value: Hashable>: View {
    let name: String
    var label: String?
    let options: [(value: Value, title: String)]
    var disabled: Set<Value> = []
    @Binding var selection: Value
    @Namespace private var space
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(name: String, label: String? = nil, options: [(Value, String)], disabled: Set<Value> = [], selection: Binding<Value>) {
        self.name = name; self.label = label; self.options = options.map { (value: $0.0, title: $0.1) }; self.disabled = disabled; _selection = selection
    }

    var body: some View {
        HStack(spacing: 0) {
            Text(name).font(.subheadline).foregroundStyle(ControlStyle.muted).lineLimit(1).minimumScaleFactor(0.7)
                .frame(width: 66, alignment: .leading).accessibilityHidden(true)
            ForEach(options, id: \.value) { o in
                let on = o.value == selection, off = disabled.contains(o.value)
                Button { choose(o.value) } label: {
                    Text(o.title).font(Barrel.title(15)).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(on ? Color.amber : .white)
                        .overlay(alignment: .bottom) { if on { Capsule().fill(Color.amber).frame(height: 2).offset(y: 6).matchedGeometryEffect(id: "on", in: space) } }
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(off).opacity(off ? 0.35 : 1)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            // Four columns in every row, so the choices stand under one another.
            ForEach(options.count..<4, id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
        }
        .accessibilityElement(children: .contain).accessibilityLabel(label ?? name)
    }

    private func choose(_ value: Value) {
        guard value != selection else { return }
        feel(.fullStop)
        withAnimation(Motion.of(Motion.slide, reduceMotion)) { selection = value }
    }
}
