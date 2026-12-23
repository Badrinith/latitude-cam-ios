import XCTest
import LatitudeKit
@testable import Latitude2

@MainActor final class GalleryModelTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!
    private var lastImages: FrameImages!
    private let day = Date(timeIntervalSince1970: 1_700_000_000)    // 14 Nov 2023, UTC

    private func make() throws -> (GalleryModel, Darkroom, MemoryPhotoLibrary, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let library = MemoryPhotoLibrary()
        let darkroom = try Darkroom(root: root, library: library)
        let images = FrameImages(developer: darkroom.developer, store: darkroom.store, cacheFolder: root.appendingPathComponent("cache"))
        lastImages = images
        let model = GalleryModel(darkroom: darkroom, images: images, locale: Locale(identifier: "en_US_POSIX"), timeZone: utc)
        return (model, darkroom, library, root)
    }

    @discardableResult
    private func shoot(_ d: Darkroom, roll: UUID, at: Date, asset: String? = nil, in dir: URL) async throws -> Negative {
        let n = Negative(id: UUID(), rollID: roll, shotAt: at, recipe: .neutral, layers: [.processed], processed: true, photosAssetID: asset)
        try await d.store.add(n, files: [.processed: try ProcessedHEIF.grey(100, in: dir)])
        return n
    }

    private func eventually(_ what: String, _ ok: () -> Bool) async throws {
        for _ in 0..<40 where !ok() { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(ok(), what)
    }

    func testEmptyStoreIsLoadedAndEmpty() async throws {
        let (m, _, _, _) = try make()
        await m.load()
        XCTAssertTrue(m.loaded); XCTAssertTrue(m.rolls.isEmpty)
    }

    func testRollsNewestFirstFramesOldestFirstWithBytesAndSubtitle() async throws {
        let (m, d, _, root) = try make()
        let first = try await d.rolls.startNew(stockID: "neutral-200", length: nil, at: day)
        let second = try await d.rolls.startNew(stockID: "neutral-200", length: nil, at: day.addingTimeInterval(86_400 * 3))
        let a = try await shoot(d, roll: first.id, at: day.addingTimeInterval(20), in: root)
        let b = try await shoot(d, roll: first.id, at: day.addingTimeInterval(10), in: root)
        try await shoot(d, roll: second.id, at: day.addingTimeInterval(86_400 * 3), in: root)
        await m.load()
        XCTAssertEqual(m.rolls.map(\.number), [2, 1])
        XCTAssertEqual(m.rolls[1].frames.map(\.id), [b.id, a.id])
        let bytes = await d.store.bytes(inRoll: first.id)
        XCTAssertEqual(m.rolls[1].bytes, bytes); XCTAssertGreaterThan(bytes, 0)
        XCTAssertEqual(m.rolls[1].title, "Roll 01")
        XCTAssertEqual(m.rolls[1].subtitle, "Neutral 200, 2 frames, 14 Nov")
        XCTAssertEqual(m.rolls[0].subtitle, "Neutral 200, 1 frame, 17 Nov")
        XCTAssertEqual(m.rolls[0].countLine, "1 frame, 17 Nov")
        let r = FilmStock.stock(id: "neutral-200").latitude()
        XCTAssertEqual(m.rolls[0].bracket, Int((r.upperBound - r.lowerBound).rounded()))
        XCTAssertEqual(m.rolls[0].filmLine, "Neutral 200, \(m.rolls[0].bracket) stops")
        XCTAssertEqual(m.inCamera, second.id)       // the book's newest roll is the one in the camera
    }

    func testFramesOfAnUnknownRollAreKeptAndNumberedAfterKnownRolls() async throws {
        let (m, d, _, root) = try make()
        let known = try await d.rolls.startNew(stockID: "neutral-200", length: nil, at: day)
        try await shoot(d, roll: known.id, at: day, in: root)
        let lostRoll = UUID()      // started earlier than the known roll, yet numbered after it
        let early = try await shoot(d, roll: lostRoll, at: day.addingTimeInterval(-86_400), in: root)
        try await shoot(d, roll: lostRoll, at: day.addingTimeInterval(5), in: root)
        await m.load()
        XCTAssertEqual(m.rolls.count, 2)
        let lost = try XCTUnwrap(m.rolls.first { $0.id == lostRoll })
        XCTAssertEqual(lost.number, 2); XCTAssertEqual(lost.frames.count, 2)
        XCTAssertEqual(lost.roll.startedAt, early.shotAt); XCTAssertEqual(lost.roll.stockID, "neutral-200")
        XCTAssertEqual(lost.dateText, "13 Nov")
        XCTAssertEqual(m.rolls.first { $0.id == known.id }?.number, 1)
    }

    func testANegativeAddedWhileFollowingAppears() async throws {
        let (m, d, _, root) = try make()
        let roll = try await d.rolls.startNew(stockID: "neutral-200", length: nil, at: day)
        let task = Task { await m.follow() }; defer { task.cancel() }
        try await eventually("loaded") { m.loaded }
        try await shoot(d, roll: roll.id, at: day, in: root)
        try await eventually("frame appears") { m.rolls.first?.frames.count == 1 }
    }

    func testPhotosLinkArrivingWhileFollowingFlipsInPhotos() async throws {
        let (m, d, lib, root) = try make()
        let roll = try await d.rolls.startNew(stockID: "neutral-200", length: nil, at: day)
        let n = try await shoot(d, roll: roll.id, at: day, in: root)
        let id = try await lib.save(photo: try ProcessedHEIF.grey(50, in: root), raw: nil, shotAt: day)
        let task = Task { await m.follow() }; defer { task.cancel() }
        try await eventually("loaded") { m.loaded }
        XCTAssertFalse(m.inPhotos(try XCTUnwrap(m.rolls.first?.frames.first)))
        try await d.store.setPhotosAssetID(id, for: n.id)
        try await eventually("in photos") { m.rolls.first?.frames.first.map(m.inPhotos) == true }
    }

    func testAnAssetForgottenInPhotosReadsFalseAfterLoad() async throws {
        let (m, d, lib, root) = try make()
        let roll = try await d.rolls.startNew(stockID: "neutral-200", length: nil, at: day)
        let id = try await lib.save(photo: try ProcessedHEIF.grey(50, in: root), raw: nil, shotAt: day)
        try await shoot(d, roll: roll.id, at: day, asset: id, in: root)
        await m.load()
        XCTAssertTrue(m.inPhotos(m.rolls[0].frames[0]))
        lib.forgetInPhotos(id)
        await m.load()
        XCTAssertFalse(m.inPhotos(m.rolls[0].frames[0]))
    }

    func testDeleteRemovesTheFrameAndAnEmptiedRollDisappears() async throws {
        let (m, d, _, root) = try make()
        let roll = try await d.rolls.startNew(stockID: "neutral-200", length: nil, at: day)
        let a = try await shoot(d, roll: roll.id, at: day, in: root)
        let b = try await shoot(d, roll: roll.id, at: day.addingTimeInterval(1), in: root)
        await m.load()
        try await m.delete(a.id, confirmed: true)
        XCTAssertEqual(m.rolls[0].frames.map(\.id), [b.id])
        try await m.delete(b.id, confirmed: true)
        XCTAssertTrue(m.rolls.isEmpty)
    }

    /// Photos asks about its own copy, and both go or both stay; with none there the app has to ask; an edit on its way lands first.
    func testDeleteTakesThePhotosCopyToo() async throws {
        let (m, d, lib, root) = try make()
        let roll = try await d.rolls.startNew(stockID: "neutral-200", length: nil, at: day)
        let id = try await lib.save(photo: try ProcessedHEIF.grey(50, in: root), raw: nil, shotAt: day)
        let a = try await shoot(d, roll: roll.id, at: day, asset: id, in: root), b = try await shoot(d, roll: roll.id, at: day, in: root)
        lib.keepNextDelete = true
        let kept = try await m.delete(a.id) { XCTFail("it stays") }; XCTAssertEqual(kept, .kept)
        var there = await lib.existing([id]); XCTAssertEqual(there, [id]); XCTAssertEqual(m.rolls[0].frames.count, 2)
        d.updatePhotos(a.id)
        let gone = try await m.delete(a.id); XCTAssertEqual(gone, .gone)
        there = await lib.existing(lib.saved.map(\.id)); XCTAssertTrue(there.isEmpty); XCTAssertEqual(m.rolls[0].frames.map(\.id), [b.id])
        let asks = try await m.delete(b.id) { XCTFail("not asked yet") }; XCTAssertEqual(asks, .unasked); XCTAssertEqual(m.rolls[0].frames.count, 1)
        let sure = try await m.delete(b.id, confirmed: true); XCTAssertEqual(sure, .gone); XCTAssertTrue(m.rolls.isEmpty)
    }

    func testTheLastFramesRollStaysUntilItsPictureHasLanded() async throws {
        let (m, d, _, root) = try make()
        let roll = try await d.rolls.startNew(stockID: "neutral-200", length: nil, at: day)
        let a = try await shoot(d, roll: roll.id, at: day, in: root)
        let task = Task { await m.follow() }; defer { task.cancel() }
        try await eventually("loaded") { m.loaded }
        try await m.delete(a.id, confirmed: true) {
            try? await Task.sleep(for: .milliseconds(300))      // time for the store's own change to be followed
            XCTAssertEqual(m.rolls.first?.frames.map(\.id), [a.id])
        }
        XCTAssertTrue(m.rolls.isEmpty)
    }

    func testDeleteRAWsEmptiesOnlyThatRoll() async throws {
        let (m, d, _, root) = try make()
        let one = try await d.rolls.startNew(stockID: "neutral-200", length: nil, at: day)
        let two = try await d.rolls.startNew(stockID: "neutral-200", length: nil, at: day.addingTimeInterval(100))
        try await shoot(d, roll: one.id, at: day, in: root)
        try await shoot(d, roll: two.id, at: day.addingTimeInterval(100), in: root)
        await m.load()
        try await m.deleteRAWs(m.rolls.first { $0.id == one.id }!.frames.map(\.id))
        XCTAssertEqual(m.rolls.map(\.id), [two.id])
        XCTAssertEqual(m.rolls[0].frames.count, 1)
    }

    func testAFailedFilmChangeStillReloads() async throws {
        let (m, d, _, root) = try make()
        let roll = try await d.rolls.startNew(stockID: "neutral-200", length: nil, at: day)
        let n = try await shoot(d, roll: roll.id, at: day, in: root)
        await m.load()
        let folder = root.appendingPathComponent(n.id.uuidString)     // the store keeps each negative in root/<id>
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        do { _ = try await m.changeFilm(of: roll.id, to: .stock(id: "harvest-200")); XCTFail("the write must fail") } catch {}
        XCTAssertEqual(m.rolls.first?.roll.stockID, "harvest-200", "the book changed, so the gallery shows it")
    }

    private func twoLayers(_ d: Darkroom, roll: UUID, asset: String? = nil, in dir: URL) async throws -> Negative {
        let n = Negative(id: UUID(), rollID: roll, shotAt: day, recipe: .neutral, layers: [.processed, .proRAW], processed: false, photosAssetID: asset)
        try await d.store.add(n, files: [.processed: try ProcessedHEIF.grey(100, in: dir), .proRAW: try ProcessedHEIF.grey(100, in: dir)])
        return n
    }

    func testDeletingALayerKeepsTheFrame() async throws {
        let (m, d, _, root) = try make()
        let roll = try await d.rolls.startNew(stockID: "neutral-200", length: nil, at: day)
        let n = try await twoLayers(d, roll: roll.id, in: root)
        await m.load()
        try await m.deleteLayer(.proRAW, of: n.id)
        XCTAssertEqual(m.rolls.first?.frames.first?.layers, [.processed])
        XCTAssertEqual(m.rolls.first?.id, roll.id)
    }

    func testDevelopFromChangesTheSourceAndTheCachedPicture() async throws {
        let (m, d, _, root) = try make()
        let roll = try await d.rolls.startNew(stockID: "neutral-200", length: nil, at: day)
        let n = try await twoLayers(d, roll: roll.id, in: root)
        await m.load()
        _ = await lastImages.image(n.id, recipe: .neutral, longEdge: 32)
        let before = await lastImages.memoryCount
        XCTAssertGreaterThan(before, 0)
        try await m.developFrom(.processed, for: n.id)
        let after = await lastImages.memoryCount
        XCTAssertEqual(after, 0)
        let stored = try await d.store.negative(n.id)
        XCTAssertEqual(stored.source, .processed)
        XCTAssertEqual(m.rolls.first?.frames.first?.source, .processed)
    }

    func testDeletingTheChosenLayerForgetsTheCacheAndRedevelopsInPhotos() async throws {
        let (m, d, lib, root) = try make()
        let roll = try await d.rolls.startNew(stockID: "neutral-200", length: nil, at: day)
        let n = try await twoLayers(d, roll: roll.id, asset: "A", in: root)
        try await d.store.setSource(.proRAW, for: n.id)
        await m.load()
        _ = await lastImages.image(n.id, recipe: .neutral, longEdge: 32)
        try await m.deleteLayer(.proRAW, of: n.id)
        let cached = await lastImages.memoryCount
        XCTAssertEqual(cached, 0)
        let back = try await d.store.negative(n.id)
        XCTAssertEqual(Source.chosen(for: back), .processed)
        try await eventually("photos re-developed") { lib.saved.count == 1 }
    }

    func testDeletingAnotherLayerLeavesPhotosAlone() async throws {
        let (m, d, lib, root) = try make()
        let roll = try await d.rolls.startNew(stockID: "neutral-200", length: nil, at: day)
        let n = try await twoLayers(d, roll: roll.id, asset: "A", in: root)
        try await d.store.setSource(.proRAW, for: n.id)
        await m.load()
        try await m.deleteLayer(.processed, of: n.id)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(lib.saved.count, 0)
    }

    func testRecipeFileHoldsTheNewestFramesRecipe() async throws {
        let (m, d, _, root) = try make()
        let roll = try await d.rolls.startNew(stockID: "neutral-200", length: nil, at: day)
        var warm = Recipe.neutral; warm.exposure = 0.5
        try await shoot(d, roll: roll.id, at: day, in: root)
        let n = Negative(id: UUID(), rollID: roll.id, shotAt: day.addingTimeInterval(10), recipe: warm, layers: [.processed], processed: true, photosAssetID: nil)
        try await d.store.add(n, files: [.processed: try ProcessedHEIF.grey(100, in: root)])
        await m.load()
        let url = try XCTUnwrap(try m.recipeFile(for: roll.id))
        XCTAssertEqual(url.lastPathComponent, "Neutral 200 — Roll 01.latrecipe")
        XCTAssertEqual(try JSONDecoder().decode(Recipe.self, from: Data(contentsOf: url)), warm)
    }

    func testAnEmptyRollHasNoRecipeFile() async throws {
        let (m, _, _, _) = try make()
        await m.load()
        XCTAssertNil(try m.recipeFile(for: UUID()))
    }

    func testTheRecipeFileNameCannotMakeAPath() {
        XCTAssertEqual(GalleryModel.recipeFileName(stock: "A/B:C", title: "Roll/1:"), "ABC — Roll1.latrecipe")
    }

    private func shootImported(_ d: Darkroom, roll: UUID, at: Date, importedAt: Date, in dir: URL) async throws {
        var n = Negative(id: UUID(), rollID: roll, shotAt: at, recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        n.imported = ImportedFrom(assetID: nil, at: importedAt)
        try await d.store.add(n, files: [.processed: try ProcessedHEIF.grey(100, in: dir)])
    }

    func testImportRollIsNotNumberedOrInCamera() async throws {
        let (m, d, _, root) = try make()
        let one = try await d.rolls.startNew(stockID: "neutral-200", length: nil, at: day)
        let imp = try await d.rolls.startImport(at: day.addingTimeInterval(86_400))
        let two = try await d.rolls.startNew(stockID: "neutral-200", length: nil, at: day.addingTimeInterval(86_400 * 2))
        try await shoot(d, roll: one.id, at: day, in: root)
        try await shoot(d, roll: two.id, at: day.addingTimeInterval(86_400 * 2), in: root)
        try await shootImported(d, roll: imp.id, at: day.addingTimeInterval(-86_400 * 400), importedAt: day.addingTimeInterval(86_400), in: root)
        await m.load()
        XCTAssertEqual(m.rolls.map(\.title), ["Roll 02", "Imported 15 Nov 2023", "Roll 01"])
        XCTAssertEqual(m.inCamera, two.id)
    }

    func testAnOrphanOfImportedFramesIsAnImportRollAndTakesNoNumber() async throws {
        let (m, d, _, root) = try make()
        let lost = UUID()
        try await shootImported(d, roll: lost, at: day.addingTimeInterval(-9_000_000), importedAt: day.addingTimeInterval(60), in: root)
        try await shootImported(d, roll: lost, at: day.addingTimeInterval(-8_000_000), importedAt: day, in: root)
        let cam = try await d.rolls.startNew(stockID: "neutral-200", length: nil, at: day)
        try await shoot(d, roll: cam.id, at: day, in: root)
        await m.load()
        XCTAssertEqual(m.rolls.map(\.title), ["Imported 14 Nov 2023", "Roll 01"])
        XCTAssertEqual(m.inCamera, cam.id)
    }
}
