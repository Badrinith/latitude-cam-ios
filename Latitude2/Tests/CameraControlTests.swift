import XCTest
import LatitudeKit
@testable import Latitude2

@MainActor final class CameraControlTests: XCTestCase {
    /// Gives a command its usual time to land, then waits for the readback to hold still across two looks, so a slow machine is waited for.
    private func settle(_ feed: SyntheticFeed) async throws -> CameraReadback {
        try await Task.sleep(for: .milliseconds(250))
        var last = feed.readback
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(150))
            if feed.readback == last { return last }
            last = feed.readback
        }
        return last
    }
    func testTheSyntheticCameraStartsAutomaticOnTheMeter() async throws {
        let f = SyntheticFeed(); f.start(); defer { f.stop() }
        let r = try await settle(f)
        XCTAssertEqual(r.shutter, 1.0 / 60, accuracy: 1e-6); XCTAssertEqual(r.iso, 100, accuracy: 0.5); XCTAssertEqual(r.meterOffset, 0, accuracy: 0.05)
        XCTAssertTrue(f.limits.abilities.canLockISO); XCTAssertEqual(f.limits.apertureStops, [1.78])
    }
    func testTheSyntheticCameraReachesAFullSecond() {
        XCTAssertEqual(SyntheticFeed().limits.shutterSlowest, 1)
    }
    func testAFasterShutterReadsUnder() async throws {
        let f = SyntheticFeed(); f.start(); defer { f.stop() }
        f.setExposure(.manual(shutter: .value(1.0 / 240), iso: .value(100), aperture: .held))
        let r = try await settle(f)
        XCTAssertEqual(r.shutter, 1.0 / 240, accuracy: 1e-6); XCTAssertEqual(r.meterOffset, -2, accuracy: 0.05)
    }
    func testOnlyTheLatestOfManyCommandsLands() async throws {
        let f = SyntheticFeed(); f.start(); defer { f.stop() }
        for d in [30.0, 60, 125, 250, 500, 1000] { f.setExposure(.manual(shutter: .value(1 / d), iso: .value(100), aperture: .held)) }
        let r = try await settle(f)   // await cannot sit in XCTAssert's autoclosure
        XCTAssertEqual(r.shutter, 1.0 / 1000, accuracy: 1e-7)
    }
    func testValuesAreClampedToTheLimits() async throws {
        let f = SyntheticFeed(); f.start(); defer { f.stop() }
        f.setExposure(.manual(shutter: .value(2), iso: .value(99999), aperture: .held)); f.setWhiteBalance(kelvin: 100, tint: 0); f.setFocus(lensPosition: 7)
        let r = try await settle(f)
        XCTAssertEqual(r.shutter, 1, accuracy: 1e-6); XCTAssertEqual(r.iso, 6400, accuracy: 0.5); XCTAssertEqual(r.kelvin, 2800, accuracy: 1); XCTAssertEqual(r.lensPosition, 1, accuracy: 1e-6)
    }
    func testAGreyCardReadingLocksWhiteBalanceAndABadOneChangesNothing() async throws {
        let f = SyntheticFeed(); f.start(); defer { f.stop() }
        let bad = await f.measureWhite(centre: [0.01, 0.01, 0.01]); XCTAssertNil(bad)
        let none = try await settle(f); XCTAssertEqual(none.kelvin, 5500, accuracy: 1); XCTAssertEqual(none.tint, 0)
        let card = await f.measureWhite(centre: [0.4, 0.3, 0.2]), m = try XCTUnwrap(card)   // a warm card reads red-heavy: the correction boosts blue over red, so the kelvin is low
        let r = try await settle(f)
        XCTAssertEqual(r.kelvin, m.kelvin, accuracy: 1); XCTAssertLessThan(r.kelvin, 5500); XCTAssertEqual(r.tint, m.tint, accuracy: 1e-6)
        f.setWhiteBalance(kelvin: nil, tint: 9)
        let auto = try await settle(f); XCTAssertEqual(auto.tint, 0)
    }
    func testLockFreezesAndUnlockRestores() async throws {
        let f = SyntheticFeed(); f.start(); defer { f.stop() }
        f.setLocked(true); let held = try await settle(f); XCTAssertTrue(held.isLocked)   // await cannot sit in XCTAssert's autoclosure
        f.setLocked(false); let freed = try await settle(f); XCTAssertFalse(freed.isLocked)
    }
    func testCommandsSurviveAStopAndStart() async throws {
        let f = SyntheticFeed(); f.start()
        f.setExposure(.manual(shutter: .value(1.0 / 500), iso: .value(200), aperture: .held)); _ = try await settle(f)
        f.stop(); f.start(); defer { f.stop() }
        let r = try await settle(f)
        XCTAssertEqual(r.shutter, 1.0 / 500, accuracy: 1e-7); XCTAssertEqual(r.iso, 200, accuracy: 0.5)
    }
    func testACameraThatRefusesALockedISORefusesAndKeepsOnAutomatic() async throws {
        let f = SyntheticFeed(refusesLockedISO: true); f.start(); defer { f.stop() }
        XCTAssertFalse(f.limits.abilities.canLockISO); XCTAssertFalse(f.limits.abilities.canSetShutterWithAutoISO)
        var refused: [ControlKey] = []
        f.onRefused = { refused.append($0) }
        f.setExposure(.manual(shutter: .value(1.0 / 125), iso: .value(800), aperture: .held))
        var r = try await settle(f)
        XCTAssertEqual(refused, [.iso]); XCTAssertEqual(r.shutter, 1.0 / 60, accuracy: 1e-7); XCTAssertEqual(r.iso, 100, accuracy: 0.5)
        f.setExposure(.manual(shutter: .value(1.0 / 125), iso: .automatic, aperture: .held))   // nor a set shutter beside an automatic ISO
        r = try await settle(f)
        XCTAssertEqual(refused, [.iso, .shutter]); XCTAssertEqual(r.shutter, 1.0 / 60, accuracy: 1e-7); XCTAssertEqual(r.meterOffset, 0, accuracy: 0.05)
    }
    func testValuesThatAreNotNumbersAreIgnored() async throws {
        let f = SyntheticFeed(); f.start(); defer { f.stop() }
        f.setFocus(lensPosition: 0.3); f.setWhiteBalance(kelvin: 4000, tint: 0)
        let before = try await settle(f)
        f.setFocus(lensPosition: .nan); f.setWhiteBalance(kelvin: .nan, tint: 0)
        let after = try await settle(f)
        XCTAssertEqual(after, before); XCTAssertEqual(after.lensPosition, 0.3, accuracy: 1e-9); XCTAssertEqual(after.kelvin, 4000, accuracy: 1e-9)
    }
    func testAnExposureGivenWhileLockedWaitsForTheUnlock() async throws {
        let f = SyntheticFeed(); f.start(); defer { f.stop() }
        f.setLocked(true); _ = try await settle(f)
        f.setExposure(.manual(shutter: .value(1.0 / 500), iso: .value(200), aperture: .held))
        let held = try await settle(f)
        XCTAssertEqual(held.shutter, 1.0 / 60, accuracy: 1e-7); XCTAssertEqual(held.iso, 100, accuracy: 0.5)
        f.setLocked(false)
        let freed = try await settle(f)
        XCTAssertEqual(freed.shutter, 1.0 / 500, accuracy: 1e-7); XCTAssertEqual(freed.iso, 200, accuracy: 0.5)
    }
}
