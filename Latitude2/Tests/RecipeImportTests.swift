import XCTest
import LatitudeKit
@testable import Latitude2

final class RecipeImportTests: XCTestCase {
    private func write(_ data: Data, as name: String = "Portra — Summer.latrecipe") throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    func testANewNameIsKept() {
        XCTAssertEqual(RecipeImport.name(for: URL(fileURLWithPath: "/x/Portra — Summer.latrecipe"), taken: { _ in false }), "Portra — Summer")
    }

    func testATakenNameGetsANumber() {
        let taken: Set = ["Portra", "Portra 2"]
        XCTAssertEqual(RecipeImport.name(for: URL(fileURLWithPath: "/x/Portra.latrecipe"), taken: { taken.contains($0) }), "Portra 3")
    }

    func testTheNameIsTrimmedAndAnEmptyOneBecomesRecipe() {
        XCTAssertEqual(RecipeImport.name(for: URL(fileURLWithPath: "/x/ Portra .latrecipe"), taken: { _ in false }), "Portra")
        XCTAssertEqual(RecipeImport.name(for: URL(fileURLWithPath: "/x/ .latrecipe"), taken: { _ in false }), "Recipe")
    }

    func testAFileOverAMegabyteIsRefused() throws {
        var r = Recipe.neutral; r.unknown["pad"] = .string(String(repeating: "x", count: 1_100_000))
        XCTAssertNil(RecipeImport.read(try write(try r.encoded())))
    }

    func testAGoodFileReads() throws {
        var r = Recipe.neutral; r.exposure = 0.7
        XCTAssertEqual(RecipeImport.read(try write(try r.encoded())), r)   // what Task 5 exports
    }

    func testADamagedFileIsRefused() throws {
        XCTAssertNil(RecipeImport.read(try write(Data("not json".utf8))))
        XCTAssertNil(RecipeImport.read(URL(fileURLWithPath: "/nonexistent/none.latrecipe")))
    }

    func testANewerRecipeKeepsUnknownFields() throws {
        var r = Recipe.neutral; r.unknown["bloom"] = .number(2)
        let back = try XCTUnwrap(RecipeImport.read(try write(try r.encoded())))
        XCTAssertEqual(back.unknown["bloom"], .number(2))
        XCTAssertTrue(String(decoding: try back.encoded(), as: UTF8.self).contains("bloom"))
    }

    func testOnlyAFileInsideDocumentsInboxIsRemoved() throws {
        let docs = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let inbox = docs.appendingPathComponent("Inbox", isDirectory: true), fm = FileManager.default
        try fm.createDirectory(at: inbox, withIntermediateDirectories: true)
        let inside = inbox.appendingPathComponent("a.latrecipe"), beside = docs.appendingPathComponent("b.latrecipe")
        let outside = try write(Data("x".utf8))
        for u in [inside, beside] { try Data("x".utf8).write(to: u) }
        XCTAssertTrue(RecipeImport.isInInbox(inside, documents: docs))
        XCTAssertFalse(RecipeImport.isInInbox(beside, documents: docs))
        XCTAssertFalse(RecipeImport.isInInbox(inbox.appendingPathComponent("../b.latrecipe"), documents: docs))
        XCTAssertFalse(RecipeImport.isInInbox(inbox, documents: docs))
        for u in [inside, beside, outside] { RecipeImport.discardCopy(u, documents: docs) }
        XCTAssertFalse(fm.fileExists(atPath: inside.path))
        XCTAssertTrue(fm.fileExists(atPath: beside.path)); XCTAssertTrue(fm.fileExists(atPath: outside.path))
    }
}
