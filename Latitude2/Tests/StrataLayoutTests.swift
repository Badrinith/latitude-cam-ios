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
                    var controls = [("shutter", l.shutter), ("gallery", l.gallery), ("settings", l.settings)]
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
                for ((name, r), (_, m)) in zip(all(right), all(left)) {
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
            XCTAssertEqual(StrataScreen.ruled(pro: false, lit: .iso), .bias)
            XCTAssertEqual(StrataScreen.ruled(pro: true, lit: .iso), .key(.iso))
            XCTAssertEqual(StrataScreen.ruled(pro: true, lit: .focus), .key(.focus))
            XCTAssertEqual(StrataScreen.ruled(pro: true, lit: .aperture), .key(.shutter))
        }
    }
}
