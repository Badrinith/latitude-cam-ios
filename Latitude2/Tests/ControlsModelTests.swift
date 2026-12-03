import XCTest
import LatitudeKit
@testable import Latitude2

@MainActor final class ControlsModelTests: XCTestCase {
    final class Feels: FeelPlayer { var played: [ControlFeel] = []; func play(_ f: ControlFeel) { played.append(f) } }
    private func make(refuseISO: Bool = false) -> (ControlsModel, SyntheticFeed, Feels) {
        let cam = SyntheticFeed(refusesLockedISO: refuseISO); cam.start(); let feels = Feels()
        return (ControlsModel(camera: cam, feel: feels, reduceMotion: { false }), cam, feels)
    }
    private func wait() async throws { try await Task.sleep(for: .milliseconds(300)) }

    func testItStartsAutomaticAndShowsLiveValuesWithAutoMarks() async throws {
        let (m, cam, _) = make(); defer { cam.stop() }; try await wait()
        XCTAssertEqual(m.keys.map(\.name), ["SHUTTER", "ISO", "ƒ", "FOCUS", "WB"])
        XCTAssertEqual(m.keys[0], KeyFace(name: "SHUTTER", value: "1/60", mark: .auto, isLit: true))
        XCTAssertEqual(m.keys[1].value, "100"); XCTAssertEqual(m.keys[1].mark, .auto)
        XCTAssertEqual(m.keys[2], KeyFace(name: "ƒ", value: "ƒ1.8", mark: .fixed, isLit: false))
        XCTAssertEqual(m.keys[3].value, "AF"); XCTAssertEqual(m.exposureFigure, "0.0"); XCTAssertEqual(m.exposureWords, "on the meter")
    }
    func testTurningTheDialSetsTheCameraAndTheFigureMoves() async throws {
        let (m, cam, feels) = make(); defer { cam.stop() }; try await wait()
        m.step(8)                                                         // A → 1/160
        try await wait()
        XCTAssertEqual(m.keys[0].value, "1/160"); XCTAssertEqual(m.keys[0].mark, KeyMark.none)
        XCTAssertEqual(cam.readback.shutter, 1.0 / 160, accuracy: 1e-6)
        XCTAssertEqual(m.keys[1].mark, .held)                             // this camera cannot leave ISO automatic beside a set shutter
        XCTAssertEqual(m.exposureFigure, "−1.4"); XCTAssertEqual(m.exposureWords, "stops under")
        XCTAssertEqual(feels.played.count, 8); XCTAssertEqual(feels.played.last, .tick)
    }
    func testLightingAKeyClicksAndTheDialThenSetsThatKey() async throws {
        let (m, cam, feels) = make(); defer { cam.stop() }; try await wait()
        m.light(.whiteBalance); XCTAssertEqual(feels.played, [.keyClick]); XCTAssertTrue(m.keys[4].isLit); XCTAssertFalse(m.keys[0].isLit)
        m.step(-10); try await wait()
        XCTAssertEqual(m.keys[4].mark, KeyMark.none); XCTAssertEqual(cam.readback.kelvin, 7500, accuracy: 1)
    }
    func testACameraThatRefusesISOKeepsTheKeyOnAuto() async throws {
        let (m, cam, feels) = make(refuseISO: true); defer { cam.stop() }; try await wait()
        m.light(.iso); m.step(6)
        XCTAssertEqual(m.keys[1].mark, .auto); XCTAssertEqual(m.dial.stop.label, "A"); XCTAssertEqual(feels.played, [.keyClick, .wall])
    }
    func testTheFixedApertureKeyDoesNotTurn() async throws {
        let (m, cam, feels) = make(); defer { cam.stop() }; try await wait()
        m.light(.aperture); m.step(3)
        XCTAssertEqual(m.keys[2].value, "ƒ1.8"); XCTAssertEqual(feels.played, [.keyClick, .wall])
    }
    func testRestingOnTheLensLocksAndLiftingSnapsAndSaysNothingWasSaved() async throws {
        let (m, cam, feels) = make(); defer { cam.stop() }; try await wait()
        m.lensRested(); try await wait(); XCTAssertTrue(m.isLocked); XCTAssertTrue(cam.readback.isLocked)
        m.lensLifted(fired: true); try await wait()
        XCTAssertFalse(m.isLocked); XCTAssertEqual(feels.played, [.lockBump, .shutterSnap]); XCTAssertEqual(m.notice, "NOT SAVED · CAPTURE COMES NEXT")
        try await Task.sleep(for: .milliseconds(2100)); XCTAssertNil(m.notice)
    }
    func testSlidingOffTheLensDoesNotFire() async throws {
        let (m, cam, feels) = make(); defer { cam.stop() }; try await wait()
        m.lensRested(); m.lensLifted(fired: false)
        XCTAssertEqual(feels.played, [.lockBump]); XCTAssertNil(m.notice)
    }
    func testADragCancelledByRotationKeepsTheValue() async throws {
        let (m, cam, feels) = make(); defer { cam.stop() }; try await wait()
        m.dragBegan(); m.dragged(byDegrees: 8); m.dragCancelled()
        XCTAssertEqual(m.dial.stop.label, "1/30"); XCTAssertEqual(m.dial.turn, 0); XCTAssertEqual(feels.played, [.fullStop])
    }
}
