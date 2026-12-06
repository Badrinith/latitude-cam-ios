//
//  RollStoreTests.swift
//  LatitudeCam
//
//  The loaded roll and the shelf of finished ones survive relaunch, and a
//  stock is only offered at a push the sensor can reach.
//

import XCTest
@testable import LatitudeCam

final class RollStoreTests: XCTestCase {
    private var defaults: UserDefaults!
    private let harbour = FilmPreset.all.first { $0.id == "harbour" }!
    private let ledger = FilmPreset.all.first { $0.id == "ledger" }!
    private let ash = FilmPreset.all.first { $0.id == "ash" }!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: "RollStoreTests")!
        defaults.removePersistentDomain(forName: "RollStoreTests")
    }

    func testLoadedRollSurvivesANewStore() {
        let store = RollStore(defaults: defaults)
        let roll = Roll(stock: harbour)!
        XCTAssertTrue(store.load(roll))
        XCTAssertEqual(RollStore(defaults: defaults).current, roll)
    }

    func testFireIsPersistedImmediately() {
        let store = RollStore(defaults: defaults)
        store.load(Roll(stock: harbour)!)
        store.update { _ = $0.fire() }
        let again = RollStore(defaults: defaults)
        XCTAssertEqual(again.current?.shot, 1)
        XCTAssertEqual(again.current?.cocked, false)
    }

    func testCannotLoadOverALoadedRoll() {
        let store = RollStore(defaults: defaults)
        let first = Roll(stock: harbour)!
        XCTAssertTrue(store.load(first))
        XCTAssertFalse(store.load(Roll(stock: ash)!))
        XCTAssertEqual(store.current, first)
    }

    func testRewindKeepsAShotRoll() {
        let store = RollStore(defaults: defaults)
        store.load(Roll(stock: harbour)!)
        store.update { _ = $0.fire() }
        store.rewind()
        XCTAssertNil(store.current)
        XCTAssertEqual(store.history.first?.shot, 1)
        XCTAssertEqual(RollStore(defaults: defaults).history.first?.shot, 1)
    }

    func testRewindDiscardsAnUnshotRoll() {
        let store = RollStore(defaults: defaults)
        store.load(Roll(stock: harbour)!)
        store.rewind()
        XCTAssertNil(store.current)
        XCTAssertTrue(store.history.isEmpty)
    }

    // RAW frames record two assets (square JPEG + full-frame DNG), spec §6.9.
    func testRAWFrameWithTwoAssetsSurvivesANewStore() {
        let store = RollStore(defaults: defaults)
        store.load(Roll(stock: harbour)!)
        store.update {
            $0.wind()
            $0.fire()
            $0.record(assetID: "jpeg")
            $0.record(assetID: "dng")
        }
        XCTAssertEqual(store.current?.shot, 1)
        XCTAssertEqual(RollStore(defaults: defaults).current, store.current)
    }

    func testCorruptStoredRollLoadsAsNoRoll() {
        defaults.set(Data("garbage".utf8), forKey: Pref.currentRoll)
        XCTAssertNil(RollStore(defaults: defaults).current)
    }

    func testInconsistentStoredRollLoadsAsNoRoll() throws {
        let data = try JSONEncoder().encode(Roll(stock: harbour)!)
        var dict = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        dict["shot"] = 99
        defaults.set(try JSONSerialization.data(withJSONObject: dict), forKey: Pref.currentRoll)
        XCTAssertNil(RollStore(defaults: defaults).current)
    }

    func testOneBadHistoryEntryKeepsTheRest() throws {
        let enc = JSONEncoder()
        let good = Roll(stock: harbour)!
        var bad = try XCTUnwrap(JSONSerialization.jsonObject(
            with: enc.encode(Roll(stock: ash)!)) as? [String: Any])
        bad["shot"] = 99
        let goodObj = try JSONSerialization.jsonObject(with: enc.encode(good))
        defaults.set(try JSONSerialization.data(withJSONObject: [bad, goodObj]),
                     forKey: Pref.rollHistory)
        let store = RollStore(defaults: defaults)
        XCTAssertEqual(store.history.count, 1)
        XCTAssertEqual(store.history.first, good)
    }

    func testPushBeyondSensorIsUnavailable() {
        XCTAssertFalse(RollStore.isAvailable(stock: ledger, push: 2, isoRange: 50...1600))
        XCTAssertTrue(RollStore.isAvailable(stock: harbour, push: 2, isoRange: 50...3200))
        XCTAssertTrue(RollStore.isAvailable(stock: ash, push: -1, isoRange: 50...3200))
    }
}
