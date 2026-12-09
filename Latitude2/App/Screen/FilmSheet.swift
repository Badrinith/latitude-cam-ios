import LatitudeKit
import SwiftUI

/// The film, as the mockup: a glass sheet with the families as chips, the chosen family's stocks in a grid of swatches, the
/// 12 / 48 MP switch at the camera, and Use for this roll. A tap ticks a stock; Use loads it (see `CaptureModel.load`) and closes
/// the sheet, asking first where it must; using the roll's own film just closes it.
struct FilmSheet: View {
    /// The roll's film, ticked.
    let chosen: String
    /// Nil in a roll's mode: no 12 / 48 MP switch.
    let abilities: StillAbilities?
    let capture: CaptureModel?
    /// The question asked before a pick applies; a nil question applies it at once.
    let confirmation: (FilmStock) -> String?
    let pick: (FilmStock) async throws -> Void
    let onClose: () -> Void
    @State private var failure: String?
    @State private var pending: FilmStock?
    /// The family whose stocks are shown; the chosen film's to begin with.
    @State private var family: FilmFamily?
    /// The stock tapped, not yet used; the roll's film until one is.
    @State private var picked: String?
    /// At the camera: the viewfinder's scene developed in a film, for the swatches; nil elsewhere (the drawn sample).
    var live: ((FilmStock) async -> CGImage?)?
    @State private var looks: [String: CGImage] = [:]
    /// At the camera: the live meter reading, so each stock's latitude shows against the scene; nil elsewhere.
    var scene: (() -> MeterReading)?
    @State private var span: ClosedRange<Double>?
    @State private var lost = 0.0
    @Environment(\.colorScheme) private var scheme

    /// At the camera: a pick loads the film for the next frames.
    init(capture: CaptureModel, abilities: StillAbilities, live: ((FilmStock) async -> CGImage?)? = nil, scene: (() -> MeterReading)? = nil,
         onClose: @escaping () -> Void) {
        self.capture = capture; self.abilities = abilities; self.onClose = onClose; self.live = live; self.scene = scene
        chosen = capture.roll?.stockID ?? CaptureModel.firstStock
        confirmation = { Self.cameraQuestion($0, frame: capture.frame) }
        pick = { try await capture.load($0) }
    }

    /// At a roll: a pick asks `confirmation`, then changes every frame.
    init(rollFilm: String, confirmation: @escaping (FilmStock) -> String?, pick: @escaping (FilmStock) async throws -> Void,
         onClose: @escaping () -> Void) {
        capture = nil; abilities = nil; chosen = rollFilm; self.confirmation = confirmation; self.pick = pick; self.onClose = onClose
    }

    private var shownFamily: FilmFamily { family ?? FilmStock.stock(id: chosen).family }
    private var selection: String { picked ?? chosen }

    /// "ISO 200" from a stock named "Harvest 200"; nil for a name without a speed.
    static func speed(_ stock: FilmStock) -> String? {
        guard let last = stock.name.split(separator: " ").last, Int(last) != nil else { return nil }
        return "ISO \(last)"
    }

    var body: some View {
        page.sideStripHost()
            .task(id: shownFamily) {
                // The shown family's swatches, each the live scene in its film, refreshed one after another (a frame each) while up.
                guard let live else { return }
                let stocks = FilmStock.all.filter { $0.family == shownFamily }
                while !Task.isCancelled {
                    for stock in stocks {
                        let reading = scene?(); span = reading?.span(); lost = reading?.lost ?? 0
                        if let image = await live(stock) { looks[stock.id] = image }
                        if Task.isCancelled { return }
                    }
                    try? await Task.sleep(for: .milliseconds(60))
                }
            }
    }

