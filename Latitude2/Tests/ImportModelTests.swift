import XCTest
import LatitudeKit
@testable import Latitude2

@MainActor final class ImportModelTests: XCTestCase {
    func testResultLine() {
        func r(_ n: Int, _ a: Int, _ u: Int) -> ImportResult { ImportResult(imported: (0..<n).map { _ in UUID() }, alreadyHere: a, unreadable: u, rollID: nil) }
        XCTAssertEqual(ImportModel.resultLine(r(3, 0, 0)), "3 imported")
        XCTAssertEqual(ImportModel.resultLine(r(3, 1, 2)), "3 imported · 1 already here · 2 could not be read")
        XCTAssertEqual(ImportModel.resultLine(r(0, 2, 0)), "2 already here")
    }

    /// What each fetch saw when it was called, and what was already in the store then.
    @MainActor private final class Seen { var lines: [String?] = []; var stored: [Int] = [] }

    /// Picks as the picker hands them back: each fetch returns its file (nil fails), noting the model's line and the store's size.
    private func fetches(_ items: [ImportItem?], model: @escaping @MainActor () -> ImportModel?, darkroom: Darkroom, seen: Seen,
                         wait: Duration = .zero) -> [ImportModel.Fetch] {
        let store = darkroom.store
        return items.map { item -> ImportModel.Fetch in {
            let count = await store.allNegatives().count
            await MainActor.run { seen.lines.append(model()?.line); seen.stored.append(count) }
            try? await Task.sleep(for: wait)
            return item
        } }
    }

    func testPicksStreamIntoOneRollWithProgressAndCleanup() async throws {
        let (d, dir) = try rig()
        let items = try (0..<3).map { ImportItem(file: try ProcessedHEIF.grey(UInt8(100 + $0), in: dir), assetID: "a\($0)", created: nil) }
        var reloaded = 0
        let model = ImportModel(importer: d.importer, reload: { reloaded += 1 })
        let seen = Seen()
        await model.run(fetches(items, model: { model }, darkroom: d, seen: seen), folder: dir)
        // Progress is shown before each pick is copied, and each pick is in the store before the next one is copied.
        XCTAssertEqual(seen.lines, ["Importing 1 of 3…", "Importing 2 of 3…", "Importing 3 of 3…"])
        XCTAssertEqual(seen.stored, [0, 1, 2])
        XCTAssertEqual(model.progressLog, ["Importing 1 of 3…", "Importing 2 of 3…", "Importing 3 of 3…"])
        XCTAssertNil(model.progress)
        XCTAssertEqual(model.result, "3 imported")
        XCTAssertEqual(reloaded, 1)
        let all = await d.store.allNegatives()
        XCTAssertEqual(all.count, 3); XCTAssertEqual(Set(all.map(\.rollID)).count, 1)
        let rolls = await d.rolls.all(); XCTAssertEqual(rolls.filter(\.imported).count, 1)
        for i in items { XCTAssertFalse(FileManager.default.fileExists(atPath: i.file.path)) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.path))       // the temporary folder is gone
    }

    func testPreferredTypePicksRAW() {
        XCTAssertEqual(PhotoPicker.preferredType(["public.jpeg", "com.adobe.raw-image"]), "com.adobe.raw-image")
        XCTAssertEqual(PhotoPicker.preferredType(["public.heic"]), "public.heic")
    }

    func testImportButtonIsLabelled() {
        XCTAssertEqual(ImportModel.label, "Import")
        XCTAssertEqual(ImportModel.hint, "Open photos from your library.")
        XCTAssertEqual(ImportModel.symbol, "square.and.arrow.down")
    }

    private func rig() throws -> (Darkroom, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let dir = root.appendingPathComponent("picked")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (try Darkroom(root: root, library: MemoryPhotoLibrary()), dir)
    }

    func testCorruptFileAndFailedPicksAreCounted() async throws {
        let (d, dir) = try rig()
        let bad = dir.appendingPathComponent("bad.jpg"); try Data("nope".utf8).write(to: bad)
        let items = [ImportItem(file: try ProcessedHEIF.grey(90, in: dir), assetID: "a", created: nil),
                     ImportItem(file: try ProcessedHEIF.grey(91, in: dir), assetID: "b", created: nil),
                     ImportItem(file: bad, assetID: "c", created: nil)]
        let m = ImportModel(importer: d.importer), seen = Seen()
        await m.run(fetches(items.map(Optional.some) + [nil], model: { nil }, darkroom: d, seen: seen))      // the last pick could not be copied
        XCTAssertEqual(m.result, "2 imported · 2 could not be read")
        let (d2, dir2) = try rig()
        await ImportModel(importer: d2.importer).run(fetches([nil, nil], model: { nil }, darkroom: d2, seen: seen), folder: dir2)
        let rolls = await d2.rolls.all(); XCTAssertTrue(rolls.isEmpty)                     // all failed: no roll
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir2.path))
    }

    func testBusySpansCopyAndRunAndSecondRunIsRefused() async throws {
        let (d, dir) = try rig()
        let item = ImportItem(file: try ProcessedHEIF.grey(80, in: dir), assetID: "z", created: nil)
        let m = ImportModel(importer: d.importer), seen = Seen()
        XCTAssertFalse(m.busy)
        m.begin()
        XCTAssertTrue(m.busy)                       // as the picker returns, before the run starts
        let first = Task { await m.run(fetches([item], model: { nil }, darkroom: d, seen: seen, wait: .milliseconds(200))) }
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(m.busy)                       // while the pick is still copying
        let other = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        await m.run(fetches([item], model: { nil }, darkroom: d, seen: seen), folder: other)   // refused: the model is mid-run
        XCTAssertFalse(FileManager.default.fileExists(atPath: other.path))                    // its folder is still removed
        await first.value
        XCTAssertFalse(m.busy)
        XCTAssertEqual(m.result, "1 imported")
    }
}
