import XCTest
import CoreGraphics
import LatitudeKit
@testable import Latitude2

final class BareGestureTests: XCTestCase {
    private let size = CGSize(width: 440, height: 956)
    private let safe = Insets(top: 62, bottom: 34)
    private let small = (size: CGSize(width: 375, height: 667), safe: Insets(top: 20))

    private func g(_ x: CGFloat, _ y: CGFloat, _ dx: CGFloat = 0, _ dy: CGFloat = 0) -> BareGesture {
        BareGesture.classify(start: CGPoint(x: x, y: y), translation: CGSize(width: dx, height: dy), size: size, safe: safe)
    }

    func testEdgeStartsAreIgnored() {
        XCTAssertEqual(g(10, 400, 100, 0), .none)                // left edge, a sideways drag
        XCTAssertEqual(g(430, 400, -100, 0), .none)              // right edge
        XCTAssertEqual(g(200, 10, 0, 100), .none)                // top edge
        XCTAssertEqual(g(200, 950, 0, -100), .none)              // bottom edge: the home swipe
        XCTAssertEqual(g(23.9, 400), .none)
        XCTAssertNotEqual(g(24, 400), .none)                     // 24 pt in, it counts
        XCTAssertNotEqual(g(416, 400), .none)
    }

    func testBottomBandTapIsShutter() {
        let top = size.height - safe.bottom - 0.22 * size.height  // the band's top edge
        XCTAssertEqual(g(220, top + 1), .shutter)
        XCTAssertEqual(g(220, top + 1, 6, -6), .shutter)         // under 10 pt
        XCTAssertEqual(g(220, size.height - safe.bottom - 1), .shutter)
        XCTAssertEqual(g(220, top - 1), .focus(CGPoint(x: 220, y: top - 1)))   // just above: a tap focuses
        let s = BareGesture.classify(start: CGPoint(x: 187, y: 600), translation: .zero, size: small.size, safe: small.safe)
        XCTAssertEqual(s, .shutter)                              // the small phone, no bottom inset
        XCTAssertTrue(BareGesture.inBand(CGPoint(x: 220, y: top + 1), size: size, safe: safe))
        XCTAssertFalse(BareGesture.inBand(CGPoint(x: 220, y: top - 1), size: size, safe: safe))
    }

    func testVerticalDragIsExposureInThirds() {
        XCTAssertEqual(g(220, 400, 0, -24), .exposure(thirds: 1))       // up is brighter
        XCTAssertEqual(g(220, 400, 5, -71), .exposure(thirds: 2))       // whole thirds only
        XCTAssertEqual(g(220, 400, 0, 48), .exposure(thirds: -2))       // down is darker
        XCTAssertEqual(g(220, 400, 0, -15), .exposure(thirds: 0))       // moving, not yet a third
        XCTAssertEqual(g(220, 400, 20, -30), .exposure(thirds: 1))      // mostly vertical
    }

    func testHorizontalDragStepsFilm() {
        XCTAssertEqual(g(220, 400, -60, 0), .film(steps: 1))            // leftward: the next film
        XCTAssertEqual(g(220, 400, -179, 10), .film(steps: 2))
        XCTAssertEqual(g(220, 400, 120, 0), .film(steps: -2))           // rightward: the one before
        XCTAssertEqual(g(220, 400, 30, 0), .film(steps: 0))
        XCTAssertEqual(g(220, 800, -60, 0), .film(steps: 1))            // from the band too, once it moves
    }

    func testTapElsewhereFocuses() {
        XCTAssertEqual(g(150, 300), .focus(CGPoint(x: 150, y: 300)))
        XCTAssertEqual(g(150, 300, 7, 7), .focus(CGPoint(x: 150, y: 300)))     // under 10 pt is a tap
        XCTAssertNotEqual(g(150, 300, 0, 10), .focus(CGPoint(x: 150, y: 300)))
    }

    func testSwipeUpFromTheBandOpensTheGalleryAndDoesNotShoot() {
        XCTAssertEqual(BareGesture.band(translation: CGSize(width: 0, height: -5)), .press)
        XCTAssertEqual(BareGesture.band(translation: CGSize(width: 4, height: -40)), .gallery)
        XCTAssertEqual(BareGesture.band(translation: CGSize(width: -70, height: -10)), .film(steps: 1))
        XCTAssertEqual(BareGesture.band(translation: CGSize(width: 0, height: 30)), .cancel)   // down: swallowed, no shot
    }

