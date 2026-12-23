import LatitudeKit
import SwiftUI
import UIKit

/// Where a photo is going, and what that does to it; then the export itself, handed to the share sheet (Share) or saved to Files (Export).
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
        return megapixels.map { "Full, \($0) MP" } ?? "Full"
    }
    static func skippedText(_ frames: [Int]) -> String {
        "Frames \(frames.map { String(format: "%02d", $0) }.joined(separator: ", ")) couldn't be developed and were left out."
    }
    static func formatName(_ f: ExportFormat) -> String {
        switch f { case .jpeg: "JPEG"; case .heif10: "HEIF 10-bit"; case .tiff16: "TIFF 16-bit" }
    }
    /// The format line: HDR's single format is a HEIF carrying the gain map.
    static func formatLine(_ d: Destination, _ f: ExportFormat) -> String { d == .hdr ? "HEIF with HDR" : formatName(f) }

    /// "1 frame, Roll 04 / 12", or the count alone for more than one.
    static func caption(roll: String, numbers: [Int]) -> String {
        let n = numbers.count
        let which = n == 1 ? " / \(String(format: "%02d", numbers[0]))" : ""
        return "\(n) \(n == 1 ? "frame" : "frames"), \(roll)\(which)"
    }
    /// How much of the bar the out-of-range share fills: a tenth of the pixels out of range fills it.
    static func outOfRangeFill(_ state: ExportState) -> Double {
        guard case .finished(let share) = state else { return 0 }
        return min(max(share * 10, 0), 1)
    }

    let model: ExportModel
    @State private var task: Task<Void, Never>?
    @State private var shared: [URL]?
    @State private var saved: [URL]?
    /// Where the finished files go: Share hands them to the share sheet, Export saves them to a folder in Files.
    enum Goal { case share, save }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.closePane) private var closePane     // set when it is shown in the open Duo's right pane

    private func close() { if let closePane { closePane() } else { dismiss() } }

    private var busy: Bool { if case .exporting = model.state { true } else { false } }

    var body: some View { page }

    /// A destination's key: "Wide" for wide colour, so four keys fit across a phone; the full name is read out.
    static func keyTitle(_ d: Destination) -> String { d == .wideColour ? "Wide" : d.title }

    @ViewBuilder private var page: some View {
        VStack(spacing: 0) {
            SheetRail(title: "Export", caption: Self.caption(roll: model.rollTitle, numbers: model.frames.map(\.number)), close: close)
                .frame(maxWidth: 592)      // the 560 pt plates below and their margins
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    destinations
                    options.padding(.top, 14)
                    outOfRange.padding(.top, 14)
                    if !model.skipped.isEmpty {
                        Text(Self.skippedText(model.skipped)).font(.subheadline).foregroundStyle(ControlStyle.muted).padding(.horizontal, 12).padding(.top, 12)
                    }
                    if case .failed(let why) = model.state {
                        Text(why).font(.subheadline).foregroundStyle(.red).padding(.horizontal, 12).padding(.top, 12)
                    }
                }
                .frame(maxWidth: 560, alignment: .leading)
                .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 16)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            footer.frame(maxWidth: 560).padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 16)
        }
        .smokedSheet()
        .task { await model.loadSize() }
        .onChange(of: busy) { _, on in
            guard !on else { return }
            switch model.state { case .finished: ControlHaptics.shared.play(.shutterSnap); case .failed: ControlHaptics.shared.play(.refused); default: break }
        }
        .onDisappear { model.cancel() }
        .sheet(isPresented: Binding(get: { shared != nil }, set: { if !$0 { shared = nil } })) {
            if let shared { ShareSheet(urls: shared).recipeNotice().presentationDetents([.medium, .large]).ignoresSafeArea() }
        }
        .sheet(isPresented: Binding(get: { saved != nil }, set: { if !$0 { saved = nil } })) {
            if let saved { SaveToFiles(urls: saved).ignoresSafeArea() }
        }
        // The share sheet or the Files picker closed: the files go, the result stays.
        .onChange(of: shared == nil && saved == nil) { _, closed in if closed { model.cleanUp() } }
    }

    /// The four destinations in one slot, the lit plate sliding to the chosen one.
    private var destinations: some View {
        Segmented(options: Destination.allCases, selected: model.destination, title: Self.keyTitle, spoken: \.title,
                  enabled: { !busy || $0 == model.destination }, choose: model.choose)
    }

    /// Share and Export, a pair of capsules with Export lit, as the board's negative footer. While a run goes, Cancel and its count take their place.
    private var footer: some View {
        ZStack {
            if busy {
                HStack(spacing: 12) {
                    CapsuleKey(title: "Cancel", fill: true) { task?.cancel(); model.cancel() }
                    CapsuleKey(title: Self.buttonTitle(photos: model.frames.count, state: model.state), lit: true, fill: true) {}
                        .opacity(0.5).disabled(true)
                }
                .transition(reduceMotion ? .opacity : .offset(y: 160))
            } else {
                HStack(spacing: 12) {
                    CapsuleKey(title: "Share", symbol: .share, fill: true) { start(.share) }
                        .accessibilityHint("Opens the share sheet.")
                    CapsuleKey(title: "Export", lit: true, fill: true) { start(.save) }
                        .accessibilityLabel(Self.buttonTitle(photos: model.frames.count, state: model.state))
                        .accessibilityHint("Saves to a folder in Files.")
                }
                .transition(reduceMotion ? .opacity : .offset(y: 160))
            }
        }
        .animation(Motion.of(Motion.slide, reduceMotion), value: busy)
    }

    /// A choice from a menu: felt, and the row's words change over to it.
    private func pick(_ set: () -> Void) { ControlHaptics.shared.play(.tick); withAnimation(Motion.of(Motion.slide, reduceMotion), set) }

    private var options: some View {
        VStack(spacing: 0) {
            Menu {
                ForEach(model.destination.formats, id: \.self) { f in
                    Button(Self.formatLine(model.destination, f)) { pick { model.options.format = f } }
                }
            } label: { row("Format", Self.formatLine(model.destination, model.options.format), menu: true) }
                .disabled(busy)
            hairline
            if model.destination == .web {
                Menu {
                    Button(Self.sizeText(longEdge: 2048, megapixels: nil)) { pick { model.options.longEdge = 2048 } }
                    Button(Self.sizeText(longEdge: nil, megapixels: model.megapixels)) { pick { model.options.longEdge = nil } }
                } label: { row("Size", Self.sizeText(longEdge: model.options.longEdge, megapixels: model.megapixels), menu: true) }
                    .disabled(busy)
            } else {
                row("Size", Self.sizeText(longEdge: nil, megapixels: model.megapixels), menu: false)
            }
            hairline
            Menu {
                Button("Keep hue") { pick { model.options.fit = .keepHue } }
                Button("Clip") { pick { model.options.fit = .clip } }
            } label: { row("Fit colours", model.options.fit == .keepHue ? "Keep hue" : "Clip", menu: true) }
                .disabled(busy)
            if model.hasPlace {
                hairline
                Menu {
                    Button("Included") { pick { model.options.place = true } }
                    Button("Left out") { pick { model.options.place = false } }
                } label: { row("Location", model.options.place ? "Included" : "Left out", menu: true) }
                    .disabled(busy)
            }
        }
        .plate(.rect(cornerRadius: 22))
    }

    private var hairline: some View { Rectangle().fill(ControlStyle.hairline).frame(height: 1) }

    /// The gamut warning on its own plate: the share fitted, a bar in the system red, and what export does to the negative.
    private var outOfRange: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Out of range after export").galleryLabel()
                Spacer(minLength: 8)
                Text(Self.outOfRangeText(model.state)).font(.footnote.weight(.semibold)).foregroundStyle(ControlStyle.text)
            }
            Capsule().fill(ControlStyle.plateRaised).frame(height: 4)
                .overlay(alignment: .leading) {
                    GeometryReader { g in Capsule().fill(Color.red).frame(width: g.size.width * Self.outOfRangeFill(model.state)).animation(Motion.of(Motion.settle, reduceMotion), value: Self.outOfRangeFill(model.state)) }
                }
                .clipShape(.capsule)
                .accessibilityHidden(true)
            Text("The negative is always kept. Export makes a copy.").font(.subheadline).foregroundStyle(ControlStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .plate(.rect(cornerRadius: 22))
        .accessibilityElement(children: .combine)
    }

    private func row(_ title: String, _ value: String, menu: Bool) -> some View {
        RowStack {
            Text(title).foregroundStyle(ControlStyle.text)
            Spacer(minLength: 8)
            HStack(spacing: 10) {
                Text(value).font(.subheadline).foregroundStyle(ControlStyle.muted)
                if menu { CameraMark(.forward, size: 18).foregroundStyle(ControlStyle.muted) }
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: ControlStyle.rowHeight)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
    private func start(_ goal: Goal) {
        if case .finished = model.state { model.cancel() }       // exporting again starts from scratch
        task = Task {
            await model.run()
            if case .failed = model.state { ControlHaptics.shared.play(.refused) }
            // A stale run's late return must not open an empty share or picker.
            guard case .finished = model.state, !Task.isCancelled, !model.files.isEmpty else { return }
            ControlHaptics.shared.play(.lockBump)
            switch goal { case .share: shared = model.files; case .save: saved = model.files }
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

/// The Files picker, saving copies of the exported files to a folder the person picks.
struct SaveToFiles: UIViewControllerRepresentable {
    let urls: [URL]
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        UIDocumentPickerViewController(forExporting: urls, asCopy: true)
    }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
}
