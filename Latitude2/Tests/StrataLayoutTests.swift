import XCTest
import CoreGraphics
import LatitudeKit
@testable import Latitude2

final class StrataLayoutTests: XCTestCase {
    private func all(_ l: StrataLayout) -> [(String, CGRect)] {
        [("picture", l.picture), ("shutter", l.shutter), ("gallery", l.gallery), ("settings", l.settings), ("panel", l.panel)]
            + l.edges.enumerated().map { ("edge \($0.offset)", $0.element) }
    }

    func testStrataFitsEveryPhone() {
        for phone in PopLayoutTests.phones {
            let size = phone.size
            let safeRect = CGRect(x: phone.safe.left, y: phone.safe.top, width: size.width - phone.safe.left - phone.safe.right,
                                  height: size.height - phone.safe.top - phone.safe.bottom)
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            let reach = size.height - phone.safe.bottom - 260
            for lifted in [nil] + StrataSheet.allCases.map(Optional.some) {
                let right = StrataLayout.resolve(size: size, safe: phone.safe, hand: .right, lifted: lifted)
                let left = StrataLayout.resolve(size: size, safe: phone.safe, hand: .left, lifted: lifted)
                for (hand, l) in [("right", right), ("left", left)] {
                    let tag = "\(phone.name) \(hand) \(lifted.map { "\($0)" } ?? "rest")"
                    XCTAssertEqual(l.picture, CGRect(origin: .zero, size: size), tag)   // full bleed
                    XCTAssertEqual(l.edges.count, 3, tag)
                    var controls = [("shutter", l.shutter), ("gallery", l.gallery), ("settings", l.settings), ("pro", l.pro)]
                        + l.edges.enumerated().map { ("edge \($0.offset)", $0.element) }
                    if lifted != nil { controls.append(("panel", l.panel)) } else { XCTAssertEqual(l.panel, .zero, tag) }
                    for (name, r) in controls {
                        XCTAssertGreaterThanOrEqual(r.width, 44, "\(tag) \(name)")
                        XCTAssertGreaterThanOrEqual(r.height, 44, "\(tag) \(name)")
                        XCTAssertTrue(safeRect.contains(r), "\(tag) \(name) \(r) outside \(safeRect)")
                        XCTAssertFalse(r.contains(centre), "\(tag) \(name) over the picture's centre")
                    }
                    // The edges and the shutter are in the thumb's reach, side by side in the foot row; the edges never overlap.
                    for (name, r) in [("shutter", l.shutter)] + l.edges.map({ ("edge", $0) }) {
                        XCTAssertGreaterThanOrEqual(r.minY, reach, "\(tag) \(name) out of reach")
                        XCTAssertFalse(r.intersects(l.shutter) && r != l.shutter, "\(tag) \(name) under the shutter")
                    }
                    for (a, b) in [(0, 1), (1, 2), (0, 2)] { XCTAssertFalse(l.edges[a].intersects(l.edges[b]), tag) }
                    XCTAssertFalse(l.gallery.intersects(l.settings), tag)
                    if lifted != nil {
                        // Lifted: the panel lies above the edges and the shutter, below the picture's centre; it covers nothing.
                        XCTAssertLessThanOrEqual(l.panel.maxY, l.shutter.minY, tag)
                        for e in l.edges { XCTAssertLessThanOrEqual(l.panel.maxY, e.minY, tag) }
                        XCTAssertGreaterThan(l.panel.minY, centre.y, tag)
                        XCTAssertFalse(l.panel.intersects(l.gallery), tag)
                        XCTAssertGreaterThanOrEqual(l.panel.height, 44 * 2 + 40, tag)   // a row of keys and a ruler
                    }
                }
                // Glass, Film, Light, reading away from the hand: on the right hand Glass is rightmost, beside the shutter.
                XCTAssertGreaterThan(right.shutter.midX, size.width / 2, phone.name)
                XCTAssertLessThan(left.shutter.midX, size.width / 2, phone.name)
                XCTAssertTrue(right.edges[0].midX > right.edges[1].midX && right.edges[1].midX > right.edges[2].midX, phone.name)
                XCTAssertTrue(left.edges[0].midX < left.edges[1].midX && left.edges[1].midX < left.edges[2].midX, phone.name)
                for ((name, r), (_, m)) in zip(all(right), all(left)) where !["settings", "pro"].contains(name) {   // those two stay put: DesignKeysTests
                    XCTAssertEqual(m.minX, r == .zero || name == "picture" ? r.minX : size.width - r.maxX, accuracy: 0.001, "\(phone.name) \(name) mirrors")
                    XCTAssertEqual(m.minY, r.minY, accuracy: 0.001, "\(phone.name) \(name)")
                    XCTAssertEqual(m.size, r.size, "\(phone.name) \(name)")
                }
            }
        }
    }