    @MainActor func testSwipeUpFromTheBandCancelsThePress() {
        let spy = ControlsModelTests.Spy(), feels = ControlsModelTests.Feels()
        let m = ControlsModel(camera: spy, feel: feels, reduceMotion: { false })
        spy.onReadback?(CameraReadback(shutter: 1.0 / 60, iso: 100, aperture: 1.78, lensPosition: 0.5, kelvin: 5500, meterOffset: 0, isLocked: false))
        m.onFire = { .saved(frame: 1) }
        let band = BareBand(controls: m)
        band.changed(CGSize(width: 0, height: 0))                  // touch down: the lens rests
        XCTAssertEqual(spy.locks.first, true)
        band.changed(CGSize(width: 0, height: -20))
        band.changed(CGSize(width: 0, height: -60))                // a swipe up
        XCTAssertEqual(band.ended(CGSize(width: 0, height: -80), inside: true), .gallery)
        XCTAssertEqual(m.shots, 0)

        let tap = BareBand(controls: m)
        tap.changed(.zero)
        XCTAssertEqual(tap.ended(CGSize(width: 2, height: -2), inside: true), .press)   // a tap in the band shoots
        XCTAssertEqual(m.shots, 1)
    }

    @MainActor func testVoiceOverReachesEverything() {
        XCTAssertEqual(BareScreen.actionNames, ["Take photo", "Brighter", "Darker", "Next film", "Previous film", "Next lens", "Pro",
                                                "Gallery", "Settings", "All films", "Next key"])
        // Every job in the spec's goals is an action, and every action has a name: the names are the enum's.
        XCTAssertEqual(BareScreen.actionNames, BareScreen.Action.allCases.map(\.rawValue))
        XCTAssertEqual(Set(BareScreen.actionNames).count, BareScreen.actionNames.count)
    }

    @MainActor func testTheBarReachesEveryControlWithoutAGesture() {
        let jobs: Set<BareScreen.Action> = [.settings, .pro, .brighter, .darker, .nextFilm, .previousFilm, .nextLens, .allFilms]
        XCTAssertTrue(jobs.isSubset(of: Set(BareBar.items)))
        XCTAssertEqual(BareBar.seconds, 4)
        XCTAssertTrue(CameraDesign.bare.hint.contains("Two fingers: tap for Pro, swipe down for settings"))   // the hint teaches them
        XCTAssertTrue(CameraDesign.bare.hint.contains("frame count"))
        XCTAssertEqual(CameraDesign.pop.hint, CameraDesign.pop.line)
        for phone in PopLayoutTests.phones {
            let safeRect = CGRect(x: phone.safe.left, y: phone.safe.top, width: phone.size.width - phone.safe.left - phone.safe.right,
                                  height: phone.size.height - phone.safe.top - phone.safe.bottom)
            let centre = CGRect(x: phone.size.width / 3, y: phone.size.height / 3, width: phone.size.width / 3, height: phone.size.height / 3)
            let band = BareGesture.bandTop(size: phone.size, safe: phone.safe)
            let right = BareBar.resolve(size: phone.size, safe: phone.safe, hand: .right)
            let left = BareBar.resolve(size: phone.size, safe: phone.safe, hand: .left)
            XCTAssertEqual(right.count, BareBar.items.count)
            for (r, l) in zip(right, left) {
                for (hand, rect) in [("right", r), ("left", l)] {
                    let tag = "\(phone.name) \(hand) \(rect)"
                    XCTAssertGreaterThanOrEqual(rect.width, 44, tag); XCTAssertGreaterThanOrEqual(rect.height, 44, tag)
                    XCTAssertTrue(safeRect.contains(rect), tag)
                    XCTAssertFalse(rect.intersects(centre), tag)
                    XCTAssertLessThanOrEqual(rect.maxY, band, tag)             // never on the shutter band
                }
                XCTAssertEqual(l.minX, phone.size.width - r.maxX, accuracy: 0.001)   // the left hand mirrors the right
                XCTAssertEqual(l.minY, r.minY)
                XCTAssertGreaterThan(r.midX, phone.size.width / 2)                   // the thumb's side
            }
            for (a, b) in zip(right, right.dropFirst()) { XCTAssertFalse(a.intersects(b), phone.name) }
        }
    }
}
