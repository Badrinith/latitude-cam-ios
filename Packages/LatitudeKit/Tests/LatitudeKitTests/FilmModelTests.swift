import XCTest
@testable import LatitudeKit

final class FilmModelTests: XCTestCase {
    private let curve: [[Double]] = [[-3, 0.1], [-1, 0.4], [0, 0.8], [2, 1.8]]

    private func model(id: String = "petal-160", passed: Bool = true, r: [[Double]]? = nil,
                       s: [Double] = [0.8, 0.15, 0.05, 0.1, 0.8, 0.1, 0.05, 0.15, 0.8],
                       c: [Double] = [0.9, 0.1, 0, 0.05, 0.9, 0.05, 0, 0.1, 0.9]) -> FilmModel {
        FilmModel(stockID: id, realName: "Real", cleared: false, dataSheet: "Sheet E-1, 2000-01-01",
                  curves: .init(r: r ?? curve, g: curve, b: curve), sensitivity: s, dye: c,
                  meanDeltaE: 1, worstDeltaE: 2, shots: 3, passed: passed, fitted: "2026-12-12")
    }

    func testShippedModelsLoadEmpty() {
        XCTAssertNotNil(Bundle.module.url(forResource: "FilmModels", withExtension: "json"))
        XCTAssertEqual(FilmModels.shipped, [])
        XCTAssertTrue(FilmStock.all.allSatisfy { $0.model == nil })
    }

    func testMidGreyStaysGrey() {
        let pairs: [([Double], [Double])] = [
            ([0.8, 0.15, 0.05, 0.1, 0.8, 0.1, 0.05, 0.15, 0.8], [0.9, 0.1, 0, 0.05, 0.9, 0.05, 0, 0.1, 0.9]),
            ([1, 0, 0, 0, 1, 0, 0, 0, 1], [0.5, 0.3, 0.2, 0.2, 0.5, 0.3, 0.3, 0.2, 0.5]),
            ([0.6, 0.3, 0.1, 0.2, 0.6, 0.2, 0.1, 0.3, 0.6], [1, 0, 0, 0, 1, 0, 0, 0, 1]),
            ([0.7, 0.4, -0.1, 0, 0.9, 0.1, 0.2, 0.2, 0.6], [0.4, 0.6, 0, 0.1, 0.7, 0.2, 0.3, 0, 0.7]),
        ]
        let grey = SIMD3(repeating: 0.18), x = SIMD3(0.3, 0.05, 0.6)
        for (s, c) in pairs {
            let m = model(s: s, c: c)
            let out = m.apply(grey, strength: 1)
            for i in 0..<3 { XCTAssertEqual(out[i], 0.18, accuracy: 1e-6) }
            XCTAssertEqual(m.apply(x, strength: 0), x)
        }
    }

    /// Straight-line curves, so the expected value is closed-form and independent of `table()`: γ is the green line's slope.
    func testNonGreyMatchesTheFormulaByHand() {
        let line: (Double, Double) -> [[Double]] = { d0, k in [-3, -1, 0, 2].map { [$0, d0 + k * $0] } }
        var m = model(s: [0.7, 0.2, 0.1, 0.1, 0.8, 0.1, 0.2, 0.2, 0.6], c: [0.6, 0.3, 0.1, 0.2, 0.6, 0.2, 0.1, 0.1, 0.8])
        m.curves = .init(r: line(0.8, 0.5), g: line(0.7, 0.4), b: line(0.9, 0.6))
        let rgb = SIMD3(0.72, 0.18, 0.18)
        let (S, C) = (m.sensitivity, m.dye)
        let e = (0..<3).map { S[3 * $0] * rgb.x + S[3 * $0 + 1] * rgb.y + S[3 * $0 + 2] * rgb.z }
        let l = e.map { log10($0 / 0.18) }
        let d = [0.8 + 0.5 * l[0], 0.7 + 0.4 * l[1], 0.9 + 0.6 * l[2]], d0 = [0.8, 0.7, 0.9]
        let expected = (0..<3).map { i -> Double in
            let dp = C[3 * i] * d[0] + C[3 * i + 1] * d[1] + C[3 * i + 2] * d[2]
            let g = C[3 * i] * d0[0] + C[3 * i + 1] * d0[1] + C[3 * i + 2] * d0[2]
            return 0.18 * pow(10, (dp - g) / 0.4)                  // γ = 0.4, the green slope
        }
        XCTAssertGreaterThan(abs(l[0]), 0.1)      // the input really is off mid grey
        let out = m.apply(rgb, strength: 1)
        for i in 0..<3 { XCTAssertEqual(out[i], expected[i], accuracy: 1e-6) }
        let half = m.apply(rgb, strength: 0.5)
        for i in 0..<3 { XCTAssertEqual(half[i], (rgb[i] + expected[i]) / 2, accuracy: 1e-6) }
    }

