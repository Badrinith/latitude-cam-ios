import Foundation
import LatitudeKit
import Observation

/// Where an export is going.
enum Destination: CaseIterable {
    case web, wideColour, hdr, print

    var title: String {
        switch self { case .web: "Web"; case .wideColour: "Wide colour"; case .hdr: "HDR"; case .print: "Print" }
    }
    /// Nil for HDR, which waits for HDR develop.
    var options: ExportOptions? {
        switch self { case .web: .web; case .wideColour: .wideColour; case .hdr: nil; case .print: .print }
    }
    var formats: [ExportFormat] {
        switch self { case .web: [.jpeg, .heif10]; case .wideColour: [.heif10]; case .hdr: []; case .print: [.tiff16] }
    }
}

enum ExportState: Equatable {
    case ready, exporting(done: Int, of: Int), finished(outOfRange: Double), failed(String)
}

/// Exports a roll's chosen frames one at a time into a temporary folder, ready for the share sheet.
@MainActor @Observable final class ExportModel {
    struct Frame { let negative: Negative; let number: Int }

    let frames: [Frame]
    private(set) var destination: Destination = .web
    var options: ExportOptions = .web
    private(set) var state: ExportState = .ready
    private(set) var files: [URL] = []
    private(set) var skipped: [Int] = []       // frame numbers
    /// The first frame's full size in megapixels, once read.
    private(set) var megapixels: Int?

    private let darkroom: Darkroom, rollTitle: String
    private var folder: URL?
    private var cancelled = false

    var ids: [UUID] { frames.map(\.negative.id) }

    init(darkroom: Darkroom, rollTitle: String, frames: [Frame]) {
        self.darkroom = darkroom; self.rollTitle = rollTitle; self.frames = frames
    }

    func choose(_ d: Destination) {
        guard let preset = d.options else { return }
        destination = d; options = preset
    }

    func loadSize() async {
        guard let first = frames.first else { return }
        let size = try? await darkroom.developer.fullSize(first.negative.id, source: Source.chosen(for: first.negative))
        megapixels = size.map { Int(($0.width * $0.height / 1_000_000).rounded()) }
    }

    func run() async {
        guard case .ready = state, !frames.isEmpty else { return }
        cancelled = false; files = []; skipped = []
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("export-\(UUID().uuidString)", isDirectory: true)
        self.folder = folder
        state = .exporting(done: 0, of: frames.count)
        var ranges: [Double] = []
        let ext = switch options.format { case .jpeg: "jpg"; case .heif10: "heic"; case .tiff16: "tif" }
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        catch { state = .failed("These frames couldn't be developed."); return }
        for (i, f) in frames.enumerated() {
            if cancelled { return }
            let n = f.negative, source = Source.chosen(for: n)
            let url = folder.appendingPathComponent("Latitude \(rollTitle) \(String(format: "%02d", f.number)).\(ext)")
            do {
                let file = try await darkroom.store.url(for: source.layer, of: n.id)
                let metadata = CaptureModel.metadata(of: file, shotAt: n.shotAt)
                let result = try await darkroom.exporter.export(n.id, recipe: n.recipe, source: source, options: options, to: url, metadata: metadata)
                files.append(url); ranges.append(result.outOfRange)
            } catch {
                skipped.append(f.number)
            }
            if cancelled { return }
            state = .exporting(done: i + 1, of: frames.count)
        }
        if cancelled { return }
        if files.isEmpty {
            state = .failed("These frames couldn't be developed."); remove()
        } else {
            state = .finished(outOfRange: ranges.reduce(0, +) / Double(ranges.count))
        }
    }

    /// Stops before the next frame and removes the folder; also called when the share sheet closes.
    func cancel() {
        cancelled = true
        remove()
        files = []; skipped = []; state = .ready
    }

    private func remove() {
        if let folder { try? FileManager.default.removeItem(at: folder) }
        folder = nil
    }
}
