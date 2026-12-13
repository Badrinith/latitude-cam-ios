import XCTest
import CoreGraphics
import LatitudeKit
@testable import Latitude2

final class WellglassLayoutTests: XCTestCase {
    private func targets(_ l: WellglassLayout) -> [(String, CGRect)] {
        [("wheelLeft", l.wheelLeft), ("wheelRight", l.wheelRight), ("ruby", l.ruby), ("prints", l.prints), ("turret", l.turret),
         ("shutter", l.shutter), ("mirror", l.mirror), ("settings", l.settings), ("pro", l.pro), ("reset", l.reset)]
            + l.keys.enumerated().map { ("key \($0.offset)", $0.element) }
    }

    func testWellglassFitsEveryPhone() {
        // Four keys with aperture on a variable lens: the iPhone 18 Pro and Pro Max, 375 x 812 when zoomed. A 375 x 667 phone (home
        // button) has no variable aperture.
        for phone in PopLayoutTests.phones { for count in phone.size.height > 667 ? [3, 4] : [3] {
            let size = phone.size
            let safeRect = CGRect(x: phone.safe.left, y: phone.safe.top, width: size.width - phone.safe.left - phone.safe.right,
                                  height: size.height - phone.safe.top - phone.safe.bottom)
            let right = WellglassLayout.resolve(size: size, safe: phone.safe, hand: .right, keys: count)
            let left = WellglassLayout.resolve(size: size, safe: phone.safe, hand: .left, keys: count)
            for (hand, l) in [("right", right), ("left", left)] {
                let tag = "\(phone.name) \(hand) \(count) keys"
                // The hood holds the picture: a 3:4 frame fits it whole, inside the hood's bevel.
                XCTAssertEqual(l.picture.width / l.picture.height, 3.0 / 4, accuracy: 0.001, tag)
                XCTAssertEqual(CameraDeck.fit(CGSize(width: 3, height: 4), in: l.picture.size).size.width, l.picture.width, accuracy: 0.01, tag)
                XCTAssertTrue(l.hood.contains(l.picture) && l.hood != l.picture, tag)
                XCTAssertTrue(safeRect.contains(l.hood), tag)
                XCTAssertGreaterThan(l.picture.width, 200, tag)
                let centre = CGPoint(x: l.picture.midX, y: l.picture.midY)
                let all = targets(l)
                for (name, r) in all {
                    XCTAssertGreaterThanOrEqual(r.width, 44, "\(tag) \(name)")
                    XCTAssertGreaterThanOrEqual(r.height, 44, "\(tag) \(name)")
                    XCTAssertTrue(safeRect.contains(r), "\(tag) \(name) \(r) outside \(safeRect)")
                    XCTAssertFalse(r.contains(centre), "\(tag) \(name) over the picture's centre")
                    XCTAssertFalse(r.intersects(l.hood), "\(tag) \(name) over the hood")
                }
                for (i, (a, ra)) in all.enumerated() {
                    for (b, rb) in all[(i + 1)...] { XCTAssertFalse(ra.intersects(rb), "\(tag) \(a) overlaps \(b)") }
                }
                XCTAssertFalse(l.meter.intersects(l.hood), tag)
                for (name, r) in all { XCTAssertFalse(l.meter.intersects(r), "\(tag) meter overlaps \(name)") }
                // The wheels: on the screen's edges, the left one on the left for both hands, centred on the hood, at least 44 pt wide.
                XCTAssertLessThan(l.wheelLeft.maxX, l.hood.minX, tag)
                XCTAssertGreaterThan(l.wheelRight.minX, l.hood.maxX, tag)
                XCTAssertLessThanOrEqual(l.wheelLeft.minX - phone.safe.left, 12, tag)
                XCTAssertLessThanOrEqual(size.width - phone.safe.right - l.wheelRight.maxX, 12, tag)
                XCTAssertEqual(l.wheelLeft.midY, l.hood.midY, accuracy: 0.001, tag)
                XCTAssertEqual(l.wheelRight.midY, l.hood.midY, accuracy: 0.001, tag)
                // The key picker stands above the right wheel, in its column.
                XCTAssertEqual(l.keys.count, count, tag)
                for k in l.keys { XCTAssertLessThanOrEqual(k.maxY, l.wheelRight.minY, tag); XCTAssertEqual(k.midX, l.wheelRight.midX, accuracy: 0.001, tag) }
                // The foot row is in the thumb's reach.
                XCTAssertGreaterThanOrEqual(l.shutter.minY, size.height - phone.safe.bottom - 200, tag)
            }
            // Hands swap the shutter and turret only.
            XCTAssertGreaterThan(right.shutter.midX, right.turret.midX, phone.name)
            XCTAssertLessThan(left.shutter.midX, left.turret.midX, phone.name)
            XCTAssertEqual(left.shutter.minX, size.width - right.shutter.maxX, accuracy: 0.001, phone.name)
            XCTAssertEqual(left.turret.minX, size.width - right.turret.maxX, accuracy: 0.001, phone.name)
            XCTAssertEqual(left.shutter.minY, right.shutter.minY, phone.name)
            for (name, a, b) in [("hood", left.hood, right.hood), ("wheelLeft", left.wheelLeft, right.wheelLeft), ("wheelRight", left.wheelRight, right.wheelRight),
                                 ("ruby", left.ruby, right.ruby), ("prints", left.prints, right.prints), ("meter", left.meter, right.meter),
                                 ("settings", left.settings, right.settings), ("mirror", left.mirror, right.mirror), ("pro", left.pro, right.pro)] {
                XCTAssertEqual(a, b, "\(phone.name) \(name) stays put")
            }
        } }
    }

