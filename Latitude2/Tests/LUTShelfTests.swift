import LatitudeKit
import XCTest
@testable import Latitude2

@MainActor final class LUTShelfTests: XCTestCase {
    private var folder: URL!
    override func setUp() async throws { folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }
    override func tearDown() async throws { FilmStock.bring([]) }

    private func file(_ name: String, _ gain: Float = 0.5, text: String? = nil) throws -> URL {
        let dir = folder.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var s = "LUT_3D_SIZE 2\n"
        for b in 0..<2 { for g in 0..<2 { for r in 0..<2 { s += "\(Float(r) * gain) \(Float(g) * gain) \(Float(b) * gain)\n" } } }
        let url = dir.appendingPathComponent(name)
        try Data((text ?? s).utf8).write(to: url)
        return url
    }

    func testAnAddedLUTIsAFilmAndIsThereNextTime() async throws {
        let shelf = LUTShelf(folder: folder), said = await shelf.add(try file("My_Look.cube"))
        XCTAssertEqual(said.title, "LUT added"); XCTAssertEqual(shelf.shown.map(\.name), ["My Look"])
        let film = try XCTUnwrap(FilmStock.every.last)
        XCTAssertEqual(film.name, "My Look"); XCTAssertEqual(film.family, .own); XCTAssertEqual(try XCTUnwrap(film.lut?.cube).sample([1, 1, 1]).x, 0.5, accuracy: 0.001)
        FilmStock.bring([])
        XCTAssertEqual(LUTShelf(folder: folder).entries, shelf.entries); XCTAssertEqual(FilmStock.stock(id: film.id), film)
    }

    func testTheSameLUTIsListedOnceAndNamesNeverMeet() async throws {
        let shelf = LUTShelf(folder: folder)
        _ = await shelf.add(try file("Look.cube")); let again = await shelf.add(try file("Other.cube"))
        XCTAssertEqual(again.title, "Already here"); XCTAssertEqual(shelf.shown.count, 1)
        _ = await shelf.add(try file("look.cube", 0.4)); _ = await shelf.add(try file("Neutral 200.cube", 0.3)); _ = await shelf.add(try file("A name far too long for the edge of a film.cube", 0.2))
        XCTAssertEqual(shelf.shown.map(\.name), ["Look", "look 2", "Neutral 200 2", "A name far too long"])
        XCTAssertTrue(shelf.shown.allSatisfy { $0.name.count <= LUTShelf.longest })
    }

    func testOneTakenOffTheListStaysOnItsPhotosAndCanComeBack() async throws {
        let shelf = LUTShelf(folder: folder); _ = await shelf.add(try file("Look.cube"))
        let id = try XCTUnwrap(shelf.shown.first?.id)
        try shelf.remove(id)
        XCTAssertTrue(shelf.shown.isEmpty); XCTAssertFalse(FilmStock.every.contains { $0.id == id })
        _ = LUTShelf(folder: folder); XCTAssertEqual(FilmStock.stock(id: id).id, id); XCTAssertNotNil(FilmStock.stock(id: id).lut?.cube)
        XCTAssertTrue(FilmStock.offered(keeping: id).contains { $0.id == id }); XCTAssertFalse(FilmStock.offered().contains { $0.id == id })
        let back = await shelf.add(try file("Look.cube")); XCTAssertEqual(back.title, "LUT added"); XCTAssertEqual(shelf.entries.count, 1); XCTAssertEqual(shelf.shown.map(\.name), ["Look"])
    }

    func testWhatCannotBeReadIsRefusedInWords() async throws {
        let shelf = LUTShelf(folder: folder)
        for t in ["hello", "LUT_1D_SIZE 2\n0 0 0\n1 1 1", "LUT_3D_SIZE 99\n0 0 0"] { let r = await shelf.add(try file("x.cube", text: t)); XCTAssertEqual(r.title, "Can't add this LUT") }
        let gone = await shelf.add(folder.appendingPathComponent("none.cube")); XCTAssertEqual(gone.title, "Can't add this LUT")
        XCTAssertTrue(shelf.entries.isEmpty)
        XCTAssertTrue(LUTShelf.isLUT(URL(fileURLWithPath: "/a/B.CUBE"))); XCTAssertFalse(LUTShelf.isLUT(URL(fileURLWithPath: "/a/b.latrecipe")))
    }

    func testADamagedListIsPutAside() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("no".utf8).write(to: folder.appendingPathComponent("luts.json"))
        XCTAssertTrue(LUTShelf(folder: folder).entries.isEmpty)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { $0.hasPrefix("luts.json.damaged") })
    }
}
