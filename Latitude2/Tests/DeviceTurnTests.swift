import XCTest
import UIKit
import LatitudeKit
@testable import Latitude2

@MainActor final class DeviceTurnTests: XCTestCase {
    func testTheAngleReadsUprightForEachWayTheDeviceIsHeld() {
        XCTAssertEqual(DeviceTurn.angle(for: .portrait, keeping: 55), 0)
        XCTAssertEqual(DeviceTurn.angle(for: .landscapeLeft, keeping: 0), 90)
        XCTAssertEqual(DeviceTurn.angle(for: .landscapeRight, keeping: 0), -90)
        XCTAssertEqual(DeviceTurn.angle(for: .portraitUpsideDown, keeping: 0), 180)
    }
    func testFaceUpFaceDownAndUnknownKeepTheLastAngle() {
        for o: UIDeviceOrientation in [.faceUp, .faceDown, .unknown] { XCTAssertEqual(DeviceTurn.angle(for: o, keeping: 90), 90) }
        let source = DeviceTurnSource()
        source.update(.landscapeRight); source.update(.faceUp)
        XCTAssertEqual(source.degrees, -90)
        source.update(.portrait); XCTAssertEqual(source.degrees, 0)
    }
    func testTheAngleIsZeroWhereTheInterfaceRotatesItself() {
        XCTAssertEqual(DeviceTurn.shown(90, locked: false), 0)
        XCTAssertEqual(DeviceTurn.shown(-90, locked: true), -90)
    }
    func testTheOuterScreenIsPortraitOnlyAndTheInnerScreenTakesEveryOrientation() {
        XCTAssertEqual(OrientationPolicy.supported(screen: CGSize(width: 466, height: 678)), .portrait)
        XCTAssertEqual(OrientationPolicy.supported(screen: CGSize(width: 678, height: 466)), .portrait)   // the same screen, sideways
        XCTAssertEqual(OrientationPolicy.supported(screen: CGSize(width: 440, height: 956)), .portrait)   // a phone
        XCTAssertEqual(OrientationPolicy.supported(screen: CGSize(width: 951, height: 669)), .all)
        XCTAssertEqual(OrientationPolicy.supported(screen: CGSize(width: 669, height: 951)), .all)
    }
    func testTheAppDelegateAnswersByTheWindowsScreen() {
        let outer = UIWindow(frame: CGRect(x: 0, y: 0, width: 10, height: 10))
        // A window without a scene has the main screen, which on a phone simulator is portrait-only, on an iPad all.
        let mask = AppDelegate().application(.shared, supportedInterfaceOrientationsFor: outer)
        XCTAssertEqual(mask, OrientationPolicy.supported(screen: UIScreen.main.bounds.size))
    }
}
