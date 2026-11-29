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
}
