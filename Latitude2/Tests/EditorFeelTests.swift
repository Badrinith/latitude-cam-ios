import LatitudeKit
import XCTest
@testable import Latitude2

final class EditorFeelTests: XCTestCase {
    func testSliderStopsOnZeroButNotLeavingIt() {
        XCTAssertEqual(EditorFeel.slider(from: 0.46, to: 0.53, origin: 0.5), .fullStop)   // across
        XCTAssertEqual(EditorFeel.slider(from: 0.53, to: 0.5, origin: 0.5), .fullStop)    // onto
        XCTAssertNil(EditorFeel.slider(from: 0.5, to: 0.52, origin: 0.5))                 // off
    }

    func testSliderWallOnceAtEachEnd() {
        XCTAssertEqual(EditorFeel.slider(from: 0.97, to: 1, origin: 0.5), .wall)
        XCTAssertEqual(EditorFeel.slider(from: 0.02, to: 0, origin: 0), .wall)
        XCTAssertNil(EditorFeel.slider(from: 1, to: 1, origin: 0.5))                      // held past the end: once only
    }

    func testSliderTicksEachTenth() {
        XCTAssertEqual(EditorFeel.slider(from: 0.68, to: 0.71, origin: 0.5), .tick)
        XCTAssertNil(EditorFeel.slider(from: 0.71, to: 0.75, origin: 0.5))
    }

    func testCurveTicksOnTheStraightLine() {
        XCTAssertEqual(EditorFeel.curve(2, from: 0.45, to: 0.55), .tick)                  // midtones sit at 0.5
        XCTAssertNil(EditorFeel.curve(2, from: 0.55, to: 0.6))
        XCTAssertNil(EditorFeel.curve(0, from: 0, to: 0.1))                               // leaving the line
    }

    func testWheelRimCentreAndHueMarks() {
        XCTAssertEqual(EditorFeel.wheel(from: (10, 0.9), to: (10, 1)), .wall)
        XCTAssertEqual(EditorFeel.wheel(from: (10, 0.1), to: (10, 0)), .fullStop)
        XCTAssertEqual(EditorFeel.wheel(from: (28, 0.5), to: (31, 0.5)), .tick)
        XCTAssertEqual(EditorFeel.wheel(from: (359, 0.5), to: (2, 0.5)), .tick)          // across 0°
        XCTAssertNil(EditorFeel.wheel(from: (31, 0.5), to: (40, 0.5)))
    }
}
