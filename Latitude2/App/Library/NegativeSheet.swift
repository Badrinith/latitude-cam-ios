import LatitudeKit
import SwiftUI

/// A frame's negative as a stack of layers: what is kept, what it weighs, which can go, and which one the frame develops from.
struct NegativeSheet: View {
    struct Plate: Identifiable, Equatable {
        let layer: Layer?              // nil is the recipe plate
        let title: String
        let kind: String?              // what the layer is: "Bayer DNG · 12 MP"
        let bytes: Int64?
        let note: String?
        let canSwitchOff: Bool
        let present: Bool
        var id: String { layer?.rawValue ?? "recipe" }
    }

    static let deleteMessage = "This frame keeps its other layers. This can't be undone."
    static func deleteTitle(_ p: Plate) -> String { "Delete the \(p.title)?" }
    static let processedLine = "Processed negative: the camera's own photo, with less room to change."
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

    /// "FRAME 12 · ROLL 04 · 96 MB"
    static func caption(frame: Int, roll: String, bytes: Int64?) -> String {
        (["FRAME \(String(format: "%02d", frame))", roll.uppercased()]
            + (bytes.map { [ByteCountFormatter.string(fromByteCount: $0, countStyle: .file).uppercased()] } ?? [])).joined(separator: " · ")
    }

    /// The plate's second line: what the layer is and its size, or why it is not there.
    static func detail(_ p: Plate) -> String {
        guard p.present else { return p.note ?? "" }
        let size = p.bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
        return ([p.kind, size].compactMap { $0 } + (p.note.map { [$0] } ?? [])).joined(separator: " · ")
    }

    static func plates(for n: Negative, bytes: [Layer: Int64]) -> [Plate] {
        let images: [Layer] = [.proRAW, .sensorRAW, .processed].filter(n.layers.contains)
        func image(_ layer: Layer, _ title: String, _ kind: String) -> Plate {
            let here = n.layers.contains(layer)
            let last = here && images.count == 1
            return Plate(layer: layer, title: title, kind: kind, bytes: here ? bytes[layer] : nil,
                         note: here ? (last ? "A frame keeps at least one layer." : nil) : "Not recorded for this frame.",
                         canSwitchOff: here && !last, present: here)
        }
        let unrecorded = "Film-Prograph doesn't record this yet."
        var plates = [image(.sensorRAW, "Sensor RAW", "Bayer DNG · 12 MP"),
                      image(.proRAW, "ProRAW 48 MP", "Linear DNG · merged by Apple")]
        if n.layers.contains(.processed) { plates.append(image(.processed, "Camera photo", "Processed by Apple")) }
        plates += [Plate(layer: .depth, title: "Depth", kind: nil, bytes: nil, note: unrecorded, canSwitchOff: false, present: false),
                   Plate(layer: .gainMap, title: "HDR gain map", kind: nil, bytes: nil, note: unrecorded, canSwitchOff: false, present: false),
                   Plate(layer: nil, title: "Recipe", kind: "The look, as text", bytes: nil, note: nil, canSwitchOff: false, present: true)]
        return plates
    }

