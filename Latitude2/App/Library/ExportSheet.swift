import LatitudeKit
import SwiftUI
import UIKit

/// Where a photo is going, and what that does to it; then the export itself, handed to the share sheet.
struct ExportSheet: View {
    static func buttonTitle(photos n: Int, state: ExportState) -> String {
        if case .exporting(let done, let of) = state { return "Exporting \(done) of \(of)…" }
        return n == 1 ? "Export 1 photo" : "Export \(n) photos"
    }
    static func outOfRangeText(_ state: ExportState) -> String {
        guard case .finished(let share) = state else { return "Shown after export" }
        if share == 0 { return "None" }
        return share * 100 < 0.05 ? "Under 0.1% fitted" : String(format: "%.1f%% fitted", share * 100)
    }
    static func sizeText(longEdge: Int?, megapixels: Int?) -> String {
        if let longEdge { return "\(longEdge) px" }
        return megapixels.map { "Full · \($0) MP" } ?? "Full"
    }
    static func skippedText(_ frames: [Int]) -> String {
        "Frames \(frames.map { String(format: "%02d", $0) }.joined(separator: ", ")) couldn't be developed and were left out."
    }
    static func formatName(_ f: ExportFormat) -> String {
        switch f { case .jpeg: "JPEG"; case .heif10: "HEIF 10-bit"; case .tiff16: "TIFF 16-bit" }
    }

    /// "1 FRAME · ROLL 04 / 12", or the count alone for more than one.
    static func caption(roll: String, numbers: [Int]) -> String {
        let n = numbers.count
        let which = n == 1 ? " / \(String(format: "%02d", numbers[0]))" : ""
        return "\(n) \(n == 1 ? "FRAME" : "FRAMES") · \(roll.uppercased())\(which)"
    }
    /// How much of the bar the out-of-range share fills: a tenth of the pixels out of range fills it.
    static func outOfRangeFill(_ state: ExportState) -> Double {
        guard case .finished(let share) = state else { return 0 }
        return min(max(share * 10, 0), 1)
    }

    let model: ExportModel
    @State private var task: Task<Void, Never>?
    @State private var shared: [URL]?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.closePane) private var closePane     // set when it is shown in the open Duo's right pane

    private func close() { if let closePane { closePane() } else { dismiss() } }

    private var busy: Bool { if case .exporting = model.state { true } else { false } }

    var body: some View { page.sideStripHost() }

    @ViewBuilder private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Export").font(GalleryStyle.pageTitle).tracking(-0.56).foregroundStyle(ControlStyle.text).accessibilityAddTraits(.isHeader)
                        Text(Self.caption(roll: model.rollTitle, numbers: model.frames.map(\.number))).galleryLabel()
                    }
                    Spacer(minLength: 8)
                    BarGlyph(symbol: "xmark", label: "Close", action: close)
                }
                Segmented(options: Destination.allCases, selected: model.destination, title: \.title,
                          enabled: { $0.options != nil && !busy }, hint: { $0.options == nil ? "HDR export comes with HDR develop." : "" }) { model.choose($0) }
                    .padding(.top, 18)
                options.padding(.top, 14)
                outOfRange.padding(.top, 14)
                Text("The negative is always kept. Export makes a copy.").font(.subheadline).foregroundStyle(ControlStyle.muted)
                    .padding(.horizontal, 2).padding(.vertical, 12)
                if !model.skipped.isEmpty {
                    Text(Self.skippedText(model.skipped)).font(.subheadline).foregroundStyle(ControlStyle.muted).padding(.bottom, 12)
                }
                if case .failed(let why) = model.state {
                    Text(why).font(.subheadline).foregroundStyle(.red).padding(.bottom, 12)
                }
                WideKey(title: Self.buttonTitle(photos: model.frames.count, state: model.state)) { start() }
                    .opacity(busy ? 0.5 : 1)
                    .disabled(busy)
                if busy {
                    WideKey(title: "Cancel", primary: false) { task?.cancel(); model.cancel() }.padding(.top, 10)
                }
            }
            .frame(maxWidth: 560, alignment: .leading)
            .padding(.horizontal, 20).padding(.top, 28).padding(.bottom, 32)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .presentationDragIndicator(.visible)
        .task { await model.loadSize() }
        .onDisappear { model.cancel() }
        .sheet(isPresented: Binding(get: { shared != nil }, set: { if !$0 { shared = nil } })) {
            if let shared { ShareSheet(urls: shared).recipeNotice().presentationDetents([.medium, .large]).ignoresSafeArea() }
        }
        .onChange(of: shared == nil) { _, closed in if closed { model.cleanUp() } }     // the share sheet closed: the files go, the result stays
    }

    private var options: some View {
        VStack(spacing: 0) {
            Menu {
                ForEach(model.destination.formats, id: \.self) { f in
                    Button(Self.formatName(f)) { model.options.format = f }
                }
            } label: { row("Format", Self.formatName(model.options.format), menu: true) }
                .disabled(busy)
            hairline
            if model.destination == .web {
                Menu {
                    Button(Self.sizeText(longEdge: 2048, megapixels: nil)) { model.options.longEdge = 2048 }
                    Button(Self.sizeText(longEdge: nil, megapixels: model.megapixels)) { model.options.longEdge = nil }
                } label: { row("Size", Self.sizeText(longEdge: model.options.longEdge, megapixels: model.megapixels), menu: true) }
                    .disabled(busy)
            } else {
                row("Size", Self.sizeText(longEdge: nil, megapixels: model.megapixels), menu: false)
            }
            hairline
            Menu {
                Button("Keep hue") { model.options.fit = .keepHue }
                Button("Clip") { model.options.fit = .clip }
            } label: { row("Fit colours", model.options.fit == .keepHue ? "Keep hue" : "Clip", menu: true) }
                .disabled(busy)
        }
        .plate(.rect(cornerRadius: 22))
    }

    private var hairline: some View { Rectangle().fill(ControlStyle.hairline).frame(height: 1) }

    private var outOfRange: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("OUT OF RANGE AFTER RENDER").galleryLabel()
                Spacer(minLength: 8)
                Text(Self.outOfRangeText(model.state)).font(.system(.footnote, design: .monospaced).weight(.bold)).foregroundStyle(ControlStyle.text)
            }
            Capsule().fill(ControlStyle.plateRaised).frame(height: 8)
                .overlay(alignment: .leading) {
                    GeometryReader { g in Capsule().fill(Color.red).frame(width: g.size.width * Self.outOfRangeFill(model.state)) }
                }
                .clipShape(.capsule)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 2)
        .accessibilityElement(children: .combine)
    }

    private func row(_ title: String, _ value: String, menu: Bool) -> some View {
        RowStack {
            Text(title).foregroundStyle(ControlStyle.text)
            Spacer(minLength: 8)
            HStack(spacing: 10) {
                Text(value).font(.subheadline).foregroundStyle(ControlStyle.muted)
                if menu { Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(ControlStyle.muted) }
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 62)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func start() {
        if case .finished = model.state { model.cancel() }       // exporting again starts from scratch
        task = Task {
            await model.run()
            if case .finished = model.state, !Task.isCancelled, !model.files.isEmpty { shared = model.files }   // a stale run's late return must not open an empty share
        }
    }

}

struct ShareSheet: UIViewControllerRepresentable {
    let urls: [URL]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: urls, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
