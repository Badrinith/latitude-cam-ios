import XCTest
import LatitudeKit
@testable import Latitude2

@MainActor final class EditSavingTests: XCTestCase {
    private func make(access: LibraryAccess = .full) throws -> (Darkroom, MemoryPhotoLibrary, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let library = MemoryPhotoLibrary(access: access)
        return (try Darkroom(root: root, library: library), library, root)
    }

    /// A processed negative, in Photos when `inPhotos`, as the shutter would leave it.
    private func shoot(_ d: Darkroom, _ library: MemoryPhotoLibrary, inPhotos: Bool, in dir: URL) async throws -> Negative {
        let file = try ProcessedHEIF.grey(100, in: dir)
        let asset = inPhotos ? try await library.save(photo: file, raw: nil, shotAt: Date()) : nil
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: asset)
        try await d.store.add(n, files: [.processed: file])
        return n
    }

    private func edited() -> Recipe {
        var r = Recipe.neutral
        r.exposure = 0.7; r.contrast = 0.3; r.curve.red = [0, 0.3, 0.5, 0.75, 1]
        r.version = max(r.version, 2)
        return r
    }

    func testAnEditReplacesThePhotoInPlace() async throws {
        let (d, lib, root) = try make()
        let n = try await shoot(d, lib, inPhotos: true, in: root)
        let asset = try XCTUnwrap(n.photosAssetID), recipe = edited()
        let saved = try await d.saveEdit(n.id, recipe: recipe).value
        XCTAssertEqual(saved, .inPhotos)
        let back = try await d.store.negative(n.id)
        XCTAssertEqual(back.recipe, recipe); XCTAssertEqual(back.photosAssetID, asset)
        XCTAssertEqual(lib.edits[asset]?.adjustment, try recipe.encoded())
        XCTAssertFalse(try XCTUnwrap(lib.edits[asset]?.photo).isEmpty)
        XCTAssertEqual(lib.saved.count, 1)
    }

    func testAPhotoGoneFromPhotosIsAddedAgain() async throws {
        let (d, lib, root) = try make()
        let n = try await shoot(d, lib, inPhotos: true, in: root)
        let old = try XCTUnwrap(n.photosAssetID)
        lib.forgetInPhotos(old)
        let saved = try await d.saveEdit(n.id, recipe: edited()).value
        XCTAssertEqual(saved, .inPhotos)
        XCTAssertEqual(lib.saved.count, 2)
        let back = try await d.store.negative(n.id)
        XCTAssertEqual(back.photosAssetID, lib.saved[1].id); XCTAssertNotEqual(back.photosAssetID, old)
    }

    func testAFrameNotInPhotosIsExported() async throws {
        let (d, lib, root) = try make()
        let n = try await shoot(d, lib, inPhotos: false, in: root)
        let saved = try await d.saveEdit(n.id, recipe: edited()).value
        XCTAssertEqual(saved, .inPhotos)
        XCTAssertEqual(lib.saved.count, 1)
        let back = try await d.store.negative(n.id)
        XCTAssertEqual(back.photosAssetID, lib.saved[0].id)
    }

    func testPhotosOffKeepsTheEditInLatitude() async throws {
        let (d, lib, root) = try make()
        let n = try await shoot(d, lib, inPhotos: true, in: root)
        lib.access = .refused
        let recipe = edited()
        let saved = try await d.saveEdit(n.id, recipe: recipe).value
        XCTAssertEqual(saved, .inLatitudeOnly("Saved in Film-Prograph. Photos is off, so the photo there is unchanged."))
        let back = try await d.store.negative(n.id)
        XCTAssertEqual(back.recipe, recipe)
        XCTAssertEqual(lib.saved.count, 1); XCTAssertTrue(lib.edits.isEmpty)
    }

    func testAFailureInPhotosKeepsTheEditInLatitude() async throws {
        let (d, lib, root) = try make()
        let n = try await shoot(d, lib, inPhotos: false, in: root)
        lib.failNextSave = .couldNotSave("disk")
        let saved = try await d.saveEdit(n.id, recipe: edited()).value
        XCTAssertEqual(saved, .inLatitudeOnly("Saved in Film-Prograph. The photo in Photos could not be updated."))
        let back = try await d.store.negative(n.id)
        XCTAssertEqual(back.recipe, edited()); XCTAssertNil(back.photosAssetID)
    }

    func testAHeldPhotosSaveDoesNotHoldTheStoreWrite() async throws {
        let (d, lib, root) = try make()
        let n = try await shoot(d, lib, inPhotos: false, in: root)
        lib.holdNextSave = .milliseconds(800)
        let start = ContinuousClock.now
        let update = try await d.saveEdit(n.id, recipe: edited())
        XCTAssertLessThan(ContinuousClock.now - start, .milliseconds(400), "the store part waited for Photos")
        let stored = try await d.store.negative(n.id)
        XCTAssertEqual(stored.recipe, edited())
        let early = await Darkroom.result(of: update, within: .milliseconds(50))
        XCTAssertNil(early, "Photos answered before its held save")
        let saved = await update.value
        XCTAssertEqual(saved, .inPhotos)
        XCTAssertEqual(lib.saved.count, 1)
        let back = try await d.store.negative(n.id)
        XCTAssertEqual(back.photosAssetID, lib.saved[0].id)
    }

    func testAStoreFailureTouchesNothing() async throws {
        let (d, lib, root) = try make()
        _ = try await shoot(d, lib, inPhotos: true, in: root)
        do { _ = try await d.saveEdit(UUID(), recipe: edited()); XCTFail("an unknown frame must throw") } catch {}
        XCTAssertEqual(lib.saved.count, 1); XCTAssertTrue(lib.edits.isEmpty)
    }

    // MARK: changing a roll's film

    /// A roll of `frames` processed negatives, oldest first, each with its own edits and a film of its own settings.
    private func roll(_ d: Darkroom, _ library: MemoryPhotoLibrary, frames: Int, inPhotos: Bool, in dir: URL) async throws -> (Roll, [Negative]) {
        let roll = try await d.rolls.startNew(stockID: "neutral-200", length: nil, at: Date())
        var made: [Negative] = []
        for i in 0..<frames {
            let file = try ProcessedHEIF.grey(UInt8(100 + i), in: dir)
            let asset = inPhotos ? try await library.save(photo: file, raw: nil, shotAt: Date()) : nil
            var r = edited(); r.exposure = Double(i) / 10
            r.film = FilmSetting(stockID: "neutral-200", strength: 0.6, grain: 0.1, grainSize: 0.7, fade: 0.2, push: 1,
                                 unknown: ["future": .string("kept")])
            let n = Negative(id: UUID(), rollID: roll.id, shotAt: Date(timeIntervalSince1970: 1_000 + Double(i)), recipe: r,
                             layers: [.processed], processed: true, photosAssetID: asset)
            try await d.store.add(n, files: [.processed: file])
            made.append(n)
        }
        return (roll, made)
    }

    func testChangingARollsFilmKeepsEveryOtherEdit() async throws {
        let (d, lib, root) = try make()
        let (roll, frames) = try await roll(d, lib, frames: 3, inPhotos: true, in: root)
        let gold = FilmStock.stock(id: "harvest-200")
        let changed = try await d.changeFilm(of: roll.id, to: gold)
        XCTAssertEqual(changed, 3)
        let book = await d.rolls.all()
        XCTAssertEqual(book.first { $0.id == roll.id }?.stockID, gold.id)
        for n in frames {
            var want = n.recipe
            want.film.stockID = gold.id; want.film.grain = gold.grain
            let back = try await d.store.negative(n.id)
            XCTAssertEqual(back.recipe, want)
            XCTAssertEqual(back.recipe.film.strength, 0.6); XCTAssertEqual(back.recipe.film.push, 1)
            XCTAssertEqual(back.recipe.film.unknown["future"], .string("kept"))
        }
    }

    func testChangingFilmSendsEachLinkedFrameToPhotosOnce() async throws {
        let (d, lib, root) = try make()
        let (roll, frames) = try await roll(d, lib, frames: 3, inPhotos: true, in: root)
        _ = try await d.changeFilm(of: roll.id, to: FilmStock.stock(id: "harvest-200"))
        for _ in 0..<100 where lib.edits.count < 3 { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(lib.edits.count, 3); XCTAssertEqual(lib.saved.count, 3)
        for n in frames {
            let back = try await d.store.negative(n.id)
            XCTAssertEqual(lib.edits[try XCTUnwrap(n.photosAssetID)]?.adjustment, try back.recipe.encoded())
        }
    }

    func testChangingFilmWhileAFrameDevelopsGivesOnePhotoWithTheNewFilm() async throws {
        let (d, lib, root) = try make()
        let (roll, frames) = try await roll(d, lib, frames: 1, inPhotos: false, in: root)
        let n = frames[0]
        lib.holdNextSave = .milliseconds(800)
        // The develop of the shot: it has read the old recipe and its save is held, as the shutter's queue would have it.
        let develop = Task { try await d.photos.run {
            let asset = try await lib.save(photo: try await d.store.url(for: .processed, of: n.id), raw: nil, shotAt: n.shotAt)
            try await d.store.setPhotosAssetID(asset, for: n.id)
        } }
        try await Task.sleep(for: .milliseconds(100))
        _ = try await d.changeFilm(of: roll.id, to: FilmStock.stock(id: "harvest-200"))
        try await develop.value
        for _ in 0..<100 where lib.edits.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(lib.saved.count, 1)
        let back = try await d.store.negative(n.id)
        XCTAssertEqual(back.recipe.film.stockID, "harvest-200")
        XCTAssertEqual(lib.edits[try XCTUnwrap(back.photosAssetID)]?.adjustment, try back.recipe.encoded())
    }

    func testAFailedWriteStopsAndThrows() async throws {
        let (d, lib, root) = try make()
        let (roll, frames) = try await roll(d, lib, frames: 3, inPhotos: false, in: root)
        let second = root.appendingPathComponent(frames[1].id.uuidString)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: second.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: second.path) }
        do { _ = try await d.changeFilm(of: roll.id, to: FilmStock.stock(id: "harvest-200")); XCTFail("a failed write must throw") } catch {}
        var after: [String] = []
        for n in frames { after.append(try await d.store.negative(n.id).recipe.film.stockID) }
        XCTAssertEqual(after, ["harvest-200", "neutral-200", "neutral-200"])
    }

    func testFirstSaveOfAnImportedFrameWritesANewPhoto() async throws {
        let (d, lib, root) = try make()
        var n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        n.imported = ImportedFrom(assetID: "picked", at: Date())
        try await d.store.add(n, files: [.processed: try ProcessedHEIF.grey(100, in: root)])
        _ = try await d.saveEdit(n.id, recipe: edited()).value
        XCTAssertEqual(lib.saved.count, 1); XCTAssertNil(lib.saved[0].raw)
        let back = try await d.store.negative(n.id)
        XCTAssertEqual(back.photosAssetID, lib.saved[0].id)
        _ = try await d.saveEdit(n.id, recipe: { var r = edited(); r.exposure = -0.4; return r }()).value
        XCTAssertEqual(lib.saved.count, 1); XCTAssertNotNil(lib.edits[lib.saved[0].id])
    }

    func testChangingFilmLeavesUnsavedImportedFramesOutOfPhotos() async throws {
        let (d, lib, root) = try make()
        let roll = try await d.rolls.startImport(at: Date())
        var made: [Negative] = []
        for i in 0..<3 {
            let file = try ProcessedHEIF.grey(UInt8(100 + i), in: root)
            // The last one was saved once, so it has a photo of its own in Photos.
            let asset = i == 2 ? try await lib.save(photo: file, raw: nil, shotAt: Date()) : nil
            var n = Negative(id: UUID(), rollID: roll.id, shotAt: Date(timeIntervalSince1970: 1_000 + Double(i)), recipe: .neutral,
                             layers: [.processed], processed: true, photosAssetID: asset)
            n.imported = ImportedFrom(assetID: "picked-\(i)", at: Date())
            try await d.store.add(n, files: [.processed: file])
            made.append(n)
        }
        let changed = try await d.changeFilm(of: roll.id, to: FilmStock.stock(id: "harvest-200"))
        XCTAssertEqual(changed, 3)
        for _ in 0..<100 where lib.edits.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(lib.saved.count, 1)                                  // nothing new written for the unsaved imports
        XCTAssertEqual(Array(lib.edits.keys), [try XCTUnwrap(made[2].photosAssetID)])
        for n in made.prefix(2) { let back = try await d.store.negative(n.id); XCTAssertNil(back.photosAssetID) }
    }
}
