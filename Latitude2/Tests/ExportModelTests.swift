import XCTest
import LatitudeKit
@testable import Latitude2

@MainActor final class ExportModelTests: XCTestCase {
    private let day = Date(timeIntervalSince1970: 1_700_000_000)

    private func make(frames count: Int) async throws -> (ExportModel, Darkroom, [Negative]) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let d = try Darkroom(root: root, library: MemoryPhotoLibrary())
        let roll = UUID()
        var made: [Negative] = []
        for _ in 0..<count {
            let n = Negative(id: UUID(), rollID: roll, shotAt: day, recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
            try await d.store.add(n, files: [.processed: try ProcessedHEIF.grey(100, in: root)])
            made.append(n)
        }
        let frames = made.enumerated().map { ExportModel.Frame(negative: $1, number: $0 + 1) }
        return (ExportModel(darkroom: d, rollTitle: "Roll 1", frames: frames), d, made)
    }

    func testTwoFramesExportToTwoFiles() async throws {
        let (m, _, made) = try await make(frames: 2)
        XCTAssertEqual(m.ids, made.map(\.id))
        await m.run()
        XCTAssertEqual(m.state, .finished(outOfRange: 0))
        XCTAssertEqual(m.files.map(\.lastPathComponent), ["Film-Prograph Roll 1 01.jpg", "Film-Prograph Roll 1 02.jpg"])
        for f in m.files { XCTAssertTrue(FileManager.default.fileExists(atPath: f.path)) }
        XCTAssertTrue(m.skipped.isEmpty)
        m.cancel()
    }

    func testAnUndevelopableFrameIsSkippedAndNamed() async throws {
        let (m, d, made) = try await make(frames: 2)
        try FileManager.default.removeItem(at: try await d.store.url(for: .processed, of: made[0].id))
        await m.run()
        XCTAssertEqual(m.files.count, 1); XCTAssertEqual(m.skipped, [1])
        XCTAssertEqual(m.state, .finished(outOfRange: 0))
    }

    func testEveryFrameFailingIsAFailure() async throws {
        let (m, d, made) = try await make(frames: 1)
        try FileManager.default.removeItem(at: try await d.store.url(for: .processed, of: made[0].id))
        await m.run()
        XCTAssertEqual(m.state, .failed("These frames couldn't be developed."))
    }

