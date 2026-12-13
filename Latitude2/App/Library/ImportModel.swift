import Foundation
import Observation
import LatitudeKit

/// Runs one import and says how it is going: "Importing 2 of 5…", then a line such as "3 imported · 1 already here".
@MainActor @Observable final class ImportModel {
    static let symbol = "square.and.arrow.down", label = "Import", hint = "Open photos from your library."

    typealias Run = @Sendable ([ImportItem], @escaping @Sendable (Int, Int) -> Void) async -> ImportResult

    var progress: (done: Int, of: Int)?
    var result: String?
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

    static func resultLine(_ r: ImportResult) -> String {
        [(r.imported.count, "imported"), (r.alreadyHere, "already here"), (r.unreadable, "could not be read")]
            .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: " · ")
    }

    func run(_ items: [ImportItem]) async {
        guard !items.isEmpty, progress == nil else { return }
        clearResult()
        progress = (0, items.count)
        let (stream, feed) = AsyncStream.makeStream(of: [Int].self)
        let shown = Task { @MainActor in
            for await p in stream { progress = (p[0], p[1]); progressLog.append(Self.progressLine(p[0], of: p[1])) }
        }
        let r = await runner(items) { feed.yield([$0, $1]) }
        feed.finish()
        await shown.value
        progress = nil
        let line = Self.resultLine(r)
        result = line.isEmpty ? nil : line
        await reload()
        if result != nil { clearing = Task { try? await Task.sleep(for: .seconds(6)); if !Task.isCancelled { result = nil } } }
    }

    func clearResult() { clearing?.cancel(); result = nil }
}
