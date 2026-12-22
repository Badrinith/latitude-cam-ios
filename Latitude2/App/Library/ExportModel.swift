import Foundation
import LatitudeKit
import Observation

/// Where an export is going.
enum Destination: CaseIterable {
    case web, wideColour, hdr, print

    var title: String {
        switch self { case .web: "Web"; case .wideColour: "Wide colour"; case .hdr: "HDR"; case .print: "Print" }
    }
    var options: ExportOptions {
        switch self { case .web: .web; case .wideColour: .wideColour; case .hdr: .hdrExport; case .print: .print }
    }
    var formats: [ExportFormat] {
        switch self { case .web: [.jpeg, .heif10]; case .wideColour: [.heif10]; case .hdr: [.heif10]; case .print: [.tiff16] }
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

    /// Writes one frame to a file and returns its share of out-of-range colours. A seam for tests.
    typealias Writer = @MainActor (Frame, URL, ExportOptions) async throws -> Double

    private let darkroom: Darkroom
    let rollTitle: String
    private var write: Writer!
    private var folder: URL?
    private var generation = 0          // each run and each cancel moves it on; a loop from an older one touches nothing
    private var loopGeneration: Int?    // the run whose loop is still going, if any

    /// A frame with a place in it: the sheet asks whether the files should carry it.
    var hasPlace: Bool { frames.contains { $0.negative.place != nil } }
    var ids: [UUID] { frames.map(\.negative.id) }

    init(darkroom: Darkroom, rollTitle: String, frames: [Frame], write: Writer? = nil) {
        self.darkroom = darkroom; self.frames = frames
        self.rollTitle = rollTitle.filter { $0 != "/" && $0 != ":" }
        self.write = write ?? { [darkroom] f, url, options in
            let n = f.negative, source = Source.chosen(for: n)
            let file = try await darkroom.store.url(for: source.layer, of: n.id)
            let metadata = CaptureModel.metadata(of: file, for: n)
            var options = options
            options.mattes = await darkroom.matteMaker.mattes(for: n, recipe: n.recipe)     // .none, and no Vision, without Subject or Depth masks
            return try await darkroom.exporter.export(n.id, recipe: n.recipe, source: source, options: options, to: url, metadata: metadata).outOfRange
        }
    }

    func choose(_ d: Destination) {
        let place = options.place
        destination = d; options = d.options; options.place = place
    }

    func loadSize() async {
        guard let first = frames.first else { return }
        let size = try? await darkroom.developer.fullSize(first.negative.id, source: Source.chosen(for: first.negative), lensCorrection: first.negative.recipe.optics.lensCorrection)
        megapixels = size.map { Int(($0.width * $0.height / 1_000_000).rounded()) }
    }

    func run() async {
        switch state { case .ready, .failed: break; default: return }
        guard !frames.isEmpty else { return }
        generation += 1
        let mine = generation
        loopGeneration = mine
        files = []; skipped = []
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("export-\(UUID().uuidString)", isDirectory: true)
        self.folder = folder
        state = .exporting(done: 0, of: frames.count)
        // Whatever way the loop ends, a run that is no longer current removes its own folder, after its last frame is written.
        defer {
            if loopGeneration == mine { loopGeneration = nil }
            if mine != generation { try? FileManager.default.removeItem(at: folder) }
        }
        var ranges: [Double] = [], written: [URL] = [], left: [Int] = []
        let ext = switch options.format { case .jpeg: "jpg"; case .heif10: "heic"; case .tiff16: "tif" }
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        catch { state = .failed("The export folder couldn't be made."); self.folder = nil; return }
        let options = self.options
        for (i, f) in frames.enumerated() {
            guard mine == generation else { return }
            let url = folder.appendingPathComponent("Film-Prograph \(rollTitle) \(String(format: "%02d", f.number)).\(ext)")
            do {
                ranges.append(try await write(f, url, options)); written.append(url)
            } catch is CancellationError {
            } catch {
                if mine == generation { left.append(f.number) }
            }
            guard mine == generation else { return }
            files = written; skipped = left
            state = .exporting(done: i + 1, of: frames.count)
        }
        if written.isEmpty {
            state = .failed("These frames couldn't be developed."); self.folder = nil
            try? FileManager.default.removeItem(at: folder)
        } else {
            state = .finished(outOfRange: ranges.reduce(0, +) / Double(ranges.count))
        }
    }

    /// Stops the run and goes back to ready. A frame being written finishes first; its run then removes the folder.
    func cancel() {
        generation += 1
        if loopGeneration == nil, let folder { try? FileManager.default.removeItem(at: folder) }
        folder = nil
        files = []; skipped = []; state = .ready
    }

    /// Removes the exported files once they have been shared, and keeps what the sheet shows.
    func cleanUp() {
        guard loopGeneration == nil, let folder else { return }
        try? FileManager.default.removeItem(at: folder)
        self.folder = nil; files = []
    }
}

extension ExportModel: Identifiable { nonisolated var id: ObjectIdentifier { ObjectIdentifier(self) } }
