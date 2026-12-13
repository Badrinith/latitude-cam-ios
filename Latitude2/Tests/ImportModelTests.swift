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

    func testProgressCounts() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let dir = root.appendingPathComponent("picked")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let darkroom = try Darkroom(root: root, library: MemoryPhotoLibrary())
        let items = try (0..<3).map { ImportItem(file: try ProcessedHEIF.grey(UInt8(100 + $0), in: dir), assetID: "a\($0)", created: nil) }
        var reloaded = 0
        let importer = darkroom.importer
        let model = ImportModel(run: { await importer.run($0, now: Date(), progress: $1) }, reload: { reloaded += 1 })
        await model.run(items)
        XCTAssertEqual(model.progressLog, ["Importing 1 of 3…", "Importing 2 of 3…", "Importing 3 of 3…"])
        XCTAssertNil(model.progress)
        XCTAssertEqual(model.result, "3 imported")
        XCTAssertEqual(reloaded, 1)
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
}
