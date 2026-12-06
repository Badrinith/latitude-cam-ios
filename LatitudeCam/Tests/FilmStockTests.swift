//
//  FilmStockTests.swift
//  LatitudeCam
//
//  A roll is loaded at one box speed and one colour balance, so every stock
//  has to answer both questions. These pin the spec's table.
//

import XCTest
@testable import LatitudeCam

final class FilmStockTests: XCTestCase {
    func testEveryStockHasTheSpecSpeed() {
        let expected = ["neutral": 200, "vermilion": 100, "meridian": 200, "porcelain": 160,
                        "amber": 200, "harbour": 400, "ledger": 500, "mono": 400,
                        "ash": 100, "slate": 200, "rust": 400]
        XCTAssertEqual(FilmPreset.all.count, expected.count)
        for p in FilmPreset.all { XCTAssertEqual(p.boxISO, expected[p.id], p.id) }
    }

    func testOnlyLedgerIsTungsten() {
        for p in FilmPreset.all { XCTAssertEqual(p.balance, p.id == "ledger" ? .tungsten : .daylight, p.id) }
    }

    /// render() maps inputNeutral → inputTargetNeutral 6500. Daylight must be the identity.
    func testDaylightRendersNeutralAndTungstenCools() {
        XCTAssertEqual(ColourBalance.daylight.renderKelvin, 6500)
        XCTAssertEqual(ColourBalance.tungsten.renderKelvin, 3200)
    }
}