    func testOneBadEntryDoesNotDropTheRest() throws {
        let good = try JSONEncoder().encode(model())
        var broken = try JSONSerialization.jsonObject(with: good) as! [String: Any]
        broken.removeValue(forKey: "dye")
        let array = try JSONSerialization.data(withJSONObject: [try JSONSerialization.jsonObject(with: good), broken])
        XCTAssertEqual(FilmModels.load(array), [model()])
    }

    func testCurvesAreInterpolatedAndClamped() {
        let t = model().table()
        XCTAssertEqual(t.count, 768)
        XCTAssertEqual(t[0], 0.1, accuracy: 1e-6)            // L = -3, the first point
        XCTAssertEqual(t[255], 1.8, accuracy: 1e-6)          // L = 2, the last point
        XCTAssertEqual(FilmModel.interpolate(curve, at: -2), 0.25, accuracy: 1e-9)   // between points
        XCTAssertEqual(FilmModel.interpolate(curve, at: 0), 0.8, accuracy: 1e-9)     // at a point
        XCTAssertEqual(FilmModel.interpolate(curve, at: -9), 0.1, accuracy: 1e-9)    // clamped below
        XCTAssertEqual(FilmModel.interpolate(curve, at: 9), 1.8, accuracy: 1e-9)     // clamped above
        let k = 153                                          // L = -3 + 5*153/255 = 0
        XCTAssertEqual(t[k], 0.8, accuracy: 1e-5)
    }

    func testInvalidEntriesAreDropped() {
        XCTAssertTrue(FilmModels.isValid(model()))
        XCTAssertFalse(FilmModels.isValid(model(r: Array(curve.prefix(3)))))
        XCTAssertFalse(FilmModels.isValid(model(r: [[-3, 0], [-3, 1], [0, 2], [1, 3]])))
        XCTAssertFalse(FilmModels.isValid(model(r: [[-3, 0], [-1, .nan], [0, 2], [1, 3]])))
        XCTAssertFalse(FilmModels.isValid(model(s: [1, 0, 0, 0, 1, 0, 0, 0, .infinity])))
        XCTAssertFalse(FilmModels.isValid(model(id: "no-such-stock")))
        // Falling, slide-type curves: density must rise with exposure at mid grey (γ, the green slope there, at least 0.1).
        var falling = model()
        falling.curves = .init(r: curve.map { [$0[0], 2 - $0[1]] }, g: curve.map { [$0[0], 2 - $0[1]] }, b: curve.map { [$0[0], 2 - $0[1]] })
        XCTAssertFalse(FilmModels.isValid(falling))
        falling.curves.g = curve.map { [$0[0], 0.8 + 0.05 * $0[0]] }       // rising, but nearly flat: γ 0.05
        XCTAssertFalse(FilmModels.isValid(falling))
        let failed = model(passed: false)
        XCTAssertFalse(FilmModels.isValid(failed))
        let back = try! JSONDecoder().decode(FilmModel.self, from: JSONEncoder().encode(failed))   // still decodable
        XCTAssertEqual(back, failed)
    }

    func testModelReplacesOnlyItsStock() {
        let m = model()
        let stocks = FilmStock.base.map { $0.attaching([m]) }
        XCTAssertEqual(stocks.filter { $0.model != nil }.map(\.id), ["petal-160"])
        XCTAssertEqual(stocks.first { $0.id == "petal-160" }?.model, m)
        for (s, b) in zip(stocks, FilmStock.base) where s.id != "petal-160" { XCTAssertEqual(s, b) }
    }

    func testNamesFollowPassedAndCleared() {
        let base = FilmStock.base[1], id = base.id   // petal-160
        for (passed, cleared) in [(true, true), (true, false), (false, true), (false, false)] {
            var m = model(id: id, passed: passed); m.cleared = cleared; m.realName = "Real 400"
            let s = base.attaching([m]), shown = passed && cleared
            XCTAssertEqual(s.id, id)
            XCTAssertEqual(s.name, shown ? "Real 400" : base.name)
            XCTAssertEqual(s.character, shown ? "Modelled on Real 400" : base.character)
            XCTAssertEqual(s.isModelled, shown)
        }
        // the app only ever receives valid, so passed, models
        XCTAssertTrue(FilmModels.shipped.allSatisfy { $0.passed })
    }
}
