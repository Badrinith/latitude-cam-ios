import Foundation
import Observation
import SwiftUI
import LatitudeKit

/// Runs one import and says how it is going: "Importing 2 of 5…", then a line such as "3 imported · 1 already here".
@MainActor @Observable final class ImportModel {
    static let symbol = "square.and.arrow.down", label = "Import", hint = "Open photos from your library."

    /// One pick: copies its file out of the picker when called; nil when it could not be read.
    typealias Fetch = @Sendable () async -> ImportItem?

    var progress: (done: Int, of: Int)?
    var result: String?
    /// True from the moment the picker returns to the end of the run (copying and importing): no second import may start.
    private(set) var busy = false
    private var running = false
    /// Every progress line shown so far in this run, for tests.
    private(set) var progressLog: [String] = []
    private let importer: Importer, reload: () async -> Void
    private var clearing: Task<Void, Never>?

    init(importer: Importer, reload: @escaping () async -> Void = {}) { self.importer = importer; self.reload = reload }

    convenience init(darkroom: Darkroom, reload: @escaping () async -> Void) { self.init(importer: darkroom.importer, reload: reload) }

    /// The caption under the rail: progress while running, else the last result.
    var line: String? { progress.map { Self.progressLine($0.done, of: $0.of) } ?? result }

    static func progressLine(_ i: Int, of n: Int) -> String { "Importing \(i) of \(n)…" }

    static func resultLine(_ r: ImportResult) -> String {
        [(r.imported.count, "imported"), (r.alreadyHere, "already here"), (r.unreadable, "could not be read")]
            .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: " · ")
    }

    /// Marks the model busy as the picker returns, before the run starts.
    func begin() { busy = true }

    /// Copies and imports the picks one at a time into one import roll, deleting each copy once it is in the store, so storage
    /// never holds the whole pick twice. Progress covers each pick's copy and import. `folder` is removed at the end whatever happens.
    func run(_ picks: [Fetch], folder: URL? = nil) async {
        defer { if let folder { try? FileManager.default.removeItem(at: folder) } }
        guard !running else { return }
        running = true; busy = true
        defer { running = false; busy = false }
        clearResult()
        if !picks.isEmpty { AccessibilityNotification.Announcement(Self.progressLine(1, of: picks.count)).post() }
        let session = importer.session(now: Date())
        for (i, fetch) in picks.enumerated() {
            progress = (i + 1, picks.count); progressLog.append(Self.progressLine(i + 1, of: picks.count))
            let item = await fetch()
            await session.add(item)
            if let item { try? FileManager.default.removeItem(at: item.file) }
        }
        progress = nil
        finish(await session.result)
        await reload()
    }

    private func finish(_ r: ImportResult) {
        let line = Self.resultLine(r)
        result = line.isEmpty ? nil : line
        guard result != nil else { return }
        AccessibilityNotification.Announcement(line).post()
        clearing = Task { try? await Task.sleep(for: .seconds(6)); if !Task.isCancelled { result = nil } }
    }

    func clearResult() { clearing?.cancel(); result = nil }
}
