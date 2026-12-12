import XCTest
@testable import LatitudeKit

final class RetouchTests: XCTestCase {
    private let film = #""film":{"stockID":"neutral-200","strength":1,"grain":0.18,"grainSize":0.4}"#

    func testSpotRoundTrips() throws {
        var r = Recipe.neutral
        r.spots = [RetouchSpot(kind: .heal, x: 0.2, y: 0.3, sx: 0.4, sy: 0.5, radius: 0.03),
                   RetouchSpot(kind: .clone, x: 0.6, y: 0.7, sx: 0.1, sy: 0.9, radius: 0.05, unknown: ["z": .number(1)])]
        let back = try Recipe(data: r.encoded())
        XCTAssertEqual(back.spots, r.spots)
        XCTAssertEqual(back.spots[1].unknown["z"], .number(1))
        XCTAssertEqual(back.version, 10)
    }

    func testFormatNineOpens() throws {
        let r = try Recipe(data: Data(#"{"version":9,\#(film),"exposure":0}"#.utf8))
        XCTAssertEqual(r.spots, [])
    }

    func testSpotsClamp() {
        var r = Recipe.neutral
        r.spots = [RetouchSpot(x: 1.4, radius: 0.5), RetouchSpot(x: .nan)]
        let c = r.clamped().spots
        XCTAssertEqual(c.count, 1); XCTAssertEqual(c[0].x, 1); XCTAssertEqual(c[0].radius, 0.1)
        r.spots = Array(repeating: RetouchSpot(), count: 120)
        XCTAssertEqual(r.clamped().spots.count, RetouchSpot.limit)
    }

    func testNoSpotsWritesNoKey() throws {
        let o = try JSONSerialization.jsonObject(with: Recipe.neutral.encoded()) as? [String: Any]
        XCTAssertNil(o?["spots"])
    }

    func testMistypedSpotsAreNotARecipe() {
        for s in [#"{}"#, #"[{"kind":"patch"}]"#, #"[{"kind":"heal","x":"a"}]"#, #"[1]"#] {
            XCTAssertThrowsError(try Recipe(data: Data(#"{"version":10,\#(film),"exposure":0,"spots":\#(s)}"#.utf8)), s) {
                XCTAssertEqual($0 as? RecipeError, .notARecipe)
            }
        }
    }
}
