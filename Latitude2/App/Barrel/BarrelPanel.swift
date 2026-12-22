import LatitudeKit
import SwiftUI

/// A panel by the thumb: a title, what scrolls, and one row of keys at the foot. It turns with the phone.
struct BarrelPanel<Content: View, Foot: View>: View {
    let title: String
    let close: () -> Void
    @ViewBuilder var content: Content
    @ViewBuilder var foot: Foot

    var body: some View {
        TurnedLayer {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(Barrel.title(30)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 4)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .accessibilityAddTraits(.isHeader)
                ScrollViewReader { proxy in
                    ScrollView { content }
                        .scrollIndicators(.hidden).clipShape(.rect(cornerRadius: 14))
                        .environment(\.panelScroll, proxy)
                }
                HStack(spacing: 10) { foot; BarrelIcon(symbol: "chevron.left", label: "Back to the camera", action: close) }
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
        Button(action: action) { Text(title).font(.system(size: 17, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 14) }
            .buttonStyle(BarrelKeyStyle(lit: true, onPress: { feel(.keyClick) })).frame(height: 48)
    }
}

/// A round 48 pt key with a glyph.
struct BarrelIcon: View {
    let symbol: String, label: String
    var lit = false
    let action: () -> Void
    @Environment(\.feel) private var feel
    var body: some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 19, weight: .semibold)) }
            .buttonStyle(BarrelKeyStyle(lit: lit, onPress: { feel(.keyClick) })).frame(width: 48, height: 48)
            .accessibilityLabel(label).accessibilityShowsLargeContentViewer { Label(label, systemImage: symbol) }
    }
}

/// One of a few choices side by side; the chosen one stands up as metal.
struct BarrelSegments<Value: Hashable>: View {
    let label: String
    let options: [(value: Value, title: String)]
    var disabled: Set<Value> = []
    @Binding var selection: Value
    @Namespace private var space
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { o in
                let on = o.value == selection
                Button { if !on { feel(.fullStop); withAnimation(Motion.of(Motion.slide, reduceMotion)) { selection = o.value } } } label: {
                    Text(o.title).font(.system(size: 15, weight: on ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(on ? .white : Barrel.quiet)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background { if on { RoundedRectangle(cornerRadius: 10).fill(LinearGradient(colors: [Color(hex: 0x5B5E62), Color(hex: 0x3A3C3F)], startPoint: .top, endPoint: .bottom)).matchedGeometryEffect(id: "on", in: space) } }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(disabled.contains(o.value)).opacity(disabled.contains(o.value) ? 0.4 : 1)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Color(hex: 0x141517), in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .contain).accessibilityLabel(label)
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
                if picked { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.amber).frame(width: 28, height: 28).background(Barrel.ink, in: .circle) }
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
                    Button { if picked != stock.id { feel(.fullStop); withAnimation(Motion.key) { picked = stock.id } } } label: { Cartridge(stock: stock, loaded: stock.id == loaded, picked: stock.id == picked) }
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
        BarrelPanel(title: "Films", close: { if asking { asking = false } else { close() } }) {
            if asking, let question {
                VStack(alignment: .leading, spacing: 14) {
                    Cartridge(stock: stock, loaded: false, picked: true)
                    Text(question).font(.body).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 6)
            } else {
                FilmRack(loaded: loaded, picked: $picked)
            }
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
                    BarrelSegments(label: "Format", options: [(.heif, "HEIF"), (.jpeg, "JPEG"), (.raw, "RAW"), (.rawJPEG, "RAW+J")], selection: Bindable(capture).format)
                    BarrelSegments(label: "Resolution", options: [(.twelve, "12 MP"), (.full, "\(max(48, abilities.fullMegapixels)) MP")],
                                   disabled: abilities.fullMegapixels > 12 ? [] : [.full], selection: Bindable(capture).size)
                }
                group {
                    choice("Self-timer", "timer", [(0, "Off"), (3, "3 s"), (10, "10 s")], $timer) { Preferences.timer = $0 }
                    line
                    choice("Bracket", "plus.forwardslash.minus", [(0, "Off"), (1, "±1"), (2, "±2")], $bracket) { Preferences.bracket = $0 }
                }
                group {
                    toggle("Focus peaking", "dot.viewfinder", $peaking) { Preferences.peaking = $0 }
                    line
                    toggle("Grid and level", "squareshape.split.3x3", $grid) { Preferences.grid = $0 }
                    line
                    toggle("Warn on lost highlights", "sun.max.trianglebadge.exclamationmark", $warn) { Preferences.warnClipping = $0 }
                    line
                    toggle("Show each photo", "play.rectangle", $showsPhoto) { Preferences.quickPreview = $0 }
                    if let capture, abilities.depthCamera { line; toggle("Keep depth", "cube", Bindable(capture).keepDepth) { _ in } }
                    if let front {
                        line; toggle("Viewfinder on the front screen", "rectangle.portrait.on.rectangle.portrait", front) { _ in }
                        line     // on a phone the shutter is in the middle for either hand
                        toggle("Left hand", "hand.raised", Binding { hand == .left } set: { hand = $0 ? .left : .right }) { _ in Preferences.hand = hand }
                    }
                }
                Button(action: openSettings) {
                    HStack(spacing: 10) { CameraMark("gearshape", size: 17, weight: .medium).foregroundStyle(Barrel.quiet).frame(width: 26); Text("Settings"); Spacer(); Image(systemName: "chevron.right").foregroundStyle(Barrel.quiet) }
                        .font(.body).foregroundStyle(.white).padding(.horizontal, 14).frame(minHeight: 50).background(Color(hex: 0x141517), in: .rect(cornerRadius: 14))
                }
                .buttonStyle(PressStyle(click: .keyClick))
            }
        } foot: { BarrelAction(title: "Done", action: close) }
    }

    private var line: some View { Rectangle().fill(.white.opacity(0.09)).frame(height: 1).padding(.leading, 50) }
    private func group(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: 0, content: content).background(Color(hex: 0x141517), in: .rect(cornerRadius: 14))
    }
    private func row(_ title: String, _ mark: String) -> some View {
        HStack(spacing: 10) { CameraMark(mark, size: 17, weight: .medium).foregroundStyle(Barrel.quiet).frame(width: 26).accessibilityHidden(true); Text(title).font(.body).foregroundStyle(.white) }
    }
    private func choice(_ title: String, _ mark: String, _ options: [(Int, String)], _ value: Binding<Int>, _ save: @escaping (Int) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            row(title, mark)
            BarrelSegments(label: title, options: options.map { (value: $0.0, title: $0.1) }, selection: value)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .onChange(of: value.wrappedValue) { _, v in save(v) }
    }
    private func toggle(_ title: String, _ mark: String, _ value: Binding<Bool>, _ save: @escaping (Bool) -> Void) -> some View {
        Toggle(isOn: value) { row(title, mark) }.tint(.amber).padding(.horizontal, 14).frame(minHeight: 50)
            .onChange(of: value.wrappedValue) { _, v in feel(v ? .fullStop : .tick); save(v) }
    }
}
