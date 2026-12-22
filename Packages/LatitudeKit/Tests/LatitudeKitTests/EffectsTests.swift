import XCTest
@testable import LatitudeKit

final class EffectsTests: XCTestCase {
    private let film = #""film":{"stockID":"neutral-200","strength":1,"grain":0.18,"grainSize":0.4}"#
    private func recipe(_ effects: String) throws -> Recipe {
        try Recipe(data: Data(#"{"version":11,\#(film),"exposure":0,"effects":\#(effects)}"#.utf8))
    }

    func testNeutralEffectsRoundTrip() throws {
        XCTAssertTrue(Recipe.neutral.effects.isNeutral)
        var r = Recipe.neutral
        r.effects = Effects(leak: 0.3, dust: 0.5, glow: 0.7, border: .black, dateStamp: true)
        XCTAssertFalse(r.effects.isNeutral)
        XCTAssertEqual(try Recipe(data: r.encoded()), r)
        XCTAssertTrue(try Recipe(data: Data(#"{"version":6,\#(film),"exposure":0}"#.utf8)).effects.isNeutral)
    }

    func testUnknownEffectFieldsSurvive() throws {
        let r = try recipe(#"{"leak":0.3,"later":[1]}"#)
        XCTAssertEqual(r.effects.leak, 0.3)
        let o = try JSONSerialization.jsonObject(with: r.encoded()) as! [String: Any]
        XCTAssertEqual((o["effects"] as! [String: Any])["later"] as? [Int], [1])
        XCTAssertEqual(try Recipe(data: r.encoded()), r)
    }

    func testMistypedEffectsAreNotARecipe() {
        for e in [#"{"dateStamp":"yes"}"#, #"{"glow":"x"}"#, #"{"border":"polaroid"}"#, #"3"#] {
            XCTAssertThrowsError(try recipe(e), e) { XCTAssertEqual($0 as? RecipeError, .notARecipe) }
        }
    }

    func testAbsurdEffectsDecodeAndClamp() throws {
        let e = try recipe(#"{"leak":1e300,"dust":-1e9,"glow":1e300}"#).effects
        XCTAssertEqual([e.leak, e.dust, e.glow], [1, 0, 1])
        let n = Effects(leak: .nan, dust: .infinity, glow: -.infinity).clamped()
        XCTAssertEqual([n.leak, n.dust, n.glow], [0, 0, 0])
    }

    func testStampDate() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        func date(_ y: Int, _ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }
        XCTAssertEqual(StampDate(date(2026, 12, 5), calendar: cal)?.text, "05 12 '26")
        XCTAssertEqual(StampDate(date(2009, 1, 31), calendar: cal)?.text, "31 01 '09")
        XCTAssertNil(StampDate(Date(timeIntervalSinceReferenceDate: 1e300)))
        XCTAssertNil(StampDate(.distantPast))
    }
}
