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
        XCTAssertEqual(FilmModels.shipped, [])
        XCTAssertTrue(FilmStock.all.allSatisfy { $0.model == nil })
    }

    func testMidGreyStaysGrey() {
        let m = model()
        let grey = SIMD3(repeating: 0.18)
        let out = m.apply(grey, strength: 1)
        for i in 0..<3 { XCTAssertEqual(out[i], 0.18, accuracy: 1e-6) }
        let x = SIMD3(0.3, 0.05, 0.6)
        XCTAssertEqual(m.apply(x, strength: 0), x)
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
    }
}