    func testCancelRemovesTheFolder() async throws {
        let (m, _, _) = try await make(frames: 2)
        await m.run()
        let folder = try XCTUnwrap(m.files.first).deletingLastPathComponent()
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path))
        m.cancel()
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        XCTAssertEqual(m.state, .ready); XCTAssertTrue(m.files.isEmpty)
    }

    func testHDRWritesAnHDRPhoto() {
        XCTAssertEqual(Destination.hdr.options, .hdrExport)
        XCTAssertEqual(Destination.hdr.formats, [.heif10])
        XCTAssertEqual(Destination.web.options, .web)
        XCTAssertEqual(Destination.web.formats, [.jpeg, .heif10])
        XCTAssertEqual(Destination.print.formats, [.tiff16])
    }

    func testChoosingADestinationResetsOptions() async throws {
        let (m, _, _) = try await make(frames: 1)
        m.options.fit = .clip
        m.choose(.print)
        XCTAssertEqual(m.options, .print)
        m.choose(.hdr)
        XCTAssertEqual(m.destination, .hdr); XCTAssertEqual(m.options, .hdrExport)
    }

    func testHDRExportPassesItsOptionsAndNamesTheFileHeic() async throws {
        var seen: [ExportOptions] = []
        let m = stubbed(frames: 1) { _, url, o in seen.append(o); try self.put(url); return 0 }
        m.choose(.hdr)
        await m.run()
        XCTAssertEqual(seen, [.hdrExport])
        XCTAssertEqual(m.files.map(\.lastPathComponent), ["Film-Prograph Roll 1 01.heic"])
        m.cancel()
    }

    // MARK: fix round 1

    private func stubbed(frames count: Int, rollTitle: String = "Roll 1", _ write: @escaping ExportModel.Writer) -> ExportModel {
        let d = try! Darkroom(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), library: MemoryPhotoLibrary())
        let frames = (1...count).map {
            ExportModel.Frame(negative: Negative(id: UUID(), rollID: UUID(), shotAt: day, recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil), number: $0)
        }
        return ExportModel(darkroom: d, rollTitle: rollTitle, frames: frames, write: write)
    }
    /// A write that stays in flight until `open()`.
    @MainActor private final class Gate {
        var cont: CheckedContinuation<Void, Never>?
        var entered = false
        func wait() async { entered = true; await withCheckedContinuation { cont = $0 } }
        func open() { cont?.resume(); cont = nil }
    }
    private func put(_ url: URL) throws { try Data("x".utf8).write(to: url) }
    private func until(_ ok: () -> Bool) async throws { for _ in 0..<100 where !ok() { try await Task.sleep(for: .milliseconds(20)) } }

    func testCancelMidRunLeavesNothingSkippedAndNoFolder() async throws {
        let gate = Gate()
        let m = stubbed(frames: 2) { _, url, _ in
            await gate.wait()
            struct Late: Error {}
            throw Late()                                    // the in-flight frame fails after the cancel
        }
        let run = Task { await m.run() }
        try await until { gate.entered }
        let folder = FileManager.default.temporaryDirectory
        let before = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix("export-") }
        m.cancel()
        gate.open(); await run.value
        XCTAssertTrue(m.skipped.isEmpty); XCTAssertEqual(m.state, .ready)
        let after = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix("export-") }
        XCTAssertLessThanOrEqual(after.count, before.count - 1)      // its own folder is gone
    }

    func testAnOldRunCannotTouchANewRun() async throws {
        let gate = Gate()
        var calls = 0
        let m = stubbed(frames: 2) { _, url, _ in
            calls += 1
            if calls == 1 { await gate.wait() }
            try self.put(url); return 0
        }
        let old = Task { await m.run() }
        try await until { gate.entered }
        m.cancel()
        await m.run()                                       // a new run, right away
        XCTAssertEqual(m.state, .finished(outOfRange: 0)); XCTAssertEqual(m.files.count, 2)
        gate.open(); await old.value
        XCTAssertEqual(m.state, .finished(outOfRange: 0)); XCTAssertEqual(m.files.count, 2); XCTAssertTrue(m.skipped.isEmpty)
        for f in m.files { XCTAssertTrue(FileManager.default.fileExists(atPath: f.path)) }
        m.cancel()
    }

    func testAFailedExportCanBeRetried() async throws {
        var fail = true
        let m = stubbed(frames: 1) { _, url, _ in
            struct Bad: Error {}
            if fail { throw Bad() }
            try self.put(url); return 0
        }
        await m.run()
        XCTAssertEqual(m.state, .failed("These frames couldn't be developed."))
        fail = false
        await m.run()
        XCTAssertEqual(m.state, .finished(outOfRange: 0)); XCTAssertEqual(m.files.count, 1); XCTAssertTrue(m.skipped.isEmpty)
        m.cancel()
    }

    func testCleanUpRemovesFilesButKeepsTheResult() async throws {
        let m = stubbed(frames: 2) { f, url, _ in
            struct Bad: Error {}
            if f.number == 1 { throw Bad() }
            try self.put(url); return 0.02
        }
        await m.run()
        let file = try XCTUnwrap(m.files.first)
        m.cleanUp()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path))
        XCTAssertTrue(m.files.isEmpty); XCTAssertEqual(m.skipped, [1]); XCTAssertEqual(m.state, .finished(outOfRange: 0.02))
    }

    func testTheRollTitleCannotBreakTheFileName() async throws {
        let m = stubbed(frames: 1, rollTitle: "A/B: C") { _, url, _ in try self.put(url); return 0 }
        await m.run()
        XCTAssertEqual(m.files.first?.lastPathComponent, "Film-Prograph AB C 01.jpg")
        m.cancel()
    }
}
