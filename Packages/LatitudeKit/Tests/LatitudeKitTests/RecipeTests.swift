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
        XCTAssertEqual(again.version, 11)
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
        let json = #"{"version":12,"exposure":0}"#
        XCTAssertThrowsError(try Recipe(data: Data(json.utf8))) { XCTAssertEqual($0 as? RecipeError, .fromTheFuture(version: 12)) }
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
        let json = #"{"version":11,"film":{"stockID":"neutral-200","strength":1,"grain":0.18,"grainSize":0.4,"halationTint":"red"},"exposure":0.35,"dehaze":{"amount":0.5}}"#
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
        r.unknown["contrast"] = .number(9)
        XCTAssertEqual(try Recipe(data: r.encoded()).contrast, 0)
    }
    private let film = #""film":{"stockID":"neutral-200","strength":1,"grain":0.18,"grainSize":0.4}"#
    func testVersionOneRecipeOpensWithNeutralTools() throws {
        let r = try Recipe(data: Data(#"{"version":1,\#(film),"exposure":0.5}"#.utf8))
        XCTAssertEqual(r.contrast, 0); XCTAssertNil(r.temperature); XCTAssertEqual(r.curve, .neutral)
        XCTAssertEqual(r.exposure, 0.5); XCTAssertTrue(r.unknown.isEmpty)
    }
    func testEveryNewFieldRoundTripsExactly() throws {
        var r = Recipe.neutral
        r.contrast = -0.37; r.highlights = 0.5; r.shadows = 0.25; r.whites = -1; r.blacks = 1
        r.temperature = 3150; r.tint = 0.21; r.vibrance = -0.6; r.saturation = 0.13
        r.curve.red = [0, 0.2, 0.55, 0.8, 1]
        let a = try r.encoded()
        XCTAssertEqual(try Recipe(data: a), r)
        XCTAssertEqual(a, try Recipe(data: a).encoded())
    }
    func testUnknownFieldInsideCurveSurvives() throws {
        let c = "[0,0.25,0.5,0.75,1]"
        let json = #"{"version":2,\#(film),"exposure":0,"curve":{"all":\#(c),"red":\#(c),"green":\#(c),"blue":\#(c),"luma":[1]}}"#
        let r = try Recipe(data: Data(json.utf8))
        XCTAssertEqual(r.curve.unknown["luma"], .array([.number(1)]))
        let first = try r.encoded()
        XCTAssertEqual(first, try Recipe(data: first).encoded())
    }
    func testCurveWithFourPointsIsRejected() {
        let c = "[0,0.25,0.5,0.75,1]"
        let json = #"{"version":2,\#(film),"exposure":0,"curve":{"all":[0,0.3,0.7,1],"red":\#(c),"green":\#(c),"blue":\#(c)}}"#
        XCTAssertThrowsError(try Recipe(data: Data(json.utf8))) { XCTAssertEqual($0 as? RecipeError, .notARecipe) }
    }
    func testMistypedContrastIsRejected() {
        let json = #"{"version":2,\#(film),"exposure":0,"contrast":"high"}"#
        XCTAssertThrowsError(try Recipe(data: Data(json.utf8))) { XCTAssertEqual($0 as? RecipeError, .notARecipe) }
    }
    func testNilTemperatureIsNotWritten() throws {
        XCTAssertFalse(String(decoding: try Recipe.neutral.encoded(), as: UTF8.self).contains("\"temperature\""))
    }
    func testNeutralIsTheCurrentVersion() { XCTAssertEqual(Recipe.neutral.version, 11); XCTAssertTrue(Recipe.neutral.curve.isIdentity) }
    func testFutureRecipeKeepsUnknownToolsAndItsVersion() throws {
        let r = try Recipe(data: Data(#"{"version":11,\#(film),"exposure":0,"dehaze":0.4}"#.utf8))
        XCTAssertEqual(r.unknown["dehaze"], .number(0.4)); XCTAssertEqual(r.version, 11)
        XCTAssertEqual(try Recipe(data: r.encoded()).version, 11)
    }
    func testVersionOneRecipeIsWrittenBackAsVersionEight() throws {
        let r = try Recipe(data: Data(#"{"version":1,\#(film),"exposure":0.5}"#.utf8))
        XCTAssertEqual(try Recipe(data: r.encoded()).version, 11)
    }
    func testAFormat2FilmOpensWithNoFadeAndNoPush() throws {
        let r = try Recipe(data: Data(#"{"version":2,\#(film),"exposure":0}"#.utf8))
        XCTAssertEqual(r.film.fade, 0); XCTAssertEqual(r.film.push, 0)
        let out = try r.encoded(), text = String(decoding: out, as: UTF8.self)
        XCTAssertEqual(try Recipe(data: out).version, 11)
        XCTAssertTrue(text.contains(#""fade":0"#)); XCTAssertTrue(text.contains(#""push":0"#))
    }
    func testFadeAndPushRoundTrip() throws {
        var r = Recipe.neutral; r.film.fade = 0.37; r.film.push = -2.0 / 3
        let a = try r.encoded()
        XCTAssertEqual(try Recipe(data: a), r)
        XCTAssertEqual(a, try Recipe(data: a).encoded())
    }
    func testUnknownFilmKeysSurviveBesideFadeAndPush() throws {
        let json = #"{"version":3,"film":{"stockID":"grit-400","strength":1,"grain":0.4,"grainSize":0.4,"fade":0.2,"push":1,"bloom":0.5},"exposure":0}"#
        let r = try Recipe(data: Data(json.utf8))
        XCTAssertEqual(r.film.fade, 0.2); XCTAssertEqual(r.film.push, 1)
        XCTAssertEqual(r.film.unknown, ["bloom": .number(0.5)])
        XCTAssertEqual(try Recipe(data: r.encoded()).film, r.film)
    }
    func testMistypedPushIsRejected() {
        let json = #"{"version":3,"film":{"stockID":"neutral-200","strength":1,"grain":0.18,"grainSize":0.4,"push":"one"},"exposure":0}"#
        XCTAssertThrowsError(try Recipe(data: Data(json.utf8))) { XCTAssertEqual($0 as? RecipeError, .notARecipe) }
    }
    func testPickingStartsWithNoFadeAndNoPush() {
        let f = FilmSetting.picking(.stock(id: "umber-100"))
        XCTAssertEqual(f.fade, 0); XCTAssertEqual(f.push, 0)
    }

    private func jsonObject(_ r: Recipe) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: r.encoded()) as! [String: Any]
    }
    func testFormat4RoundTripsMixerAndGrade() throws {
        var r = Recipe.neutral
        r.mixer[.red].hue = 0.4; r.mixer[.blue].saturation = -1
        r.grade.shadows = GradeWheel(hue: 264, amount: 0.5); r.grade.balance = -0.3
        XCTAssertEqual(try Recipe(data: r.encoded()), r)
        let o = try jsonObject(r)
        XCTAssertNotNil(o["mixer"]); XCTAssertNotNil(o["grade"]); XCTAssertEqual(o["version"] as? Int, 11)
        XCTAssertNotNil(try jsonObject(.neutral)["mixer"])
    }
    func testAFormat3RecipeOpensWithNeutralMixerAndGrade() throws {
        let r = try Recipe(data: Data(#"{"version":3,\#(film),"exposure":0}"#.utf8))
        XCTAssertTrue(r.mixer.isNeutral && r.grade.isNeutral)
        XCTAssertEqual(try Recipe(data: r.encoded()).version, 11)
    }
    func testUnknownMixerAndGradeFieldsAreKept() throws {
        let json = #"{"version":4,\#(film),"exposure":0,"mixer":{"red":{"hue":0.1,"glow":2},"teal":{"hue":1}},"grade":{"shadows":{"hue":10,"amount":0.2,"luma":1},"split":true}}"#
        let r = try Recipe(data: Data(json.utf8))
        let o = try jsonObject(try Recipe(data: r.encoded()))
        let mixer = o["mixer"] as! [String: Any], grade = o["grade"] as! [String: Any]
        XCTAssertEqual((mixer["red"] as! [String: Any])["glow"] as? Double, 2)
        XCTAssertEqual((mixer["red"] as! [String: Any])["hue"] as? Double, 0.1)
        XCTAssertEqual((mixer["teal"] as! [String: Any])["hue"] as? Double, 1)
        XCTAssertEqual((grade["shadows"] as! [String: Any])["luma"] as? Double, 1)
        XCTAssertEqual(grade["split"] as? Bool, true)
    }
    func testAMistypedMixerIsNotARecipe() {
        for tail in [#""mixer":{"red":{"hue":"lots"}}"#, #""grade":3"#, #""mixer":{"red":3}"#, #""grade":{"balance":"x"}"#] {
            let json = #"{"version":4,\#(film),"exposure":0,\#(tail)}"#
            XCTAssertThrowsError(try Recipe(data: Data(json.utf8)), tail) { XCTAssertEqual($0 as? RecipeError, .notARecipe) }
        }
    }
    func testAMissingBandOrFieldReadsNeutral() throws {
        let r = try Recipe(data: Data(#"{"version":4,\#(film),"exposure":0,"mixer":{"red":{"saturation":0.5}}}"#.utf8))
        XCTAssertEqual(r.mixer[.red].hue, 0); XCTAssertEqual(r.mixer[.red].saturation, 0.5)
        XCTAssertTrue(r.mixer[.green].isNeutral); XCTAssertFalse(r.mixer.isNeutral)
    }
    func testMixerBandsAreInOrderWithTheirCentres() {
        XCTAssertEqual(MixerBand.allCases.map(\.rawValue), ["red", "orange", "yellow", "green", "aqua", "blue", "purple", "magenta"])
        XCTAssertEqual(MixerBand.allCases.map(\.hue), [29, 60, 110, 142, 195, 264, 300, 328])
        XCTAssertEqual(MixerBand.aqua.title, "Aqua")
    }
    func testDetailAndOpticsRoundTrip() throws {
        var r = Recipe.neutral
        r.detail = Detail(sharpen: 0.4, clarity: -0.3, texture: 0.2, dehaze: -0.5, noise: 0.6, colourNoise: 0.7)
        r.optics = Optics(lensCorrection: false, fringe: 0.5, distortion: -0.2, vignette: 0.3, midpoint: 0.8)
        XCTAssertEqual(try Recipe(data: r.encoded()), r)
    }
    func testAFormatFourRecipeOpensNeutral() throws {
        let r = try Recipe(data: Data(#"{"version":4,\#(film),"exposure":0}"#.utf8))
        XCTAssertEqual(r.detail, .neutral); XCTAssertEqual(r.optics, Optics())
        XCTAssertTrue(String(decoding: try r.encoded(), as: UTF8.self).contains(#""version":11"#))
    }
    func testDetailAndOpticsKeepUnknownFields() throws {
        let json = #"{"version":11,\#(film),"exposure":0,"detail":{"sharpen":0.5,"later":1},"optics":{"fringe":0.2,"later":"x"}}"#
        let r = try Recipe(data: Data(json.utf8))
        let again = try Recipe(data: r.encoded())
        XCTAssertEqual(again.detail.unknown["later"], .number(1)); XCTAssertEqual(again.optics.unknown["later"], .string("x"))
        XCTAssertEqual(again, r)
    }
    func testMistypedDetailIsNotARecipe() {
        let json = #"{"version":5,\#(film),"exposure":0,"detail":{"sharpen":"high"}}"#
        XCTAssertThrowsError(try Recipe(data: Data(json.utf8))) { XCTAssertEqual($0 as? RecipeError, .notARecipe) }
    }
    func testMissingMidpointIsHalf() throws {
        let r = try Recipe(data: Data(#"{"version":5,\#(film),"exposure":0,"optics":{"vignette":0.4}}"#.utf8))
        XCTAssertEqual(r.optics.midpoint, 0.5); XCTAssertTrue(r.optics.lensCorrection); XCTAssertEqual(r.optics.vignette, 0.4)
    }
}