    /// A drag along a wheel sets one stop every 16 pt, up for more; measured from where it started, so no stop is set twice.
    func testAWheelStepsEverySixteenPoints() {
        XCTAssertEqual(WellglassLayout.steps(along: -15, moved: 0).step, 0)
        XCTAssertEqual(WellglassLayout.steps(along: -16, moved: 0).step, 1)
        XCTAssertEqual(WellglassLayout.steps(along: -40, moved: 1).step, 1)
        XCTAssertEqual(WellglassLayout.steps(along: -40, moved: 2).step, 0)
        XCTAssertEqual(WellglassLayout.steps(along: 33, moved: 0).step, -2)
        XCTAssertEqual(WellglassLayout.steps(along: 10, moved: 2).step, -2)   // back past where it began
    }

    /// The right wheel sets exposure compensation in auto and the picked key in Pro.
    func testTheRightWheelFollowsPro() {
        XCTAssertEqual(WellglassLayout.rightWheel(pro: false, key: .iso), .bias)
        XCTAssertEqual(WellglassLayout.rightWheel(pro: true, key: .iso), .key(.iso))
        // The picker: aperture only on a lens whose aperture varies.
        XCTAssertEqual(ControlsModel.proKeys(WellglassLayout.pickerKeys, apertureVaries: false), [.shutter, .iso, .whiteBalance])
        XCTAssertEqual(ControlsModel.proKeys(WellglassLayout.pickerKeys, apertureVaries: true), [.shutter, .aperture, .iso, .whiteBalance])
    }

    /// The picture is mirrored by default, and never under Reduce Motion.
    func testMirrorDefaultsOnAndIsOffUnderReduceMotion() {
        let saved = Preferences.defaults
        Preferences.defaults = UserDefaults(suiteName: "WellglassLayoutTests")!
        Preferences.defaults.removePersistentDomain(forName: "WellglassLayoutTests")
        defer { Preferences.defaults = saved }
        XCTAssertTrue(Preferences.mirror)
        XCTAssertTrue(WellglassLayout.mirrored(Preferences.mirror, reduceMotion: false))
        XCTAssertFalse(WellglassLayout.mirrored(Preferences.mirror, reduceMotion: true))
        Preferences.mirror = false
        XCTAssertFalse(Preferences.mirror)
        XCTAssertFalse(WellglassLayout.mirrored(Preferences.mirror, reduceMotion: false))
    }
}
