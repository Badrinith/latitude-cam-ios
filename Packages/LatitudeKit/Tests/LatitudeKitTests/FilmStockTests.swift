import XCTest
@testable import LatitudeKit

/// The 21 stocks of plan 3B, as parameter sets.
final class FilmStockTests: XCTestCase {
    func testThereAre21StocksInFiveFamilies() {
        XCTAssertEqual(FilmStock.all.count, 21)
        XCTAssertEqual(FilmFamily.allCases.map { f in FilmStock.all.filter { $0.family == f }.count }, [8, 2, 4, 5, 2])
        XCTAssertEqual(Set(FilmStock.all.map(\.id)).count, 21)
        XCTAssertEqual(Set(FilmStock.all.map(\.name)).count, 21)
        for s in FilmStock.all { XCTAssertEqual(s.id, s.name.lowercased().replacingOccurrences(of: " ", with: "-")) }
        XCTAssertTrue(FilmStock.all.contains { $0.id == "portrait-160" })
    }
    func testNeutralIsTheIdentityStock() {
        let n = FilmStock.neutral200
        XCTAssertEqual(n.gains, SIMD3(1, 1, 1)); XCTAssertEqual(n.contrast, 1); XCTAssertEqual(n.saturation, 1)
        XCTAssertEqual(n.shadowTint, .zero); XCTAssertEqual(n.highlightTint, .zero); XCTAssertEqual(n.fade, 0)
        XCTAssertNil(n.mono); XCTAssertEqual(n.grain, 0.18)
        XCTAssertEqual(FilmStock.all.first, n)
    }
    func testBlackAndWhiteStocksAreMonoAndOnlyThey() {
        for s in FilmStock.all { XCTAssertEqual(s.mono != nil, s.family == .blackAndWhite, s.id) }
    }
    func testUnknownIdGivesNeutral() {
        XCTAssertEqual(FilmStock.stock(id: "no-such-film"), .neutral200)
        XCTAssertEqual(FilmStock.stock(id: "sepia-100").name, "Sepia 100")
    }
    func testPickingSetsTheStocksGrainAndFullStrength() {
        let f = FilmSetting.picking(.stock(id: "trio-400"))
        XCTAssertEqual(f.stockID, "trio-400"); XCTAssertEqual(f.strength, 1)
        XCTAssertEqual(f.grain, 0.40, accuracy: 1e-12); XCTAssertEqual(f.grainSize, 0.4)
    }
}