    @ViewBuilder private var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Film").font(GalleryStyle.title).accessibilityAddTraits(.isHeader)
                    Text("\(FilmStock.all.count) STOCKS · IN THE STYLE OF, NOT A MATCH").galleryLabel().fixedSize(horizontal: false, vertical: true)   // wraps at large text, not cut short
                }
                Spacer(minLength: 8)
                BarGlyph(symbol: "xmark", label: "Close", action: onClose)
            }
            .padding(.horizontal, 20).padding(.top, 20)
            familyChips.padding(.top, 16).padding(.bottom, 14)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 12) {
                        ForEach(FilmStock.all.filter { $0.family == shownFamily }) { cell($0, on: $0.id == selection).id($0.id) }
                    }
                    .padding(.horizontal, 20).padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)
                .onAppear { proxy.scrollTo(selection, anchor: .center) }     // the ticked film is in view, even far down the grid
            }
            VStack(spacing: 12) {
                if let capture, let abilities { sizeSwitch(capture, abilities) }
                Button(action: use) {
                    Text("Use for this roll").font(.system(size: 17, weight: .semibold)).foregroundStyle(SettingsStyle.onAmber)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background { SettingsStyle.lit(.rect(cornerRadius: 22)) }
                        // In light mode amber on the background is only 1.55:1: a text-coloured edge as well.
                        .overlay { if scheme == .light { RoundedRectangle(cornerRadius: 22).strokeBorder(ControlStyle.text, lineWidth: ControlStyle.edge) } }
                        .contentShape(.rect(cornerRadius: 22))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Loads \(FilmStock.stock(id: selection).name).")
            }
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 16)
        }
        .foregroundStyle(ControlStyle.text)
        .presentationDetents([.fraction(0.72), .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(32)
        .confirmationDialog(pending.flatMap(confirmation) ?? "", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible) {
            Button(capture == nil ? "Change film" : "Start new roll") { if let stock = pending { choose(stock) } }
            Button("Cancel", role: .cancel) {}
        }
        #if DEBUG
        .task { if let id = ProcessInfo.processInfo.environment["LAT2_CONFIRM_STOCK"], capture == nil { pending = FilmStock.stock(id: id) } }
        #endif
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {}
    }

    private func choose(_ stock: FilmStock) {
        Task {
            do { try await pick(stock); onClose() }
            catch { failure = capture == nil ? "The film could not be changed. Try again." : ScreenText.filmNotLoaded }
        }
    }

    /// At the camera, a roll with frames ends when another film is loaded: asked first. An empty roll just changes.
    static func cameraQuestion(_ stock: FilmStock, frame: Int) -> String? {
        frame > 0 ? "Start a new roll on \(stock.name)? This roll keeps its film." : nil
    }

    /// Uses the ticked stock: the roll's own film just closes; another is asked about if it must be, then loaded.
    private func use() {
        let stock = FilmStock.stock(id: selection)
        if stock.id == chosen { onClose() } else if confirmation(stock) != nil { pending = stock } else { choose(stock) }
    }

    /// The families as glass chips with their counts; the shown one lit amber.
    private var familyChips: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(FilmFamily.allCases, id: \.self) { f in
                        let on = f == shownFamily, n = FilmStock.all.filter { $0.family == f }.count
                        Button { family = f } label: {
                            HStack(spacing: 6) {
                                Text(f.rawValue).font(.system(size: 15, weight: .semibold))
                                Text("\(n)").font(.system(size: 12, weight: .medium, design: .monospaced))
                                    .foregroundStyle(on ? SettingsStyle.onAmber : ControlStyle.muted)
                            }
                            .foregroundStyle(on ? SettingsStyle.onAmber : ControlStyle.text)
                            .padding(.horizontal, 16).frame(minHeight: 44).contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .instrumentGlass(in: .capsule, interactive: true, lit: on)
                        .id(f)
                        .accessibilityLabel("\(f.rawValue), \(n) stocks")
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .onAppear { proxy.scrollTo(shownFamily, anchor: .center) }
        }
    }

    /// A stock: its swatch on a plate, the name and the speed. The ticked one has a raised plate, a 2 pt amber edge and a check,
    /// so it is not told by colour alone.
    private func cell(_ stock: FilmStock, on: Bool) -> some View {
        Button { picked = stock.id } label: {
            VStack(spacing: 3) {
                Color.clear.aspectRatio(4 / 3, contentMode: .fit)
                    .overlay {
                        if let look = looks[stock.id] { Image(decorative: look, scale: 1).resizable().aspectRatio(contentMode: .fill) }
                        else { FilmSwatch(stock: stock) }
                    }
                    .clipShape(.rect(cornerRadius: 9))
                Text(stock.name).font(.system(size: 15, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                if let iso = Self.speed(stock) { Text(iso).galleryLabel().multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true) }   // wraps, not cut short
                if let span {
                    let band = stock.latitude()
                    if Fit(scene: span, film: band, lost: lost).fits { Text("FITS").galleryLabel() }
                    RangeBar(film: band, scene: span).padding(.horizontal, 6).padding(.top, 2)
                }
            }
            .padding(.horizontal, 5).padding(.top, 6).padding(.bottom, 8)
            .frame(minHeight: 44)
            .background { if on { RoundedRectangle(cornerRadius: 13, style: .continuous).fill(ControlStyle.plateRaised.opacity(0.6)) } }
            .overlay { if on { RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.amber, lineWidth: 2) } }
            .overlay(alignment: .topTrailing) { if on { CheckBadge().offset(x: -2, y: 2) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(stock.name), \(stock.character)")
        .accessibilityValue([stock.id == chosen ? "on this roll" : nil,
                             span.flatMap { Fit(scene: $0, film: stock.latitude(), lost: lost).fits ? "holds the whole scene" : nil }]
                                .compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private func sizeSwitch(_ capture: CaptureModel, _ abilities: StillAbilities) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                sizeKey(capture, "12 MP", .twelve, enabled: true)
                sizeKey(capture, "\(abilities.fullMegapixels > 12 ? abilities.fullMegapixels : 48) MP", .full, enabled: abilities.fullMegapixels > 12)
            }
            .padding(4)
            .instrumentGlass(in: .capsule)
            if abilities.fullMegapixels <= 12 {
                Text(Self.onlyTwelve).font(.footnote).foregroundStyle(GalleryStyle.quietColour).multilineTextAlignment(.center)
            }
        }
    }

    /// The same resolution as Settings: both write `Preferences.size` through the capture model.
    static let onlyTwelve = "This camera's largest is 12 MP."

    private func sizeKey(_ capture: CaptureModel, _ name: String, _ size: StillSize, enabled: Bool) -> some View {
        let on = capture.size == size
        return Button { capture.size = size } label: {
            Text(name).font(.system(size: 15, weight: .semibold))
                .foregroundStyle(on ? SettingsStyle.onAmber : ControlStyle.text.opacity(enabled ? 1 : 0.35))
                .frame(maxWidth: .infinity, minHeight: 44)
                .background { if on { SettingsStyle.lit(.capsule) } }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(name)
        .accessibilityHint(enabled ? "" : Self.onlyTwelve)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}


/// A film's latitude against the scene's range, on a scale from −9 to +7 stops: the film as an amber band, the scene as a thin line through it.
struct RangeBar: View {
    let film: ClosedRange<Double>, scene: ClosedRange<Double>
    private static let low = -9.0, high = 7.0

    var body: some View {
        Canvas { context, size in
            func x(_ stop: Double) -> Double { size.width * (min(max(stop, Self.low), Self.high) - Self.low) / (Self.high - Self.low) }
            context.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: size.height / 2), with: .color(ControlStyle.hairline))
            let band = Path(roundedRect: CGRect(x: x(film.lowerBound), y: 0, width: x(film.upperBound) - x(film.lowerBound), height: size.height),
                            cornerRadius: size.height / 2)
            context.fill(band, with: .color(Color.amber.opacity(0.35)))
            context.stroke(band, with: .color(.amber), lineWidth: 1)
            let bar = CGRect(x: x(scene.lowerBound), y: size.height / 2 - 1, width: max(2, x(scene.upperBound) - x(scene.lowerBound)), height: 2)
            context.fill(Path(roundedRect: bar, cornerRadius: 1), with: .color(ControlStyle.text.opacity(0.8)))
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}
