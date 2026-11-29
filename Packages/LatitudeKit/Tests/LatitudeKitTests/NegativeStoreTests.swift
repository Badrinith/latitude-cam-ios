import XCTest
@testable import LatitudeKit

final class NegativeStoreTests: XCTestCase {
    private func file(_ bytes: Int, in dir: URL, _ name: String) throws -> URL {
        let u = dir.appendingPathComponent(name); try Data(count: bytes).write(to: u); return u
    }
    private func make(roll: UUID = UUID(), layers: Set<Layer> = [.sensorRAW]) -> Negative {
        Negative(id: UUID(), rollID: roll, shotAt: Date(timeIntervalSince1970: 1_800_000_000), recipe: .neutral,
                 layers: layers, processed: false, photosAssetID: nil)
    }
    func testAddThenReopenSeesTheSameNegative() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory()
        let n = make()
        try await NegativeStore(root: root).add(n, files: [.sensorRAW: try file(1000, in: src, "a.dng")])
        let reopened = try NegativeStore(root: root)
        let back = try await reopened.negative(n.id)
        XCTAssertEqual(back, n)
        let size = await reopened.bytes(inRoll: n.rollID)
        XCTAssertEqual(size, 1000)
    }
    func testDeletedLayerFileIsReportedNotCrashed() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory()
        let n = make(layers: [.sensorRAW, .proRAW]), store = try NegativeStore(root: root)
        try await store.add(n, files: [.sensorRAW: try file(10, in: src, "a.dng"), .proRAW: try file(20, in: src, "b.dng")])
        try FileManager.default.removeItem(at: try await store.url(for: .proRAW, of: n.id))
        let missing = try await store.missingLayers(of: n.id)
        XCTAssertEqual(missing, [.proRAW])
        do { _ = try await store.url(for: .proRAW, of: n.id); XCTFail("expected layerMissing") }
        catch { XCTAssertEqual(error as? StoreError, .layerMissing(.proRAW)) }
    }
    func testReconcileNeverDeletesANegative() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory(), store = try NegativeStore(root: root)
        let kept = make(), gone = make()
        for n in [kept, gone] { try await store.add(n, files: [.sensorRAW: try file(5, in: src, "\(n.id).dng")]) }
        try await store.setPhotosAssetID("A", for: kept.id); try await store.setPhotosAssetID("B", for: gone.id)
        let lost = try await store.reconcile(assetsStillInPhotos: ["A"])
        XCTAssertEqual(lost, [gone.id])
        let after = try await store.negative(gone.id)
        XCTAssertNil(after.photosAssetID)
        let stillThere = try await store.missingLayers(of: gone.id)
        XCTAssertTrue(stillThere.isEmpty)
    }
    func testDeletingOneLayerKeepsTheOthers() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory(), store = try NegativeStore(root: root)
        let n = make(layers: [.sensorRAW, .proRAW])
        try await store.add(n, files: [.sensorRAW: try file(10, in: src, "a.dng"), .proRAW: try file(20, in: src, "b.dng")])
        try await store.delete(layer: .proRAW, of: n.id)
        let size = await store.bytes(inRoll: n.rollID)
        XCTAssertEqual(size, 10)
        let layers = try await store.negative(n.id).layers
        XCTAssertEqual(layers, [.sensorRAW])
    }
    func testRollListsOldestFirstAndUnknownIDThrows() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory(), store = try NegativeStore(root: root), roll = UUID()
        var a = make(roll: roll), b = make(roll: roll)
        a = Negative(id: a.id, rollID: roll, shotAt: Date(timeIntervalSince1970: 200), recipe: .neutral, layers: [.sensorRAW], processed: false, photosAssetID: nil)
        b = Negative(id: b.id, rollID: roll, shotAt: Date(timeIntervalSince1970: 100), recipe: .neutral, layers: [.sensorRAW], processed: false, photosAssetID: nil)
        for n in [a, b] { try await store.add(n, files: [.sensorRAW: try file(1, in: src, "\(n.id).dng")]) }
        let ids = await store.negatives(inRoll: roll).map(\.id)
        XCTAssertEqual(ids, [b.id, a.id])
        do { _ = try await store.negative(UUID()); XCTFail("expected unknownNegative") } catch { XCTAssertTrue(error is StoreError) }
    }

    func testSecondAddWithSameIDThrowsAndKeepsTheFirst() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory(), store = try NegativeStore(root: root)
        let n = make()
        try await store.add(n, files: [.sensorRAW: try file(10, in: src, "a.dng")])
        var other = n; other.photosAssetID = "X"
        do { try await store.add(other, files: [.sensorRAW: try file(99, in: src, "b.dng")]); XCTFail("expected alreadyExists") }
        catch { XCTAssertEqual(error as? StoreError, .alreadyExists(n.id)) }
        let back = try await store.negative(n.id)
        XCTAssertEqual(back, n)
        let size = await store.bytes(inRoll: n.rollID)
        XCTAssertEqual(size, 10)
    }
    func testFailedAddLeavesNothingBehindAndCanBeRetried() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory(), store = try NegativeStore(root: root)
        let n = make(layers: [.sensorRAW, .proRAW])
        let good = try file(10, in: src, "a.dng")
        do { try await store.add(n, files: [.sensorRAW: good, .proRAW: src.appendingPathComponent("nope.dng")]); XCTFail("expected cannotWrite") }
        catch { XCTAssertEqual(error as? StoreError, .cannotWrite) }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), [])
        try await store.add(n, files: [.sensorRAW: good, .proRAW: try file(20, in: src, "b.dng")])
        let size = await store.bytes(inRoll: n.rollID)
        XCTAssertEqual(size, 30)
    }
    func testAddWithFilesNotMatchingLayersThrows() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory(), store = try NegativeStore(root: root)
        let n = make(layers: [.sensorRAW, .proRAW])
        do { try await store.add(n, files: [.sensorRAW: try file(1, in: src, "a.dng")]); XCTFail("expected mismatchedLayers") }
        catch { XCTAssertEqual(error as? StoreError, .mismatchedLayers) }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), [])
    }
    func testDeletingTheOnlyLayerThrowsAndKeepsTheFile() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory(), store = try NegativeStore(root: root)
        let n = make()
        try await store.add(n, files: [.sensorRAW: try file(10, in: src, "a.dng")])
        do { try await store.delete(layer: .sensorRAW, of: n.id); XCTFail("expected lastLayer") }
        catch { XCTAssertEqual(error as? StoreError, .lastLayer) }
        let url = try await store.url(for: .sensorRAW, of: n.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        let back = try await store.negative(n.id)
        XCTAssertEqual(back, n)
    }
    func testDamagedRecordIsReportedAndItsFilesSurvive() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory(), store = try NegativeStore(root: root)
        let n = make()
        try await store.add(n, files: [.sensorRAW: try file(10, in: src, "a.dng")])
        let folder = root.appendingPathComponent(n.id.uuidString)
        try Data("garbage".utf8).write(to: folder.appendingPathComponent("record.json"))
        do { _ = try await store.negative(n.id); XCTFail("expected damagedRecord") }
        catch { XCTAssertEqual(error as? StoreError, .damagedRecord(n.id)) }
        let damaged = await store.damagedNegatives()
        XCTAssertEqual(damaged, [n.id])
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("sensorRAW.dng").path))
        let listed = await store.negatives(inRoll: n.rollID)
        XCTAssertTrue(listed.isEmpty)
        try await store.delete(n.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
    }
    func testReconcileReturnsEveryClearedID() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory(), store = try NegativeStore(root: root)
        let ns = [make(), make(), make()]
        for n in ns {
            try await store.add(n, files: [.sensorRAW: try file(1, in: src, "\(n.id).dng")])
            try await store.setPhotosAssetID("\(n.id)", for: n.id)
        }
        let lost = try await store.reconcile(assetsStillInPhotos: [])
        XCTAssertEqual(Set(lost), Set(ns.map(\.id)))
    }
}
