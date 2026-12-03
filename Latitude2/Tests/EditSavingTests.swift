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
        XCTAssertEqual(saved, .inLatitudeOnly("Saved in Latitude. Photos is off, so the photo there is unchanged."))
        let back = try await d.store.negative(n.id)
        XCTAssertEqual(back.recipe, recipe)
        XCTAssertEqual(lib.saved.count, 1); XCTAssertTrue(lib.edits.isEmpty)
    }

    func testAFailureInPhotosKeepsTheEditInLatitude() async throws {
        let (d, lib, root) = try make()
        let n = try await shoot(d, lib, inPhotos: false, in: root)
        lib.failNextSave = .couldNotSave("disk")
        let saved = try await d.saveEdit(n.id, recipe: edited()).value
        XCTAssertEqual(saved, .inLatitudeOnly("Saved in Latitude. The photo in Photos could not be updated."))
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
}
