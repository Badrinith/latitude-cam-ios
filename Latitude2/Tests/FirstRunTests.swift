import SwiftUI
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

    func testPagesRunInOrderAndEndOnTheCamera() {
        typealias Page = FirstRunScreen.Page
        XCTAssertEqual(Page.allCases, [.ring, .lens, .camera])
        XCTAssertEqual(Page.ring.next, .lens)
        XCTAssertEqual(Page.lens.next, .camera)
        XCTAssertNil(Page.camera.next)     // the last page asks for the camera instead of going on
        XCTAssertEqual(Page.allCases.map(\.count), ["1 of 3", "2 of 3", "3 of 3"])
    }

    func testCopy() {
        typealias Page = FirstRunScreen.Page
        XCTAssertEqual(Page.allCases.map(\.title), ["Turn the ring", "Rest, then press the lens", "Allow the camera"])
        XCTAssertEqual(Page.ring.text, "Tap a key — speed, ISO, aperture, focus or white balance — then turn the glass ring. It ticks each third of a stop.")
        XCTAssertEqual(Page.lens.text, "Resting a finger locks exposure and focus. Press to take the picture. The lens shows the centre, magnified.")
        XCTAssertEqual(Page.camera.text, "Latitude needs the camera to take pictures. There is no account, and your photos stay on this iPhone.")
        XCTAssertEqual(FirstRunScreen.key, "Allow camera")
        XCTAssertEqual(FirstRunScreen.note, "One payment. No subscription.")
        XCTAssertEqual(FirstRunScreen.lensRest, "Rest · locks")
        XCTAssertEqual(FirstRunScreen.lensPress, "Press · shoots")
        XCTAssertEqual(LaunchScreen.caption, "One renderer · every negative kept")
    }

    func testTheCardsGoRightOfTheFoldOnTheOpenDuo() {
        let fold = CGRect(x: 470, y: 0, width: 11, height: 669)
        XCTAssertEqual(FoldSplit<EmptyView>.split(fold: fold, width: 951, leading: 0), 481)
        XCTAssertEqual(FoldSplit<EmptyView>.split(fold: fold, width: 951, leading: 20), 461)    // measured from the safe area
        XCTAssertNil(FoldSplit<EmptyView>.split(fold: nil, width: 466, leading: 0))           // the folded Duo: one screen
        XCTAssertEqual(FoldSplit<EmptyView>.split(fold: nil, width: 951, leading: 0), 475.5)  // lying flat, no fold reported
    }
}
