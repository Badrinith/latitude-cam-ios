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
        XCTAssertEqual(m.files.map(\.lastPathComponent), ["Latitude Roll 1 01.jpg", "Latitude Roll 1 02.jpg"])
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

    func testHDRHasNoOptions() {
        XCTAssertNil(Destination.hdr.options)
        XCTAssertEqual(Destination.web.options, .web)
        XCTAssertEqual(Destination.web.formats, [.jpeg, .heif10])
        XCTAssertEqual(Destination.print.formats, [.tiff16])
    }

    func testChoosingADestinationResetsOptions() async throws {
        let (m, _, _) = try await make(frames: 1)
        m.options.fit = .clip
        m.choose(.print)
        XCTAssertEqual(m.options, .print)
        m.choose(.hdr)                                   // not available: nothing changes
        XCTAssertEqual(m.destination, .print)
    }
}
