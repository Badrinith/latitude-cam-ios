import LatitudeKit
import SwiftUI

/// A frame's negative as a stack of layers: what is kept, what it weighs, which can go, and which one the frame develops from.
struct NegativeSheet: View {
    struct Plate: Identifiable, Equatable {
        let layer: Layer?              // nil is the recipe plate
        let title: String
        let kind: String?              // what the layer is: "Bayer DNG, 12 MP"
        let bytes: Int64?
        let note: String?
        let canSwitchOff: Bool
        let present: Bool
        var id: String { layer?.rawValue ?? "recipe" }
    }

    static let deleteMessage = "This frame keeps its other layers. This can't be undone."
    static func deleteTitle(_ p: Plate) -> String { "Delete the \(p.title)?" }
    static let importedLine = "Imported from Photos"
    /// The lines under the layers about where the frame came from: its import, then a processed negative's limit.
    static func sourceLines(_ n: Negative) -> [String] {
        (n.imported != nil ? [importedLine] : []) + (n.processed ? [processedLine] : [])
    }
    /// "In Photos" or not; nil for an imported frame never saved, whose source line already says it came from Photos.
    static func inPhotosLine(_ n: Negative, inPhotos: Bool) -> String? {
        n.imported != nil && n.photosAssetID == nil ? nil : inPhotos ? "In Photos" : "Not in Photos"
    }
    static let processedLine = "Processed negative: the camera's own photo, with less room to change."
    /// The measured colour error of a frame's RAW profile as the app words it, one decimal in the reader's locale.
    static func profileLine(_ p: CameraProfile?, locale: Locale = .current) -> String {
        guard let p else { return "Colour profile: not calibrated" }
        return "Colour profile: \(figure(p, locale: locale, delta: "ΔE"))"
    }
    /// What VoiceOver reads: "ΔE" spelled out.
    static func profileSpoken(_ p: CameraProfile?, locale: Locale = .current) -> String {
        guard let p else { return "Colour profile, not calibrated" }
        return "Colour profile, \(figure(p, locale: locale, delta: "Delta E"))"
    }
    static func figure(_ p: CameraProfile, locale: Locale = .current, delta: String = "ΔE") -> String {
        func n(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(1)).locale(locale)) }
        return "\(delta) \(n(p.meanDeltaE)) average, \(n(p.worstDeltaE)) worst"
    }
    /// The colour lookup restarts when the sheet moves to another frame, even one with the same layers.
    struct ColourKey: Hashable { let id: UUID, layers: Set<Layer>, source: Source }
    static func colourKey(id: UUID, layers: Set<Layer>, source: Source) -> ColourKey { ColourKey(id: id, layers: layers, source: source) }
    static let neverChanged = "The negative is never changed. Developing again makes a new photo with any film."

    /// The films whose latitude, at this frame's exposure, push and whites, holds the frame's whole range: developing again in one of
    /// them brings back what this print shows past its film. A frame clipped at the sensor has lost that light for every film.
    static func holds(_ span: ClosedRange<Double>, recipe: Recipe, lost: Double = 0) -> String {
        let names = FilmStock.all.filter { stock in
            var r = recipe; r.film.stockID = stock.id; r.film.strength = 1
            return Fit(scene: span, film: r.latitude, lost: lost).fits
        }.map(\.name)
        return names.isEmpty ? "No film holds this frame's whole range." : "Holds this frame: " + names.joined(separator: ", ")
    }

    static func name(_ s: Source) -> String {
        switch s { case .sensorRAW: "Sensor RAW"; case .proRAW: "ProRAW 48 MP"; case .processed: "Camera photo" }
    }

    /// "Frame 12, Roll 04, 96 MB"
    static func caption(frame: Int, roll: String, bytes: Int64?) -> String {
        (["Frame \(String(format: "%02d", frame))", roll]
            + (bytes.map { [ByteCountFormatter.string(fromByteCount: $0, countStyle: .file)] } ?? [])).joined(separator: ", ")
    }

    /// The plate's second line: what the layer is and its size, or why it is not there.
    static func detail(_ p: Plate) -> String {
        guard p.present else { return p.note ?? "" }
        let size = p.bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
        return ([p.kind, size].compactMap { $0 } + (p.note.map { [$0] } ?? [])).joined(separator: ". ")
    }

    static func plates(for n: Negative, bytes: [Layer: Int64]) -> [Plate] {
        let images: [Layer] = [.proRAW, .sensorRAW, .processed].filter(n.layers.contains)
        func image(_ layer: Layer, _ title: String, _ kind: String) -> Plate {
            let here = n.layers.contains(layer)
            let last = here && images.count == 1
            return Plate(layer: layer, title: title, kind: kind, bytes: here ? bytes[layer] : nil,
                         note: here ? (last ? "A frame keeps at least one picture." : nil) : "Not recorded for this frame.",
                         canSwitchOff: here && !last, present: here)
        }
        let unrecorded = "Film-Prograph doesn't record this yet."
        var plates = [image(.sensorRAW, "Sensor RAW", "Bayer DNG, 12 MP"),
                      image(.proRAW, "ProRAW 48 MP", "Linear DNG, merged by Apple")]
        if n.layers.contains(.processed) { plates.append(image(.processed, "Camera photo", "Processed by Apple")) }
        // Depth is never a frame's last layer: a picture always stays beside it.
        let depth = n.layers.contains(.depth)
        plates += [Plate(layer: .depth, title: "Depth", kind: "Disparity, 1× lens", bytes: depth ? bytes[.depth] : nil,
                         note: depth ? nil : "Not recorded for this frame.", canSwitchOff: depth, present: depth),
                   Plate(layer: .gainMap, title: "HDR gain map", kind: nil, bytes: nil, note: unrecorded, canSwitchOff: false, present: false),
                   Plate(layer: nil, title: "Recipe", kind: "The look, as text", bytes: nil, note: nil, canSwitchOff: false, present: true)]
        return plates
    }

    let model: GalleryModel, id: UUID
    @State private var loaded: [Layer: Int64]?     // nil until the sizes are read
    @State private var reading: MeterReading?      // the frame's own, from its negative; nil until read
    @State private var colour: CameraProfile??     // nil until read (and for a processed-only frame); then the best RAW's profile, if any
    @State private var doomed: Plate?
    @State private var failure: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.closePane) private var closePane     // set when it is shown in the open Duo's right pane

    private func close() { if let closePane { closePane() } else { dismiss() } }

    private var place: (roll: GalleryRoll, number: Int, negative: Negative)? {
        for roll in model.rolls { if let i = roll.frames.firstIndex(where: { $0.id == id }) { return (roll, i + 1, roll.frames[i]) } }
        return nil
    }

    var body: some View {
        // Pushed in the gallery's stack (FrameViewer's link), it is drawn as the sheet the board shows: a smoked glass panel
        // with 34 pt top corners rising from the page, its own grabber and Close in its rail.
        page
            .padding(.top, 10)
            .background {
                UnevenRoundedRectangle(topLeadingRadius: 34, topTrailingRadius: 34, style: .continuous)
                    .fill(SheetChrome.glass).ignoresSafeArea(edges: .bottom)
            }
            .padding(.top, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
    }

    @ViewBuilder private var page: some View {
        Group {
            if case let (roll, number, n)? = place {
                let bytes = loaded ?? [:]
                VStack(spacing: 0) {
                    SheetRail(title: "The negative", caption: Self.caption(frame: number, roll: roll.title, bytes: loaded.map { $0.values.reduce(0, +) }),
                              close: close)
                        .frame(maxWidth: 592)      // the 560 pt plates below and their margins
                    ScrollView {
                        content(n, bytes: bytes).frame(maxWidth: 560).padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 16)
                            .frame(maxWidth: .infinity)
                    }
                    .scrollIndicators(.hidden)
                    footer(n).frame(maxWidth: 560).padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 12)
                }
                .task(id: n.layers) { loaded = await model.layerBytes(of: id) }
                .task(id: Self.colourKey(id: id, layers: n.layers, source: Source.chosen(for: n))) {
                    // Processed files are never profiled, so a frame developed from its processed layer shows no line.
                    colour = nil
                    guard Source.chosen(for: n) != .processed else { return }
                    let read = await model.colourProfile(of: id)
                    if !Task.isCancelled { colour = .some(read) }
                }
                .task(id: Source.chosen(for: n)) { reading = await model.reading(of: id) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: model.loaded && place == nil) { _, gone in if gone { close() } }
        .confirmationDialog(doomed.map(Self.deleteTitle) ?? "", isPresented: Binding(get: { doomed != nil }, set: { if !$0 { doomed = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) { if let l = doomed?.layer { remove(l) } }
        } message: { Text(Self.deleteMessage) }
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    /// "Harvest 200 holds 11 stops": the bracket's name, the film's latitude to the nearest stop.
    static func bracket(_ film: FilmStock, band: ClosedRange<Double>) -> String {
        "\(film.name) holds \(Int((band.upperBound - band.lowerBound).rounded())) stops"
    }

    private func content(_ n: Negative, bytes: [Layer: Int64]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let reading, let span = reading.span() {
                let film = FilmStock.stock(id: n.recipe.film.stockID)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("What the sensor kept").galleryLabel()
                        Spacer(minLength: 8)
                        if let lost = ScreenText.lostPercent(reading.lost) {
                            Text("Lost \(lost)").font(.footnote.weight(.semibold)).foregroundStyle(.red)
                        }
                    }
                    Histogram(reading: reading, band: n.recipe.latitude)
                        .accessibilityElement()
                        .accessibilityLabel("This frame's light")
                        .accessibilityValue(MeterView.words(reading, band: n.recipe.latitude, film: film.name))
                    Text(Self.bracket(film, band: n.recipe.latitude)).font(.footnote.weight(.semibold))
                        .foregroundStyle(ControlStyle.text).frame(maxWidth: .infinity)
                    Text(Self.holds(span, recipe: n.recipe, lost: reading.lost)).font(.caption).foregroundStyle(ControlStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
                .plate(.rect(cornerRadius: 22))
                .padding(.bottom, 18)
            }
            Text("Layers").galleryLabel().padding(.horizontal, 12).padding(.bottom, 8)
            VStack(spacing: 0) {
                ForEach(Array(Self.plates(for: n, bytes: bytes).enumerated()), id: \.element.id) { i, p in
                    if i > 0 { Rectangle().fill(ControlStyle.hairline).frame(height: 1) }
                    layerRow(p)
                }
            }
            .plate(.rect(cornerRadius: 22))
            if let colour {
                Text(Self.profileLine(colour)).font(.subheadline).foregroundStyle(ControlStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12).padding(.top, 12)
                    .accessibilityLabel(Self.profileSpoken(colour))
            }
            ForEach(Self.sourceLines(n), id: \.self) { line in
                Text(line).font(.subheadline).foregroundStyle(ControlStyle.muted).padding(.horizontal, 12).padding(.top, 12)
            }
            Text(Self.neverChanged).font(.subheadline).foregroundStyle(ControlStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12).padding(.top, 12)
        }
    }

    /// In Photos, said; Develop again, the sheet's one lit capsule, offers the layers the frame can develop from.
    private func footer(_ n: Negative) -> some View {
        let sources = [Source.sensorRAW, .proRAW, .processed].filter { n.layers.contains($0.layer) }
        let chosen = Source.chosen(for: n)
        return HStack(spacing: 12) {
            if let line = Self.inPhotosLine(n, inPhotos: model.inPhotos(n)) {
                Text(line).font(.body.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                    .foregroundStyle(ControlStyle.text)
                    .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: ControlStyle.keySide)
                    .keyMetal(in: .capsule)
            }
            Menu {
                Picker("Develop from", selection: Binding(get: { chosen }, set: { if $0 != chosen { ControlHaptics.shared.play(.fullStop); develop($0) } })) {
                    ForEach(sources, id: \.self) { Text(Self.name($0)).tag($0) }
                }
            } label: {
                Text("Develop again").font(.body.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                    .foregroundStyle(Color.onAccent)
                    .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: ControlStyle.keySide)
                    .contentShape(.capsule)
            }
            .buttonStyle(PressStyle(click: .tick))
            .keyMetal(in: .capsule, interactive: true, lit: true)
            .accessibilityValue("From \(Self.name(chosen))")
            .accessibilityHint("Chooses the layer the frame develops from.")
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private func layerRow(_ p: Plate) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(p.title).font(.body).foregroundStyle(p.present ? ControlStyle.text : ControlStyle.muted)
                Text(Self.detail(p)).galleryLabel().fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if p.present && p.layer != nil {
                // A kept layer is on; switching it off asks first. A layer that can't go stays lit, as the board draws it,
                // but takes no touch (a disabled toggle would grey the red); its line says why.
                Toggle(p.title, isOn: Binding(get: { doomed?.id != p.id }, set: { if !$0, p.canSwitchOff { ControlHaptics.shared.play(.tick); doomed = p } }))
                    .labelsHidden().tint(.accent)
                    .allowsHitTesting(p.canSwitchOff)
                    .accessibilityHint(p.canSwitchOff ? "" : "This layer can't be removed.")
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
        .frame(minHeight: 60)
        .accessibilityElement(children: .combine)
    }

    private func develop(_ s: Source) {
        Task { do { try await model.developFrom(s, for: id); ControlHaptics.shared.play(.lockBump) } catch { ControlHaptics.shared.play(.refused); failure = "The frame could not be changed." } }
    }

    private func remove(_ l: Layer) {
        Task { do { try await model.deleteLayer(l, of: id); ControlHaptics.shared.play(.lockBump) } catch { ControlHaptics.shared.play(.refused); failure = "The layer could not be deleted." } }
    }
}

/// The one-look sheets' chrome: smoked glass under 34 pt top corners; `SheetRail` draws the grabber.
enum SheetChrome {
    static let glass = Color(hex: 0x121212)
}

extension View {
    /// A system sheet in the one-look chrome. In the open Duo's right pane these settings do nothing; the pane is dark already.
    func smokedSheet() -> some View {
        presentationBackground { Rectangle().fill(.ultraThinMaterial).overlay(SheetChrome.glass.opacity(0.8)) }
            .presentationCornerRadius(34)
            .presentationDragIndicator(.hidden)
    }
}

/// The mockup's segmented control: options on a raised plate, the chosen one lit red.
struct Segmented<Option: Hashable>: View {
    let options: [Option], selected: Option
    let title: (Option) -> String
    var spoken: ((Option) -> String)?          // the whole name, where the title is short for it
    var enabled: (Option) -> Bool = { _ in true }
    var hint: (Option) -> String = { _ in "" }
    let choose: (Option) -> Void
    @Namespace private var space
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 3) {
            ForEach(options, id: \.self) { o in
                let on = o == selected
                Button { if !on { feel(.fullStop); withAnimation(Motion.of(Motion.slide, reduceMotion)) { choose(o) } } } label: {
                    Text(title(o)).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(on ? Color.onAccent : ControlStyle.text)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .matchedGeometryEffect(id: o, in: space)
                        .contentShape(.rect)
                }
                .buttonStyle(PressStyle())
                .disabled(!enabled(o))
                .opacity(enabled(o) ? 1 : 0.4)
                .accessibilityLabel((spoken ?? title)(o))
                .accessibilityHint(hint(o))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        // One plate under all the labels, so it passes beneath them.
        .background { RoundedRectangle(cornerRadius: 13).fill(Barrel.face(lit: true)).matchedGeometryEffect(id: selected, in: space, isSource: false) }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 16).fill(ControlStyle.plateRaised))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(ControlStyle.hairline, lineWidth: 1))
    }
}

/// A frame's histogram as the meter draws it, on its side: one bar a stop from −8 to +6, each as tall as its share, coloured by the
/// film's band and the sensor's limit; the band as a red bracket under the bars, and a dashed red line at the limit.
private struct Histogram: View {
    let reading: MeterReading, band: ClosedRange<Double>

    var body: some View {
        let top = MeterView.top, bottom = MeterView.bottom, stops = Int(top - bottom), per = MeterReading.binsPerStop
        let shares = (0..<stops).map { s in reading.bins.dropFirst(s * per).prefix(per).reduce(0, +) }
        Canvas { context, size in
            let base = size.height - 6, pitch = size.width / Double(stops), largest = Double(shares.max() ?? 0), limit = LiveMeter.limit
            func x(_ stop: Double) -> Double { size.width * (min(max(stop, bottom), top) - bottom) / (top - bottom) }
            if largest > 0 {
                for (i, share) in shares.enumerated() where share > 0 {
                    let stop = bottom + Double(i) + 0.5, h = max(3, Double(share) / largest * (base - 2))
                    MeterView.bar(CGRect(x: x(stop) - pitch * 0.35, y: base - h, width: pitch * 0.7, height: h), stop: stop, band: band, limit: limit, in: context)
                }
            }
            var bracket = Path()
            bracket.move(to: CGPoint(x: x(band.lowerBound), y: base - 2)); bracket.addLine(to: CGPoint(x: x(band.lowerBound), y: size.height - 1))
            bracket.addLine(to: CGPoint(x: x(band.upperBound), y: size.height - 1)); bracket.addLine(to: CGPoint(x: x(band.upperBound), y: base - 2))
            context.stroke(bracket, with: .color(.accent), lineWidth: 1.5)
            var line = Path()
            line.move(to: CGPoint(x: x(limit), y: 0)); line.addLine(to: CGPoint(x: x(limit), y: size.height))
            context.stroke(line, with: .color(.red), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
        }
        .frame(height: 72)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.black.opacity(0.5)))
    }
}
