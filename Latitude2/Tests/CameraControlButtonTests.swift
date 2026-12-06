import XCTest
import LatitudeKit
@testable import Latitude2

@MainActor final class CameraControlButtonTests: XCTestCase {
    final class Quiet: FeelPlayer { func play(_ f: ControlFeel) {} }
    func testTheButtonFollowsTheLitKey() async throws {
        let cam = SyntheticFeed(); cam.start(); defer { cam.stop() }
        let m = ControlsModel(camera: cam, feel: Quiet(), reduceMotion: { false }); try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(m.buttonLadder.title, "Shutter"); XCTAssertEqual(m.buttonLadder.labels.first, "A"); XCTAssertEqual(m.buttonLadder.selected, 0)
        let i = try XCTUnwrap(m.buttonLadder.labels.firstIndex(of: "1/60"))   // the ladder runs past 1/30 since 2D, so find the stop by name
        m.step(i); XCTAssertEqual(m.buttonLadder.selected, i); XCTAssertEqual(m.buttonLadder.labels[i], "1/60")
        m.light(.whiteBalance); XCTAssertEqual(m.buttonLadder.title, "White Balance"); XCTAssertEqual(m.buttonLadder.labels.last, "A")
    }
    func testAFixedApertureOffersOneChoice() async throws {
        let cam = SyntheticFeed(); cam.start(); defer { cam.stop() }
        let m = ControlsModel(camera: cam, feel: Quiet(), reduceMotion: { false }); try await Task.sleep(for: .milliseconds(300))
        m.light(.aperture); XCTAssertEqual(m.buttonLadder.labels, ["ƒ1.8"])
    }
    func testASlideOnTheButtonTurnsTheDialAStopAtATime() async throws {
        let cam = SyntheticFeed(); cam.start(); defer { cam.stop() }
        let m = ControlsModel(camera: cam, feel: Quiet(), reduceMotion: { false }); try await Task.sleep(for: .milliseconds(300))
        m.select(index: 4); XCTAssertEqual(m.buttonLadder.selected, 4)
        m.select(index: 999); XCTAssertEqual(m.buttonLadder.selected, m.buttonLadder.labels.count - 1)   // an end is a wall
        m.select(index: 0); XCTAssertEqual(m.buttonLadder.selected, 0)
        m.light(.focus); XCTAssertEqual(m.buttonLadder.pickerTitle(5), "5"); XCTAssertEqual(m.buttonLadder.pickerTitle(0), "NEAR")
    }
}
