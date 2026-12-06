import XCTest
import LatitudeKit
@testable import Latitude2

@MainActor final class RecipeShelfTests: XCTestCase {
    private func file() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("recipes.json")
    }

    func testASavedRecipeReadsBackWithItsUnknownFields() throws {
        let f = file()
        var r = Recipe.neutral; r.exposure = 0.7; r.unknown["bloom"] = .number(2)
        try RecipeShelf(file: f).save("Warm", r)
        let back = RecipeShelf(file: f)
        XCTAssertEqual(back.recipes.map(\.name), ["Warm"])
        XCTAssertEqual(back.recipes[0].recipe, r); XCTAssertEqual(back.recipes[0].recipe.unknown["bloom"], .number(2))
        XCTAssertTrue(back.has("WARM"))
    }

    func testSavingOverTheSameNameIgnoringCaseReplacesInPlace() throws {
        let s = RecipeShelf(file: file())
        try s.save("Warm", .neutral); try s.save("Cool", .neutral)
        var r = Recipe.neutral; r.exposure = 1
        try s.save(" warm ", r)
        XCTAssertEqual(s.recipes.map(\.name), ["warm", "Cool"]); XCTAssertEqual(s.recipes[0].recipe, r)
    }

    func testABlankNameThrows() {
        XCTAssertThrowsError(try RecipeShelf(file: file()).save("  ", .neutral)) { XCTAssertEqual($0 as? ShelfError, .noName) }
    }

    func testAGarbageFileIsMovedAsideAndASaveThenWorks() throws {
        let f = file()
        try Data("not json".utf8).write(to: f)
        let s = RecipeShelf(file: f)
        XCTAssertTrue(s.recipes.isEmpty)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: f.deletingLastPathComponent().path).contains { $0.hasPrefix("recipes.json.damaged") })
        try s.save("A", .neutral)
        XCTAssertEqual(RecipeShelf(file: f).recipes.count, 1)
    }

    func testRemove() throws {
        let f = file(); let s = RecipeShelf(file: f)
        try s.save("A", .neutral); try s.save("B", .neutral)
        try s.remove("a")
        XCTAssertEqual(s.recipes.map(\.name), ["B"]); XCTAssertEqual(RecipeShelf(file: f).recipes.count, 1)
    }

    func testAFileThatCannotBeReadIsNeverOverwritten() throws {
        let f = file()
        try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)   // exists, cannot be read as a file
        let s = RecipeShelf(file: f)
        XCTAssertThrowsError(try s.save("A", .neutral)) { XCTAssertEqual($0 as? ShelfError, .cannotWrite) }
        XCTAssertThrowsError(try s.remove("A")) { XCTAssertEqual($0 as? ShelfError, .cannotWrite) }
        var isDir: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: f.path, isDirectory: &isDir)); XCTAssertTrue(isDir.boolValue)
    }

    func testAnEarlierDamagedCopyIsKept() throws {
        let f = file()
        try Data("first".utf8).write(to: f.appendingPathExtension("damaged"))
        try Data("not json".utf8).write(to: f)
        _ = RecipeShelf(file: f)
        let names = try FileManager.default.contentsOfDirectory(atPath: f.deletingLastPathComponent().path)
        XCTAssertEqual(names.filter { $0.hasPrefix("recipes.json.damaged") }.count, 2)
    }
}
