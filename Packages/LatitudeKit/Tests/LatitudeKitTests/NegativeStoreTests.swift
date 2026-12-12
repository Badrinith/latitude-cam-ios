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
    /// Depth is not a picture: a frame keeps at least one picture layer, so its last picture cannot go while depth stays.
    func testDepthIsATiffAndNeverTheLastPicture() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory(), store = try NegativeStore(root: root)
        var n = make(layers: [.processed, .depth]); n.processed = true
        try await store.add(n, files: [.processed: try file(10, in: src, "a.heic"), .depth: try file(5, in: src, "d.tiff")])
        let depth = try await store.url(for: .depth, of: n.id)
        XCTAssertEqual(depth.lastPathComponent, "depth.tiff")
        do { try await store.delete(layer: .processed, of: n.id); XCTFail("expected lastLayer") }
        catch { XCTAssertEqual(error as? StoreError, .lastLayer) }
        try await store.delete(layer: .depth, of: n.id)
        let back = try await store.negative(n.id)
        XCTAssertEqual(back.layers, [.processed])
        XCTAssertFalse(FileManager.default.fileExists(atPath: depth.path))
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

    // MARK: record schema (final fix item 3)

    private func writeRecord(_ json: String, id: UUID, in root: URL) throws -> URL {
        let folder = root.appendingPathComponent(id.uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let u = folder.appendingPathComponent("record.json"); try Data(json.utf8).write(to: u); return u
    }
    func testRecordFromAFutureVersionLoadsAndKeepsWhatItDoesNotKnow() async throws {
        let root = try temporaryDirectory(), store = try NegativeStore(root: root), id = UUID(), roll = UUID()
        let json = """
        {"schema":2,"id":"\(id.uuidString)","rollID":"\(roll.uuidString)","shotAt":700000000,\
        "recipe":{"version":1,"film":{"stockID":"neutral-200","strength":1,"grain":0.18,"grainSize":0.4},"exposure":0},\
        "layers":["sensorRAW","liveVideo"],"stackedFrames":{"count":3}}
        """
        let record = try writeRecord(json, id: id, in: root)
        let n = try await store.negative(id)
        XCTAssertEqual(n.rollID, roll); XCTAssertEqual(n.layers, [.sensorRAW]); XCTAssertFalse(n.processed); XCTAssertNil(n.photosAssetID)
        let damaged = await store.damagedNegatives()
        XCTAssertTrue(damaged.isEmpty)
        var bright = Recipe.neutral; bright.exposure = 1
        try await store.setRecipe(bright, for: id)
        let back = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: record)) as? [String: Any])
        XCTAssertEqual(back["stackedFrames"] as? [String: Int], ["count": 3])
        XCTAssertEqual(back["layers"] as? [String], ["sensorRAW", "liveVideo"])
        XCTAssertEqual(back["schema"] as? Int, 2)
        let again = try await store.negative(id)
        XCTAssertEqual(again.recipe, bright)
    }
    func testOnlyIdRollAndTimeAreRequired() async throws {
        let root = try temporaryDirectory(), store = try NegativeStore(root: root)
        let ok = UUID(), noID = UUID(), badRoll = UUID()
        _ = try writeRecord(#"{"id":"\#(ok.uuidString)","rollID":"\#(UUID().uuidString)","shotAt":1}"#, id: ok, in: root)
        _ = try writeRecord(#"{"schema":1,"rollID":"\#(UUID().uuidString)","shotAt":1,"layers":["sensorRAW"]}"#, id: noID, in: root)
        _ = try writeRecord(#"{"id":"\#(badRoll.uuidString)","rollID":7,"shotAt":1}"#, id: badRoll, in: root)
        let n = try await store.negative(ok)
        XCTAssertEqual(n.recipe, .neutral); XCTAssertEqual(n.layers, []); XCTAssertFalse(n.processed); XCTAssertNil(n.photosAssetID)
        for id in [noID, badRoll] {
            do { _ = try await store.negative(id); XCTFail("expected damagedRecord") }
            catch { XCTAssertEqual(error as? StoreError, .damagedRecord(id)) }
        }
        let damaged = await store.damagedNegatives()
        XCTAssertEqual(Set(damaged), [noID, badRoll])
    }
    func testTodaysRecordRoundTripsByteForByte() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory(), store = try NegativeStore(root: root)
        var n = make(layers: [.sensorRAW, .proRAW, .depth]); n.photosAssetID = "A"; n.recipe.film.unknown["halation"] = .number(0.5)
        try await store.add(n, files: [.sensorRAW: try file(1, in: src, "a.dng"), .proRAW: try file(1, in: src, "b.dng"), .depth: try file(1, in: src, "c.bin")])
        let record = root.appendingPathComponent(n.id.uuidString).appendingPathComponent("record.json")
        let first = try Data(contentsOf: record)
        try await store.setPhotosAssetID("A", for: n.id)          // read, then write back unchanged
        XCTAssertEqual(try Data(contentsOf: record), first)
        let back = try await store.negative(n.id)
        XCTAssertEqual(back, n)
    }

    func testThePhotosRecipeDigestIsKeptAndReadBack() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory(), store = try NegativeStore(root: root)
        let n = make()
        try await store.add(n, files: [.sensorRAW: try file(1, in: src, "a.dng")])
        let before = try await store.negative(n.id)
        XCTAssertNil(before.photosRecipeDigest)
        try await store.setPhotosRecipeDigest("0123456789abcdef", for: n.id)
        let back = try await NegativeStore(root: root).negative(n.id)
        XCTAssertEqual(back.photosRecipeDigest, "0123456789abcdef")
        XCTAssertTrue(back.unknown.isEmpty)
    }

    func testTheCapturedWhiteRoundTripsAndOldRecordsHaveNone() throws {
        var n = make(); n.white = CapturedWhite(kelvin: 5200, tint: 18, greyCard: true)
        let data = try JSONEncoder().encode(n)
        XCTAssertEqual(try JSONDecoder().decode(Negative.self, from: data).white, n.white)
        let old = #"{"id":"\#(UUID().uuidString)","rollID":"\#(UUID().uuidString)","shotAt":1,"foo":"bar"}"#
        let back = try JSONDecoder().decode(Negative.self, from: Data(old.utf8))
        XCTAssertNil(back.white)
        let text = String(decoding: try JSONEncoder().encode(back), as: UTF8.self)
        XCTAssertFalse(text.contains("\"white\"")); XCTAssertTrue(text.contains("\"foo\""))
    }

    func testLostHighlightsRoundTripAndOldRecordsHaveNone() throws {
        var n = make(); n.lost = 0.02
        let data = try JSONEncoder().encode(n)
        XCTAssertEqual(try JSONDecoder().decode(Negative.self, from: data).lost, 0.02)
        let old = #"{"id":"\#(UUID().uuidString)","rollID":"\#(UUID().uuidString)","shotAt":1,"foo":"bar"}"#
        let back = try JSONDecoder().decode(Negative.self, from: Data(old.utf8))
        XCTAssertNil(back.lost)
        let text = String(decoding: try JSONEncoder().encode(back), as: UTF8.self)
        XCTAssertFalse(text.contains("\"lost\"")); XCTAssertTrue(text.contains("\"foo\""))
    }

    func testASourceRoundTripsAndOldRecordsHaveNone() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory(), store = try NegativeStore(root: root)
        let n = make(layers: [.sensorRAW, .proRAW])
        try await store.add(n, files: [.sensorRAW: try file(1, in: src, "a.dng"), .proRAW: try file(1, in: src, "b.dng")])
        try await store.setSource(.proRAW, for: n.id)
        let source = try await store.negative(n.id).source
        XCTAssertEqual(source, .proRAW)
        let old = #"{"id":"\#(UUID().uuidString)","rollID":"\#(UUID().uuidString)","shotAt":1,"foo":"bar"}"#
        let back = try JSONDecoder().decode(Negative.self, from: Data(old.utf8))
        XCTAssertNil(back.source)
        let text = String(decoding: try JSONEncoder().encode(back), as: UTF8.self)
        XCTAssertFalse(text.contains("\"source\"")); XCTAssertTrue(text.contains("\"foo\""))
    }
    func testASourceWhoseLayerIsMissingIsRefused() async throws {
        let store = try NegativeStore(root: try temporaryDirectory()), src = try temporaryDirectory()
        let n = make()
        try await store.add(n, files: [.sensorRAW: try file(1, in: src, "a.dng")])
        do { try await store.setSource(.proRAW, for: n.id); XCTFail("expected layerMissing") }
        catch { XCTAssertEqual(error as? StoreError, .layerMissing(.proRAW)) }
    }
    func testDeletingTheSourceLayerFallsBack() async throws {
        let store = try NegativeStore(root: try temporaryDirectory()), src = try temporaryDirectory()
        let n = make(layers: [.sensorRAW, .proRAW])
        try await store.add(n, files: [.sensorRAW: try file(1, in: src, "a.dng"), .proRAW: try file(1, in: src, "b.dng")])
        try await store.setSource(.proRAW, for: n.id)
        try await store.delete(layer: .proRAW, of: n.id)
        let back = try await store.negative(n.id)
        XCTAssertNil(back.source)
        XCTAssertEqual(Source.chosen(for: back), .sensorRAW)
    }
    func testBytesPerLayer() async throws {
        let store = try NegativeStore(root: try temporaryDirectory()), src = try temporaryDirectory()
        let n = make(layers: [.sensorRAW, .proRAW])
        try await store.add(n, files: [.sensorRAW: try file(10, in: src, "a.dng"), .proRAW: try file(20, in: src, "b.dng")])
        let sizes = try await store.bytes(of: n.id)
        XCTAssertEqual(sizes, [.sensorRAW: 10, .proRAW: 20])
        try FileManager.default.removeItem(at: try await store.url(for: .proRAW, of: n.id))
        let after = try await store.bytes(of: n.id)
        XCTAssertEqual(after, [.sensorRAW: 10, .proRAW: 0])
    }

    // MARK: listing every negative (final fix item 4)

    func testEveryNegativeIsListedOldestFirstWhateverItsRoll() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory(), store = try NegativeStore(root: root)
        let roll = UUID(), orphanRoll = UUID()
        let a = Negative(id: UUID(), rollID: roll, shotAt: Date(timeIntervalSince1970: 300), recipe: .neutral, layers: [.sensorRAW], processed: false, photosAssetID: nil)
        let b = Negative(id: UUID(), rollID: roll, shotAt: Date(timeIntervalSince1970: 100), recipe: .neutral, layers: [.sensorRAW], processed: false, photosAssetID: nil)
        let orphan = Negative(id: UUID(), rollID: orphanRoll, shotAt: Date(timeIntervalSince1970: 200), recipe: .neutral, layers: [.sensorRAW], processed: false, photosAssetID: nil)
        for n in [a, b, orphan] { try await store.add(n, files: [.sensorRAW: try file(1, in: src, "\(n.id).dng")]) }
        let all = await store.allNegatives()
        XCTAssertEqual(all.map(\.id), [b.id, orphan.id, a.id])
        let rolls = await store.rollIDs()
        XCTAssertEqual(rolls, [roll, orphanRoll])
        // Found without knowing its roll, so it can be deleted.
        let found = try XCTUnwrap(all.first { $0.rollID == orphanRoll })
        try await store.delete(found.id)
        let after = await store.rollIDs()
        XCTAssertEqual(after, [roll])
    }
    func testAnEmptyStoreListsNothing() async throws {
        let store = try NegativeStore(root: try temporaryDirectory())
        let all = await store.allNegatives(), rolls = await store.rollIDs()
        XCTAssertTrue(all.isEmpty); XCTAssertTrue(rolls.isEmpty)
    }
}
