import Foundation
import Observation
import SwiftUI
import LatitudeKit

/// Runs one import and says how it is going: "Importing 2 of 5…", then a line such as "3 imported · 1 already here".
@MainActor @Observable final class ImportModel {
    static let symbol = "square.and.arrow.down", label = "Import", hint = "Open photos from your library."

    typealias Run = @Sendable ([ImportItem], @escaping @Sendable (Int, Int) -> Void) async -> ImportResult

    var progress: (done: Int, of: Int)?
    var result: String?
    /// True from the moment the picker returns (copying) to the end of the run: no second import may start.
    private(set) var busy = false
    private var running = false
    /// Every progress line shown so far in this run, for tests.
    private(set) var progressLog: [String] = []
    private let runner: Run, reload: () async -> Void
    private var clearing: Task<Void, Never>?

    init(run: @escaping Run, reload: @escaping () async -> Void = {}) { runner = run; self.reload = reload }

    convenience init(darkroom: Darkroom, reload: @escaping () async -> Void) {
        let importer = darkroom.importer
        self.init(run: { items, progress in await importer.run(items, now: Date(), progress: progress) }, reload: reload)
    }

    /// The caption under the rail: progress while running, else the last result.
    var line: String? { progress.map { Self.progressLine($0.done, of: $0.of) } ?? result }

    static func progressLine(_ i: Int, of n: Int) -> String { "Importing \(i) of \(n)…" }

    /// `failedPicks` are picks that never reached the importer (the picker could not copy them): counted as unreadable.
    static func resultLine(_ r: ImportResult, failedPicks: Int = 0) -> String {
        [(r.imported.count, "imported"), (r.alreadyHere, "already here"), (r.unreadable + failedPicks, "could not be read")]
            .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: " · ")
    }

    /// Marks the model busy as the picker returns, before its files are copied.
    func begin() { busy = true }

    func run(_ items: [ImportItem], failedPicks: Int = 0) async {
        guard !running else { return }
        running = true; busy = true
        defer { running = false; busy = false }
        clearResult()
        guard !items.isEmpty else {
            finish(ImportResult(imported: [], alreadyHere: 0, unreadable: 0, rollID: nil), failedPicks)
            return
        }
        AccessibilityNotification.Announcement(Self.progressLine(1, of: items.count)).post()
        progress = (0, items.count)
        let (stream, feed) = AsyncStream.makeStream(of: [Int].self)
        let shown = Task { @MainActor in
            for await p in stream { progress = (p[0], p[1]); progressLog.append(Self.progressLine(p[0], of: p[1])) }
        }
        let r = await runner(items) { feed.yield([$0, $1]) }
        feed.finish()
        await shown.value
        progress = nil
        finish(r, failedPicks)
        await reload()
    }

    private func finish(_ r: ImportResult, _ failedPicks: Int) {
        let line = Self.resultLine(r, failedPicks: failedPicks)
        result = line.isEmpty ? nil : line
        guard result != nil else { return }
        AccessibilityNotification.Announcement(line).post()
        clearing = Task { try? await Task.sleep(for: .seconds(6)); if !Task.isCancelled { result = nil } }
    }

    func clearResult() { clearing?.cancel(); result = nil }
}
