import XCTest
@testable import LatitudeKit

final class RecipeTests: XCTestCase {
    func testRoundTripIsExact() throws {
        var r = Recipe.neutral; r.exposure = 0.35; r.film.grain = 0.4
        XCTAssertEqual(try Recipe(data: r.encoded()), r)
        XCTAssertEqual(try r.encoded(), try Recipe(data: r.encoded()).encoded())
    }
    func testUnknownToolIsKeptAndWrittenBack() throws {
        let json = #"{"version":3,"film":{"stockID":"neutral-200","strength":1,"grain":0.18,"grainSize":0.4},"exposure":0,"dehaze":{"amount":0.5,"note":"new"}}"#
        let r = try Recipe(data: Data(json.utf8))
        XCTAssertEqual(r.unknown["dehaze"], .object(["amount": .number(0.5), "note": .string("new")]))
        let again = try Recipe(data: r.encoded())
        XCTAssertEqual(again.unknown["dehaze"], r.unknown["dehaze"])
        XCTAssertEqual(again.version, 3)
    }
    func testNeutralIsNeutral() {
        XCTAssertEqual(Recipe.neutral.film.stockID, "neutral-200")
        XCTAssertEqual(Recipe.neutral.film.strength, 1)
        XCTAssertEqual(Recipe.neutral.exposure, 0)
    }
    func testGarbageIsRejected() {
        XCTAssertThrowsError(try Recipe(data: Data("not json".utf8))) { XCTAssertEqual($0 as? RecipeError, .notARecipe) }
    }
    func testFutureRecipeMissingAKnownFieldSaysSo() {
        let json = #"{"version":9,"exposure":0}"#
        XCTAssertThrowsError(try Recipe(data: Data(json.utf8))) { XCTAssertEqual($0 as? RecipeError, .fromTheFuture(version: 9)) }
    }
    func testHugeVersionIsRejectedNotATrap() {
        for v in ["1e300", "1e19"] {
            let json = #"{"version":\#(v),"film":{"stockID":"neutral-200","strength":1,"grain":0.18,"grainSize":0.4},"exposure":0}"#
            XCTAssertThrowsError(try Recipe(data: Data(json.utf8))) { XCTAssertEqual($0 as? RecipeError, .notARecipe) }
        }
    }
    func testUnknownFieldInsideFilmSurvives() throws {
        let json = #"{"version":1,"film":{"stockID":"neutral-200","strength":1,"grain":0.18,"grainSize":0.4,"halationTint":"red"},"exposure":0}"#
        let r = try Recipe(data: Data(json.utf8))
        XCTAssertEqual(r.film.unknown["halationTint"], .string("red"))
        let first = try r.encoded()
        XCTAssertTrue(String(decoding: first, as: UTF8.self).contains("halationTint"))
        XCTAssertEqual(first, try Recipe(data: first).encoded())
    }
    func testExposureReadsBackExactly() throws {
        for e in [0.1, 0.35] {
            var r = Recipe.neutral; r.exposure = e
            XCTAssertTrue(try Recipe(data: r.encoded()).exposure == e)
        }
    }
    func testFutureRecipeWithUnknownAtBothLevelsEncodesIdenticallyTwice() throws {
        let json = #"{"version":3,"film":{"stockID":"neutral-200","strength":1,"grain":0.18,"grainSize":0.4,"halationTint":"red"},"exposure":0.35,"dehaze":{"amount":0.5}}"#
        let r = try Recipe(data: Data(json.utf8))
        let a = try r.encoded()
        let b = try Recipe(data: a).encoded()
        XCTAssertEqual(a, b)
        XCTAssertEqual(try Recipe(data: b), r)
    }
    func testKnownValuesWinOverCollidingUnknownKeys() throws {
        var r = Recipe.neutral
        r.unknown["exposure"] = .number(9)
        XCTAssertEqual(try Recipe(data: r.encoded()).exposure, 0)
    }
}
