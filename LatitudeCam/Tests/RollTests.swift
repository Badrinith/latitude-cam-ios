//
//  RollTests.swift
//  LatitudeCam
//
//  A roll is one stock, a fixed number of frames, and a crank that has to be
//  wound between exposures.
//

import XCTest
@testable import LatitudeCam

final class RollTests: XCTestCase {
    private let harbour = FilmPreset.all.first { $0.id == "harbour" }!
    private let porcelain = FilmPreset.all.first { $0.id == "porcelain" }!

    func testNewRollIsReadyOnFrameOne() {
        let r = Roll(stock: harbour)!
        XCTAssertEqual(r.shot, 0)
        XCTAssertTrue(r.cocked)
        XCTAssertEqual(r.nextFrame, 1)
        XCTAssertEqual(r.length, 12)
        XCTAssertEqual(r.iso, 400)
    }

    func testFireExposesAndUncocks() {
        var r = Roll(stock: harbour)!
        XCTAssertTrue(r.fire())
        XCTAssertEqual(r.shot, 1)
        XCTAssertFalse(r.cocked)
        XCTAssertEqual(r.nextFrame, 2)
    }

    func testSecondFireWithoutWindIsRefused() {
        var r = Roll(stock: harbour)!
        XCTAssertTrue(r.fire())
        XCTAssertFalse(r.fire())
        XCTAssertEqual(r.shot, 1)
    }

    func testWindWhenCockedIsRefused() {
        var r = Roll(stock: harbour)!
        XCTAssertFalse(r.wind())
    }

    func testWindRecocks() {
        var r = Roll(stock: harbour)!
        XCTAssertTrue(r.fire())
        XCTAssertTrue(r.wind())
        XCTAssertTrue(r.cocked)
    }

    func testCrankGoesSlackAfterLastFrame() {
        var r = Roll(stock: harbour)!
        for _ in 0..<11 { XCTAssertTrue(r.fire()); XCTAssertTrue(r.wind()) }
        XCTAssertTrue(r.fire())
        XCTAssertTrue(r.isFinished)
        XCTAssertFalse(r.wind())
        XCTAssertFalse(r.fire())
        XCTAssertEqual(r.nextFrame, 12)
    }

    func testPushChangesISO() {
        XCTAssertEqual(Roll(stock: harbour, push: 1)!.iso, 800)
        XCTAssertEqual(Roll(stock: harbour, push: -1)!.iso, 200)
        XCTAssertEqual(Roll(stock: harbour, push: 2)!.iso, 1600)
        XCTAssertEqual(Roll(stock: porcelain, push: 0)!.iso, 160)
    }

    func testInvalidLengthOrPushIsRejected() {
        XCTAssertNil(Roll(stock: harbour, length: 20))
        XCTAssertNil(Roll(stock: harbour, push: 3))
    }

    func testCodableRoundTrip() throws {
        var r = Roll(stock: harbour)!
        _ = r.fire(); _ = r.wind(); r.record(assetID: "A")
        let data = try JSONEncoder().encode(r)
        let back = try JSONDecoder().decode(Roll.self, from: data)
        XCTAssertEqual(back, r)
    }
}
