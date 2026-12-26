import XCTest
@testable import LatitudeKit

/// The 24 stocks, as parameter sets.
final class FilmStockTests: XCTestCase {
    func testThereAre24StocksInFiveFamilies() {
        XCTAssertEqual(FilmStock.all.count, 24)
        XCTAssertEqual(FilmFamily.allCases.map { f in FilmStock.all.filter { $0.family == f }.count }, [9, 2, 6, 5, 2, 0, 0])
        XCTAssertEqual(Set(FilmStock.all.map(\.id)).count, 24)
        XCTAssertEqual(Set(FilmStock.all.map(\.name)).count, 24)
        for s in FilmStock.all { XCTAssertEqual(s.id, s.name.lowercased().replacingOccurrences(of: " ", with: "-")) }
        XCTAssertTrue(FilmStock.all.contains { $0.id == "petal-160" })
    }
    func testNeutralIsTheIdentityStock() {
        let n = FilmStock.neutral200
        XCTAssertEqual(n.gains, SIMD3(1, 1, 1)); XCTAssertEqual(n.contrast, 1); XCTAssertEqual(n.saturation, 1)
        XCTAssertEqual(n.shadowTint, .zero); XCTAssertEqual(n.highlightTint, .zero); XCTAssertEqual(n.fade, 0)
        XCTAssertNil(n.mono); XCTAssertEqual(n.grain, 0.18)
        XCTAssertEqual(FilmStock.all.first, n)
    }
    func testEveryColourFilmButNeutralMovesAllEightHues() {
        for s in FilmStock.all { XCTAssertEqual(s.hues.count, s.mono == nil && s != .neutral200 ? MixerBand.allCases.count : 0, s.id) }
    }
    func testBlackAndWhiteStocksAreMonoAndOnlyThey() {
        for s in FilmStock.all { XCTAssertEqual(s.mono != nil, s.family == .blackAndWhite, s.id) }
    }
    func testUnknownIdGivesNeutral() {
        XCTAssertEqual(FilmStock.stock(id: "no-such-film"), .neutral200)
        XCTAssertEqual(FilmStock.stock(id: "umber-100").name, "Umber 100")
    }
    func testPickingSetsTheStocksGrainAndFullStrength() {
        let f = FilmSetting.picking(.stock(id: "grit-400"))
        XCTAssertEqual(f.stockID, "grit-400"); XCTAssertEqual(f.strength, 1)
        XCTAssertEqual(f.grain, 0.40, accuracy: 1e-12); XCTAssertEqual(f.grainSize, 0.4)
    }
}
