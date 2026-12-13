import LatitudeKit
import SwiftUI

/// The film, as the one-look board: a smoked sheet with the families as capsule keys, the stocks as rows on one plate (each
/// with its fit to the scene metered now, at the camera), the 12 / 48 MP switch at the camera, and Use for this roll. A tap ticks a stock; Use loads it (see `CaptureModel.load`) and closes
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
    /// The family whose stocks are shown; nil for all of them.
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

    private var shownStocks: [FilmStock] { family.map { f in FilmStock.all.filter { $0.family == f } } ?? FilmStock.all }
    private var selection: String { picked ?? chosen }

    /// "ISO 200" from the stock id "harvest-200"; nil for an id without a speed. A modelled stock reads the real film's speed
    /// from its name's last word ("… 400H" is ISO 400), falling back to the id when that word has no number.
    static func speed(_ stock: FilmStock) -> String? {
        if stock.isModelled, let word = stock.name.split(separator: " ").last {
            let digits = word.prefix { $0.isNumber }
            if !digits.isEmpty { return "ISO \(digits)" }
        }
        guard let last = stock.id.split(separator: "-").last, Int(last) != nil else { return nil }
        return "ISO \(last)"
    }

    /// A row's second line: "COLOUR NEGATIVE · [11]", the bracket the film's latitude in whole stops.
    static func caption(_ stock: FilmStock) -> String {
        let band = stock.latitude()
        return "\(stock.family.rawValue) · [\(Int((band.upperBound - band.lowerBound).rounded()))]".uppercased()
    }

    /// Stops to the nearest third: "1", "⅓", "2⅔".
    static func thirds(_ stops: Double) -> String {
        let n = Int((stops * 3).rounded()), whole = n / 3, part = ["", "⅓", "⅔"][n % 3]
        return whole > 0 || part.isEmpty ? "\(whole)\(part)" : part
    }

    /// The fit, in Mono beside the glyph: FITS, the stops the scene runs past the film ("+1 OVER", "−⅔ UNDER"), or LOST when
    /// the sensor itself clipped, which no film brings back.
    static func fitText(_ fit: Fit) -> String {
        if fit.fits { return "FITS" }
        if fit.inRange { return "LOST" }
        return fit.over >= fit.under ? "+\(thirds(fit.over)) OVER" : "\u{2212}\(thirds(fit.under)) UNDER"
    }

    var body: some View {
        page
            .task(id: family) {
                // The shown stocks' swatches, each the live scene in its film, refreshed one after another (a frame each) while up.
                guard let live else { return }
                let stocks = shownStocks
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

    private var caption: String {
        if let span { return "Scene \(Int((span.upperBound - span.lowerBound).rounded())) st · metered now" }
        return Self.countLine(FilmStock.all)
    }

    static func countLine(_ stocks: [FilmStock]) -> String {
        let m = stocks.filter(\.isModelled).count
        return m > 0 ? "\(stocks.count) stocks · \(m) modelled on their film, the rest in the style of"
                     : "\(stocks.count) stocks · in the style of, not a match"
    }

    @ViewBuilder private var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetRail(title: "Film", caption: caption, close: onClose)
            familyChips.padding(.top, 14).padding(.bottom, 12)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(shownStocks.enumerated()), id: \.element.id) { i, stock in
                            if i > 0 { Rectangle().fill(ControlStyle.hairline).frame(height: 1).padding(.horizontal, 2) }
                            row(stock, on: stock.id == selection).id(stock.id)
                        }
                    }
                    .plate(.rect(cornerRadius: 22))
                    .padding(.horizontal, 16).padding(.vertical, 2)
                }
                .scrollIndicators(.hidden)
                .onAppear { proxy.scrollTo(selection, anchor: .center) }     // the ticked film is in view, even far down the list
            }
            VStack(spacing: 12) {
                if let capture, let abilities { sizeSwitch(capture, abilities) }
                CapsuleKey(title: "Use for this roll", lit: true, fill: true, action: use)
                    .accessibilityHint("Loads \(FilmStock.stock(id: selection).name).")
            }
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 16)
        }
        .foregroundStyle(ControlStyle.text)
        .presentationDetents([.fraction(0.72), .large])
        .smokedSheet()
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

    /// All, then the families, as capsule keys; the shown one lit.
    private var familyChips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip("All", count: FilmStock.all.count, on: family == nil) { family = nil }
                ForEach(FilmFamily.allCases, id: \.self) { f in
                    chip(f.rawValue, count: FilmStock.all.filter { $0.family == f }.count, on: f == family) { family = f }
                }
            }
        }
        .scrollIndicators(.hidden)
        // Outside the scroll view, so the chips stop at the list's edges; inside, they ran on under the Duo's side strip.
        .padding(.horizontal, 16)
    }

    private func chip(_ title: String, count: Int, on: Bool, action: @escaping () -> Void) -> some View {
        CapsuleKey(title: title, lit: on, action: action)
            .accessibilityLabel("\(title), \(count) stocks")
    }

    /// A stock as a 64 pt row: its swatch, the name over its caption, and with a metered scene its fit: the white bar the scene,
    /// the amber bracket the film, red what runs past, and FITS or the stops over in Mono. The ticked one is the selected plate.
    private func row(_ stock: FilmStock, on: Bool) -> some View {
        let fit = span.map { Fit(scene: $0, film: stock.latitude(), lost: lost) }
        return Button { picked = stock.id } label: {
            HStack(spacing: 12) {
                Color.clear.frame(width: 40, height: 40)
                    .overlay {
                        if let look = looks[stock.id] { Image(decorative: look, scale: 1).resizable().aspectRatio(contentMode: .fill) }
                        else { FilmSwatch(stock: stock) }
                    }
                    .clipShape(.rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 3) {
                    Text(stock.name).font(.body.weight(on ? .semibold : .regular)).lineLimit(2).minimumScaleFactor(0.8)
                    Text(Self.caption(stock)).font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(0.5)
                        .foregroundStyle(ControlStyle.muted).lineLimit(2).minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let fit {
                    VStack(alignment: .trailing, spacing: 4) {
                        FitGlyph(fit: fit).frame(width: 64, height: 16)
                        Text(Self.fitText(fit)).font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(fit.fits ? Color.amberText : .red)
                    }
                }
                Color.clear.frame(width: 20, height: 1)     // the check's place, so the fit does not move when ticked
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .frame(minHeight: 64)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .selectedPlate(on, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(stock.name), \(stock.character)")
        .accessibilityValue([stock.id == chosen ? "on this roll" : nil,
                             fit.map { $0.fits ? "holds the whole scene" : Self.fitText($0).lowercased() }]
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


/// A stock's fit to the metered scene, as the board draws it: the scene a white bar, the film an amber bracket under it, and in
/// red the part of the scene that runs past the film. The scale spans both, so a small miss still shows.
struct FitGlyph: View {
    let fit: Fit

    var body: some View {
        Canvas { context, size in
            let lo = min(fit.scene.lowerBound, fit.film.lowerBound), hi = max(fit.scene.upperBound, fit.film.upperBound)
            func x(_ s: Double) -> Double { 3 + (s - lo) / max(hi - lo, 0.01) * (size.width - 6) }
            func bar(_ a: Double, _ b: Double, _ c: Color) {
                guard b > a else { return }
                context.fill(Path(roundedRect: CGRect(x: x(a), y: 4, width: max(2, x(b) - x(a)), height: 3), cornerRadius: 1), with: .color(c))
            }
            bar(fit.scene.lowerBound, fit.scene.upperBound, ControlStyle.text)
            if fit.over > 0 { bar(fit.film.upperBound, fit.scene.upperBound, .red) }
            if fit.under > 0 { bar(fit.scene.lowerBound, fit.film.lowerBound, .red) }
            var bracket = Path()
            bracket.move(to: CGPoint(x: x(fit.film.lowerBound), y: 9)); bracket.addLine(to: CGPoint(x: x(fit.film.lowerBound), y: size.height - 1))
            bracket.addLine(to: CGPoint(x: x(fit.film.upperBound), y: size.height - 1)); bracket.addLine(to: CGPoint(x: x(fit.film.upperBound), y: 9))
            context.stroke(bracket, with: .color(.amber), lineWidth: 2)
        }
        .accessibilityHidden(true)
    }
}