    let model: GalleryModel, id: UUID
    @State private var loaded: [Layer: Int64]?     // nil until the sizes are read
    @State private var reading: MeterReading?      // the frame's own, from its negative; nil until read
    @State private var doomed: Plate?
    @State private var failure: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.closePane) private var closePane     // set when it is shown in the open Duo's right pane

    private func close() { if let closePane { closePane() } else { dismiss() } }

    private var place: (roll: GalleryRoll, number: Int, negative: Negative)? {
        for roll in model.rolls { if let i = roll.frames.firstIndex(where: { $0.id == id }) { return (roll, i + 1, roll.frames[i]) } }
        return nil
    }

    var body: some View { page.sideStripHost() }

    @ViewBuilder private var page: some View {
        Group {
            if case let (roll, number, n)? = place {
                let bytes = loaded ?? [:]
                ScrollView {
                    content(n, bytes: bytes).frame(maxWidth: 560).padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 40)
                        .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .safeAreaBar(edge: .top) {
                    PageHeader(title: "The negative", caption: Self.caption(frame: number, roll: roll.title, bytes: loaded.map { $0.values.reduce(0, +) }),
                               backLabel: "Frame", back: close) { EmptyView() }
                }
                .task(id: n.layers) { loaded = await model.layerBytes(of: id) }
                .task(id: Source.chosen(for: n)) { reading = await model.reading(of: id) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GalleryStyle.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: model.loaded && place == nil) { _, gone in if gone { close() } }
        .confirmationDialog(doomed.map(Self.deleteTitle) ?? "", isPresented: Binding(get: { doomed != nil }, set: { if !$0 { doomed = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) { if let l = doomed?.layer { remove(l) } }
        } message: { Text(Self.deleteMessage) }
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    private func content(_ n: Negative, bytes: [Layer: Int64]) -> some View {
        let sources = [Source.sensorRAW, .proRAW, .processed].filter { n.layers.contains($0.layer) }
        let chosen = Source.chosen(for: n)
        return VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 0) {
                ForEach(Array(Self.plates(for: n, bytes: bytes).enumerated()), id: \.element.id) { i, p in
                    if i > 0 { Rectangle().fill(ControlStyle.hairline).frame(height: 1) }
                    plateRow(p)
                }
            }
            .plate(.rect(cornerRadius: 22))
            .padding(.bottom, 16)
            if n.processed {
                Text(Self.processedLine).font(.subheadline).foregroundStyle(ControlStyle.muted).padding(.horizontal, 6).padding(.bottom, 16)
            }
            Text("DEVELOP FROM").galleryLabel().padding(.horizontal, 6).padding(.bottom, 8)
            Segmented(options: sources, selected: chosen, title: Self.name) { develop($0) }
            Text(Self.neverChanged).font(.subheadline).foregroundStyle(ControlStyle.muted)
                .padding(.horizontal, 6).padding(.top, 10).padding(.bottom, 14)
            if let reading, let span = reading.span() {
                let film = FilmStock.stock(id: n.recipe.film.stockID)
                VStack(alignment: .leading, spacing: 10) {
                    Histogram(reading: reading, band: n.recipe.latitude)
                        .accessibilityElement()
                        .accessibilityLabel("This frame's light")
                        .accessibilityValue(MeterView.words(reading, band: n.recipe.latitude, film: film.name))
                    Text(Self.holds(span, recipe: n.recipe, lost: reading.lost)).font(.subheadline).foregroundStyle(ControlStyle.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
                .plate(.rect(cornerRadius: 22))
                .padding(.bottom, 16)
            }
            RowStack {
                Text("In Photos")
                Spacer(minLength: 8)
                Text(model.inPhotos(n) ? "Yes" : "No").font(.subheadline).foregroundStyle(ControlStyle.muted)
            }
            .foregroundStyle(ControlStyle.text)
            .padding(.horizontal, 16).frame(minHeight: 52)
            .plate(.rect(cornerRadius: 22))
            .accessibilityElement(children: .combine)
        }
    }

    private func plateRow(_ p: Plate) -> some View {
        HStack(spacing: 14) {
            LayerGlyph().opacity(p.present ? 1 : 0.5)
            VStack(alignment: .leading, spacing: 3) {
                Text(p.title).font(.callout.weight(.semibold)).foregroundStyle(p.present ? ControlStyle.text : ControlStyle.muted)
                Text(Self.detail(p)).font(.system(.caption, design: .monospaced).weight(.semibold)).foregroundStyle(ControlStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if p.present {
                // A kept layer is on; switching it off asks first. A layer that can't go stays lit, as the mockup draws it,
                // but takes no touch (a disabled toggle would grey the amber); its line says why.
                Toggle(p.title, isOn: Binding(get: { doomed?.id != p.id }, set: { if !$0, p.canSwitchOff { doomed = p } }))
                    .labelsHidden().tint(.amber)
                    .allowsHitTesting(p.canSwitchOff)
                    .accessibilityHint(p.canSwitchOff ? "" : "This layer can't be removed.")
            } else {
                Text("NOT RECORDED").galleryLabel()
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .frame(minHeight: 60)
        .accessibilityElement(children: .combine)
    }

    private func develop(_ s: Source) {
        Task { do { try await model.developFrom(s, for: id) } catch { failure = "The frame could not be changed." } }
    }

    private func remove(_ l: Layer) {
        Task { do { try await model.deleteLayer(l, of: id) } catch { failure = "The layer could not be deleted." } }
    }
}

/// The mockup's layer glyph: two plates, one behind the other.
private struct LayerGlyph: View {
    var body: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 4).fill(ControlStyle.plateRaised)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(ControlStyle.text, lineWidth: 1.5))
                .frame(width: 24, height: 14).offset(y: 4).opacity(0.55)
            RoundedRectangle(cornerRadius: 4).fill(ControlStyle.plateRaised)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(ControlStyle.text, lineWidth: 1.5))
                .frame(width: 24, height: 14).offset(y: 12)
        }
        .frame(width: 30, height: 30, alignment: .top)
        .accessibilityHidden(true)
    }
}

/// The mockup's segmented control: options on a raised plate, the chosen one lit amber.
struct Segmented<Option: Hashable>: View {
    let options: [Option], selected: Option
    let title: (Option) -> String
    var enabled: (Option) -> Bool = { _ in true }
    var hint: (Option) -> String = { _ in "" }
    let choose: (Option) -> Void

    var body: some View {
        HStack(spacing: 3) {
            ForEach(options, id: \.self) { o in
                let on = o == selected
                Button { if !on { choose(o) } } label: {
                    Text(title(o)).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(on ? Color.onAmber : ControlStyle.text)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background { if on { SettingsStyle.lit(.rect(cornerRadius: 13)) } }
                        .overlay { if on { LitEdge(shape: RoundedRectangle(cornerRadius: 13)) } }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(!enabled(o))
                .opacity(enabled(o) ? 1 : 0.4)
                .accessibilityHint(hint(o))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 16).fill(ControlStyle.plateRaised))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(ControlStyle.hairline, lineWidth: 1))
    }
}

/// A frame's histogram as the meter draws it, on its side: one bar a stop from −8 to +6, each as tall as its share, coloured by the
/// film's band and the sensor's limit; the band as an amber bracket under the bars, and a dashed red line at the limit.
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
            context.stroke(bracket, with: .color(.amber), lineWidth: 1.5)
            var line = Path()
            line.move(to: CGPoint(x: x(limit), y: 0)); line.addLine(to: CGPoint(x: x(limit), y: size.height))
            context.stroke(line, with: .color(.red), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
        }
        .frame(height: 72)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.black.opacity(0.5)))
    }
}