    /// A tap on an edge lifts its sheet, or lowers it if it is up; lifting another swaps.
    func testATapLiftsLowersAndSwaps() {
        MainActor.assumeIsolated {
            XCTAssertEqual(StrataScreen.toggled(.film, lifted: nil), .film)
            XCTAssertNil(StrataScreen.toggled(.film, lifted: .film))
            XCTAssertEqual(StrataScreen.toggled(.light, lifted: .glass), .light)
        }
    }

    /// A drag that lifts: more than 30 pt up, more up than sideways.
    func testADragUpLifts() {
        MainActor.assumeIsolated {
            XCTAssertTrue(StrataScreen.liftsUp(CGSize(width: 5, height: -40)))
            XCTAssertFalse(StrataScreen.liftsUp(CGSize(width: 0, height: -25)))
            XCTAssertFalse(StrataScreen.liftsUp(CGSize(width: 60, height: -40)))   // mostly sideways
            XCTAssertFalse(StrataScreen.liftsUp(CGSize(width: 0, height: 40)))     // down
        }
    }

    /// A swipe across the film row: left for the next stock, right for the one before; short or upright swipes do nothing.
    func testASwipeAcrossTheFilmRowSteps() {
        MainActor.assumeIsolated {
            XCTAssertEqual(StrataScreen.filmSwipe(CGSize(width: -60, height: 5)), 1)
            XCTAssertEqual(StrataScreen.filmSwipe(CGSize(width: 60, height: -5)), -1)
            XCTAssertEqual(StrataScreen.filmSwipe(CGSize(width: 20, height: 0)), 0)
            XCTAssertEqual(StrataScreen.filmSwipe(CGSize(width: 50, height: 80)), 0)
        }
    }

    /// The Light sheet's ruler: exposure compensation in auto; in Pro the lit key of its four, else the shutter. Pro going off leaves
    /// no key behind.
    func testTheLightRulerFallsBackToEVWhenProGoesOff() {
        MainActor.assumeIsolated {
            let fixed = ControlsModel.proKeys(StrataScreen.lightKeys, apertureVaries: false)
            let variable = ControlsModel.proKeys(StrataScreen.lightKeys, apertureVaries: true)
            XCTAssertEqual(fixed, [.shutter, .iso, .whiteBalance, .focus])
            XCTAssertEqual(variable, [.shutter, .aperture, .iso, .whiteBalance, .focus])
            XCTAssertEqual(StrataScreen.ruled(pro: false, lit: .iso, keys: fixed), .bias)
            XCTAssertEqual(StrataScreen.ruled(pro: true, lit: .iso, keys: fixed), .key(.iso))
            XCTAssertEqual(StrataScreen.ruled(pro: true, lit: .focus, keys: fixed), .key(.focus))
            XCTAssertEqual(StrataScreen.ruled(pro: true, lit: .aperture, keys: fixed), .bias)   // a fixed lens: no key shows lit, the EV ruler
            XCTAssertEqual(StrataScreen.ruled(pro: true, lit: .aperture, keys: variable), .key(.aperture))   // a variable lens: its ruler
            XCTAssertEqual(StrataScreen.ruled(pro: false, lit: .aperture, keys: variable), .bias)
        }
    }

