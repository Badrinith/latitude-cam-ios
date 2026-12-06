import XCTest
@testable import LatitudeKit

final class NegativeStoreCaptureTests: XCTestCase {
    private func negative(_ roll: UUID = UUID()) -> Negative {
        Negative(id: UUID(), rollID: roll, shotAt: Date(timeIntervalSince1970: 1_800_000_000), recipe: .neutral,
                 layers: [.sensorRAW], processed: false, photosAssetID: nil)
    }
    private func file(_ dir: URL, _ name: String, bytes: Int = 64) throws -> URL {
        let u = dir.appendingPathComponent(name); try Data(repeating: 7, count: bytes).write(to: u); return u
    }
    private func stage(_ n: Negative, in root: URL, withRecord: Bool, withLayer: Bool) throws -> URL {
        let s = root.appendingPathComponent(".staging-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: s, withIntermediateDirectories: true)
        if withLayer { _ = try file(s, "sensorRAW.dng") }
        if withRecord { try JSONEncoder().encode(n).write(to: s.appendingPathComponent("record.json")) }
        return s
    }

    func testSweepPromotesACompleteStagingFolderAndRemovesTheRest() async throws {
        let root = try temporaryDirectory(), store = try NegativeStore(root: root)
        let whole = negative(), half = negative(), noLayer = negative()
        _ = try stage(whole, in: root, withRecord: true, withLayer: true)
        _ = try stage(half, in: root, withRecord: false, withLayer: true)
        _ = try stage(noLayer, in: root, withRecord: true, withLayer: false)
        let trash = root.appendingPathComponent(".trash-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)

        let r = try await store.sweep()
        XCTAssertEqual(r.promoted, [whole.id]); XCTAssertEqual(r.removed, 3)
        let back = try await store.negative(whole.id); XCTAssertEqual(back, whole)
        let left = try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.hasPrefix(".") }
        XCTAssertEqual(left, [])
        let none = try await store.missingLayers(of: whole.id); XCTAssertEqual(none, [])
    }
    func testSweepNeverOverwritesAFolderAlreadyInPlace() async throws {
        let root = try temporaryDirectory(), store = try NegativeStore(root: root), n = negative(), src = try temporaryDirectory()
        try await store.add(n, files: [.sensorRAW: try file(src, "a.dng", bytes: 10)])
        _ = try stage(n, in: root, withRecord: true, withLayer: true)          // a stale copy of the same id
        let r = try await store.sweep()
        XCTAssertEqual(r.promoted, []); XCTAssertEqual(r.removed, 1)
        let size = try FileManager.default.attributesOfItem(atPath: try await store.url(for: .sensorRAW, of: n.id).path)[.size] as? Int
        XCTAssertEqual(size, 10)
    }
    func testAddingByMovingLeavesNoCopyBehind() async throws {
        let root = try temporaryDirectory(), store = try NegativeStore(root: root), n = negative(), src = try temporaryDirectory()
        let f = try file(src, "capture.dng")
        try await store.add(n, files: [.sensorRAW: f], moving: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: f.path))
        let back = try await store.negative(n.id); XCTAssertEqual(back, n)
    }
    func testAFailedMoveLeavesTheSourceFiles() async throws {
        let root = try temporaryDirectory(), store = try NegativeStore(root: root), n = negative(), src = try temporaryDirectory()
        let f = try file(src, "capture.dng")
        do { try await store.add(n, files: [.sensorRAW: f, .depth: f], moving: true); XCTFail("mismatched layers must throw") }
        catch { XCTAssertEqual(error as? StoreError, .mismatchedLayers) }
        XCTAssertTrue(FileManager.default.fileExists(atPath: f.path))
    }
    func testAMovingAddThatFailsKeepsTheSourcesAndLeavesNoStaging() async throws {
        let root = try temporaryDirectory(), store = try NegativeStore(root: root), src = try temporaryDirectory()
        var n = negative(); n.layers = [.sensorRAW, .depth]
        let f = try file(src, "capture.dng"), gone = src.appendingPathComponent("depth.bin")
        do { try await store.add(n, files: [.sensorRAW: f, .depth: gone], moving: true); XCTFail("a missing source must throw") }
        catch { XCTAssertEqual(error as? StoreError, .cannotWrite) }
        XCTAssertTrue(FileManager.default.fileExists(atPath: f.path))
        let staging = try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.hasPrefix(".staging-") }
        XCTAssertEqual(staging, [])
    }
    func testProcessedAndRollMoveAreSavedAndAnnounced() async throws {
        let root = try temporaryDirectory(), store = try NegativeStore(root: root), n = negative(), src = try temporaryDirectory()
        let stream = await store.changes(); var it = stream.makeAsyncIterator()
        try await store.add(n, files: [.sensorRAW: try file(src, "a.dng")])
        let other = UUID()
        try await store.setProcessed(true, of: n.id)
        try await store.move(n.id, toRoll: other)
        try await store.delete(n.id)
        var seen: [StoreChange] = []
        for _ in 0..<4 { if let c = await it.next() { seen.append(c) } }
        XCTAssertEqual(seen, [.added(n.id), .changed(n.id), .changed(n.id), .removed(n.id)])
    }
    func testProcessedAndRollMoveRoundTrip() async throws {
        let root = try temporaryDirectory(), store = try NegativeStore(root: root), n = negative(), src = try temporaryDirectory()
        try await store.add(n, files: [.sensorRAW: try file(src, "a.dng")])
        let other = UUID()
        try await store.setProcessed(true, of: n.id); try await store.move(n.id, toRoll: other)
        let back = try await store.negative(n.id)
        XCTAssertTrue(back.processed); XCTAssertEqual(back.rollID, other)
        let inRoll = await store.negatives(inRoll: other); XCTAssertEqual(inRoll.map(\.id), [n.id])
    }
    func testUnknownNegativesThrow() async throws {
        let store = try NegativeStore(root: try temporaryDirectory()), id = UUID()
        do { try await store.setProcessed(true, of: id); XCTFail() } catch { XCTAssertEqual(error as? StoreError, .unknownNegative(id)) }
        do { try await store.move(id, toRoll: UUID()); XCTFail() } catch { XCTAssertEqual(error as? StoreError, .unknownNegative(id)) }
    }
}
