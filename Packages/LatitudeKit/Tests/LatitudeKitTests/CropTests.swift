import XCTest
@testable import LatitudeKit

final class CropTests: XCTestCase {
    private let film = #""film":{"stockID":"neutral-200","strength":1,"grain":0.18,"grainSize":0.4}"#
    private func recipe(_ crop: String) throws -> Recipe {
        try Recipe(data: Data(#"{"version":10,\#(film),"exposure":0,"crop":\#(crop)}"#.utf8))
    }

    func testNeutralCropRoundTrips() throws {
        XCTAssertTrue(Recipe.neutral.crop.isNeutral)
        XCTAssertEqual(try Recipe(data: Recipe.neutral.encoded()), .neutral)
        var r = Recipe.neutral
        r.crop = Crop(aspect: .fourFive, turned: true, rect: CGRect(x: 0.1, y: 0.2, width: 0.5, height: 0.25), quarterTurns: 1,
                      flipped: true, straighten: -3.5, vertical: 0.2, horizontal: -0.1)
        XCTAssertFalse(r.crop.isNeutral)
        XCTAssertEqual(try Recipe(data: r.encoded()), r)
        XCTAssertTrue(try Recipe(data: Data(#"{"version":5,\#(film),"exposure":0}"#.utf8)).crop.isNeutral)
    }

    func testUnknownCropFieldsSurvive() throws {
        let r = try recipe(#"{"aspect":"4:5","future":3}"#)
        XCTAssertEqual(r.crop.aspect, .fourFive); XCTAssertEqual(r.crop.unknown["future"], .number(3))
        let o = try JSONSerialization.jsonObject(with: r.encoded()) as! [String: Any]
        XCTAssertEqual((o["crop"] as! [String: Any])["future"] as? Double, 3)
        XCTAssertEqual(try Recipe(data: r.encoded()), r)
    }

    func testMistypedCropIsNotARecipe() {
        for crop in [#"{"quarterTurns":"two"}"#, #"{"aspect":"7:9"}"#, #"{"rect":[0,0,1]}"#, #"{"flipped":1}"#, #"3"#] {
            XCTAssertThrowsError(try recipe(crop), crop) { XCTAssertEqual($0 as? RecipeError, .notARecipe) }
        }
    }

    func testAbsurdValuesClamp() throws {
        let r = try recipe(#"{"rect":[-5,1e9,-1,2],"quarterTurns":7,"straighten":1e6,"vertical":-1e9,"horizontal":0.5}"#)
        let c = r.crop
        XCTAssertEqual(c.rect, CGRect(x: 0, y: 0, width: 0.05, height: 1))
        XCTAssertEqual(c.quarterTurns, 3); XCTAssertEqual(c.straighten, 45); XCTAssertEqual(c.vertical, -1); XCTAssertEqual(c.horizontal, 0.5)
        let raw = Crop(rect: CGRect(x: -5, y: 1e9, width: -1, height: 2), quarterTurns: 7, straighten: 1e6, vertical: -1e9)
        XCTAssertEqual(raw.clamped(), Crop(rect: c.rect, quarterTurns: 3, straighten: 45, vertical: -1))
        XCTAssertEqual(c.clamped(), c)
    }

    func testAbsurdValuesNeverTrap() throws {
        XCTAssertEqual(try recipe(#"{"quarterTurns":1e300}"#).crop.quarterTurns, 0)        // 1e6 mod 4
        XCTAssertEqual(try recipe(#"{"quarterTurns":-1}"#).crop.quarterTurns, 3)
        XCTAssertEqual(Crop(quarterTurns: Int.min).clamped().quarterTurns, 0)
        for w in [0, -1e9] {
            let c = try recipe(#"{"rect":[0.5,0.5,\#(w),\#(w)]}"#).crop
            let size = CropGeometry(crop: c, fullSize: CGSize(width: 4032, height: 3024)).outputSize
            XCTAssertTrue(size.width >= 1 && size.height >= 1)
            XCTAssertGreaterThanOrEqual(CropGeometry(crop: Crop(rect: CGRect(x: 0, y: 0, width: w, height: w)), fullSize: CGSize(width: 3, height: 2)).outputSize.width, 1)
        }
    }

    func testNonFiniteAndHugeValuesNeverTrap() {
        let frame = CGSize(width: 4032, height: 3024)
        for v in [Double.nan, .infinity, -.infinity, 1e300, -1e300] {
            let crops = [Crop(rect: CGRect(x: v, y: v, width: v, height: v)), Crop(straighten: v), Crop(vertical: v, horizontal: v),
                         Crop(aspect: .fourFive, rect: CGRect(x: v, y: 0.1, width: 0.5, height: v), straighten: v, vertical: v, horizontal: v)]
            for c in crops {
                let k = c.clamped()
                XCTAssertTrue([k.straighten, k.vertical, k.horizontal].allSatisfy(\.isFinite), "\(v)")
                XCTAssertTrue([k.rect.minX, k.rect.minY, k.rect.width, k.rect.height].allSatisfy(\.isFinite), "\(v)")
                for g in [CropGeometry(crop: c, fullSize: frame), CropGeometry(crop: c, fullSize: frame).uncropped()] {
                    let o = g.outputSize
                    XCTAssertTrue(o.width >= 1 && o.height >= 1 && o.width.isFinite && o.height.isFinite, "\(v)")
                    let s = g.source(ofOutput: CGPoint(x: o.width / 2, y: o.height / 2))
                    XCTAssertTrue(s.x.isFinite && s.y.isFinite, "\(v)")
                    let h = g.homography
                    XCTAssertTrue([h.columns.0, h.columns.1, h.columns.2].allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
                    XCTAssertFalse(g.sourceRect(forOutput: CGRect(origin: .zero, size: o)).isNull)
                    _ = g.sourceRect(forOutput: CGRect(x: v, y: v, width: v, height: v))   // must not trap
                }
            }
        }
    }

    func testAspectTitlesAndRatios() {
        XCTAssertEqual(CropAspect.allCases.map(\.title), ["Original", "Square", "2:3", "4:5", "9:16"])
        XCTAssertNil(CropAspect.original.ratio); XCTAssertEqual(CropAspect.fourFive.ratio, 1.25)
    }
}
