import AVFoundation
import XCTest
@testable import Latitude2

final class FirstRunTests: XCTestCase {
    func testShowsOnlyWhenNotDoneAndNotAsked() {
        let all: [AVAuthorizationStatus] = [.notDetermined, .authorized, .denied, .restricted]
        for done in [false, true] {
            for status in all {
                XCTAssertEqual(FirstRunScreen.shouldShow(done: done, camera: status), !done && status == .notDetermined, "\(done) \(status.rawValue)")
            }
        }
    }

    func testCopy() {
        XCTAssertEqual(FirstRunScreen.headingWhite, "Turn the ring.")
        XCTAssertEqual(FirstRunScreen.headingAmber, "Press the lens.")
        XCTAssertEqual(FirstRunScreen.steps, ["The ring sets whichever control is lit.",
                                              "The lens magnifies the centre, so you can check focus.",
                                              "Every frame keeps an untouched negative."])
        XCTAssertEqual(FirstRunScreen.key, "Allow the camera")
        XCTAssertEqual(FirstRunScreen.note, "Photos stay on this phone")
    }
}
