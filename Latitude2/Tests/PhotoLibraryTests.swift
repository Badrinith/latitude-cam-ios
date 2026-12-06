import XCTest
@testable import Latitude2

@MainActor final class PhotoLibraryTests: XCTestCase {
    func testTheMemoryLibrarySavesThePairAndReturnsAnID() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let p = dir.appendingPathComponent("p.heic"), r = dir.appendingPathComponent("r.dng")
        try Data([1, 2]).write(to: p); try Data([3]).write(to: r)
        let lib = MemoryPhotoLibrary()
        let id = try await lib.save(photo: p, raw: r, shotAt: Date())
        XCTAssertFalse(id.isEmpty); XCTAssertEqual(lib.saved.count, 1); XCTAssertEqual(lib.saved[0].raw, Data([3]))
        XCTAssertTrue(FileManager.default.fileExists(atPath: p.path))            // the caller owns the files
    }
    func testRefusedAccessThrows() async {
        let lib = MemoryPhotoLibrary(access: .refused)
        do { _ = try await lib.save(photo: URL(fileURLWithPath: "/nope"), raw: nil, shotAt: Date()); XCTFail() }
        catch { XCTAssertEqual(error as? LibraryError, .refused) }
    }
    func testAFailureCanBeInjected() async throws {
        let dir = FileManager.default.temporaryDirectory; let p = dir.appendingPathComponent(UUID().uuidString + ".heic")
        try Data([1]).write(to: p)
        let lib = MemoryPhotoLibrary(); lib.failNextSave = .couldNotSave("disk")
        do { _ = try await lib.save(photo: p, raw: nil, shotAt: Date()); XCTFail() } catch { XCTAssertEqual(error as? LibraryError, .couldNotSave("disk")) }
        _ = try await lib.save(photo: p, raw: nil, shotAt: Date()); XCTAssertEqual(lib.saved.count, 1)
    }
    func testOverlappingSavesCompleteInCallOrder() async throws {
        let dir = FileManager.default.temporaryDirectory
        let a = dir.appendingPathComponent(UUID().uuidString + ".heic"), b = dir.appendingPathComponent(UUID().uuidString + ".heic")
        try Data([1]).write(to: a); try Data([2]).write(to: b)
        let lib = MemoryPhotoLibrary(); lib.holdNextSave = .milliseconds(100)   // the first save is the slow one
        let first = Task { try await lib.save(photo: a, raw: nil, shotAt: Date()) }
        let second = Task { try await lib.save(photo: b, raw: nil, shotAt: Date()) }
        let ids = [try await first.value, try await second.value]
        XCTAssertEqual(lib.saved.map(\.photo), [Data([1]), Data([2])])
        XCTAssertEqual(lib.saved.map(\.id), ids)
    }
    func testReplacingAnUnknownOrForgottenAssetThrowsAssetGone() async throws {
        let p = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".heic")
        try Data([1]).write(to: p)
        let lib = MemoryPhotoLibrary()
        do { try await lib.replace("nope", photo: p, adjustment: Data([7]), version: "2"); XCTFail() }
        catch { XCTAssertEqual(error as? LibraryError, .assetGone) }
        let id = try await lib.save(photo: p, raw: nil, shotAt: Date())
        try await lib.replace(id, photo: p, adjustment: Data([7]), version: "2")
        XCTAssertEqual(lib.edits[id]?.adjustment, Data([7])); XCTAssertEqual(lib.edits[id]?.photo, Data([1]))
        lib.forgetInPhotos(id)
        do { try await lib.replace(id, photo: p, adjustment: Data([8]), version: "2"); XCTFail() }
        catch { XCTAssertEqual(error as? LibraryError, .assetGone) }
        XCTAssertEqual(lib.edits[id]?.adjustment, Data([7]))
    }
}