    /// Every Light key keeps 44 pt on every phone, both hands, with four keys or five (aperture on a variable lens). With Pro at the
    /// top, Auto alone shares the row, so five keys fit beside it even on a zoomed iPhone 18 Pro (375 pt).
    func testTheLightKeysFit() {
        for phone in PopLayoutTests.phones {
            for hand in [Hand.right, .left] {
                let panel = StrataLayout.resolve(size: phone.size, safe: phone.safe, hand: hand, lifted: .light).panel
                for count in [4, 5] {
                    let tag = "\(phone.name) \(hand) \(count)"
                    XCTAssertGreaterThanOrEqual(StrataLayout.lightKeyWidth(panel: panel, count: count), 44, tag)
                    XCTAssertGreaterThanOrEqual(StrataLayout.modeKeyWidth(keys: StrataLayout.modeKeysInRow(panel: panel, count: count) ? count : 0), 44, tag)
                }
                XCTAssertTrue(StrataLayout.modeKeysInRow(panel: panel, count: 4), phone.name)
                XCTAssertTrue(StrataLayout.modeKeysInRow(panel: panel, count: 5), phone.name)
            }
        }
        let narrow = StrataLayout.resolve(size: CGSize(width: 375, height: 812), safe: Insets(top: 50, bottom: 34), hand: .right, lifted: .light).panel
        XCTAssertTrue(StrataLayout.modeKeysInRow(panel: narrow, count: 5))
        XCTAssertGreaterThanOrEqual(StrataLayout.lightKeyWidth(panel: narrow, count: 5), 44)
        XCTAssertEqual(StrataLayout.modeKeyWidth(keys: 4), 52)
    }

    /// One touch on the film row loads at most one film: a swipe that starts on a neighbour is the swipe only.
    func testOneTouchOnTheFilmRowStepsOnce() {
        MainActor.assumeIsolated {
            let w: CGFloat = 384
            XCTAssertEqual(StrataScreen.filmTouch(CGSize(width: -60, height: 4), at: w - 30, width: w), 1)    // swipe left from "next"
            XCTAssertEqual(StrataScreen.filmTouch(CGSize(width: 60, height: 4), at: w - 30, width: w), -1)    // swipe right from "next": previous only
            XCTAssertEqual(StrataScreen.filmTouch(CGSize(width: 2, height: 2), at: w - 30, width: w), 1)      // tap on "next"
            XCTAssertEqual(StrataScreen.filmTouch(CGSize(width: 0, height: 0), at: 20, width: w), -1)         // tap on "previous"
            XCTAssertEqual(StrataScreen.filmTouch(CGSize(width: 0, height: 0), at: w / 2, width: w), 0)       // tap on the stock loaded
            XCTAssertEqual(StrataScreen.filmTouch(CGSize(width: 25, height: 0), at: w - 30, width: w), 0)     // too far for a tap, too short for a swipe
        }
    }

    /// One touch on an edge is a tap or a lift, never both.
    func testOneTouchOnAnEdgeIsATapOrALift() {
        MainActor.assumeIsolated {
            XCTAssertEqual(StrataScreen.edgeTouch(CGSize(width: 2, height: -3)), .tap)
            XCTAssertEqual(StrataScreen.edgeTouch(CGSize(width: 4, height: -60)), .lift)
            XCTAssertNil(StrataScreen.edgeTouch(CGSize(width: 0, height: -20)))
            XCTAssertNil(StrataScreen.edgeTouch(CGSize(width: 80, height: 0)))
        }
    }

    /// Six lenses (the most a phone has: front, 0.5, 1, 2, 4, 8) keep full-size keys on the narrowest phone.
    func testSixLensKeysFitTheNarrowestPhone() {
        for phone in PopLayoutTests.phones {
            let panel = StrataLayout.resolve(size: phone.size, safe: phone.safe, hand: .right, lifted: .glass).panel
            XCTAssertGreaterThanOrEqual(StrataLayout.lensKeyWidth(panel: panel, count: 6), 44, phone.name)
        }
    }

    /// The Light sheet's Auto key sits on the thumb's side: leading for the left hand, trailing for the right.
    func testAutoMirrorsForTheLeftHand() {
        XCTAssertTrue(StrataLayout.modeKeysLead(.left))
        XCTAssertFalse(StrataLayout.modeKeysLead(.right))
    }
}
