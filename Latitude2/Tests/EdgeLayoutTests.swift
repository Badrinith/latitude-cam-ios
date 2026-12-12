import XCTest
import CoreGraphics
import LatitudeKit
@testable import Latitude2

final class EdgeLayoutTests: XCTestCase {
    private func all(_ l: EdgeLayout) -> [(String, CGRect)] {
        [("picture", l.picture), ("island", l.island), ("filmShoulder", l.filmShoulder), ("framesShoulder", l.framesShoulder),
         ("needle", l.needle), ("shutter", l.shutter), ("lens", l.lens), ("menu", l.menu), ("reading", l.reading)]
    }

    func testEdgeFitsEveryPhone() {
        for phone in PopLayoutTests.phones {
            let size = phone.size
            let safeRect = CGRect(x: phone.safe.left, y: phone.safe.top, width: size.width - phone.safe.left - phone.safe.right,
                                  height: size.height - phone.safe.top - phone.safe.bottom)
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            for open in [false, true] {
                let right = EdgeLayout.resolve(size: size, safe: phone.safe, hand: .right, open: open)
                let left = EdgeLayout.resolve(size: size, safe: phone.safe, hand: .left, open: open)
                for (hand, l) in [("right", right), ("left", left)] {
                    let tag = "\(phone.name) \(hand) \(open ? "open" : "shut")"
                    XCTAssertEqual(l.picture, CGRect(origin: .zero, size: size), tag)   // full bleed
                    // The island: centred, from the top of the safe area up, at least the cutout's size, over it where there is one.
                    XCTAssertEqual(l.island.midX, size.width / 2, accuracy: 0.001, tag)
                    XCTAssertLessThanOrEqual(l.island.minY, phone.safe.top, tag)
                    XCTAssertGreaterThanOrEqual(l.island.minY, 8, tag)
                    XCTAssertGreaterThanOrEqual(l.island.width, 126, tag)
                    XCTAssertGreaterThanOrEqual(l.island.height, 44, tag)
                    if phone.safe.top > 50 {
                        let cutout = CGRect(x: size.width / 2 - 63, y: phone.safe.top - 48, width: 126, height: 37)
                        XCTAssertTrue(l.island.contains(cutout), "\(tag) island \(l.island) misses the cutout \(cutout)")
                    }
                    // The shoulders: either side of it, a full touch tall, the whole inside the screen's margins.
                    for s in [l.filmShoulder, l.framesShoulder] {
                        XCTAssertGreaterThanOrEqual(s.height, 44, tag)
                        XCTAssertGreaterThanOrEqual(s.width, 44, tag)
                        XCTAssertEqual(s.minY, l.island.minY, tag)
                        XCTAssertGreaterThanOrEqual(s.minX, EdgeLayout.margin, tag)
                        XCTAssertLessThanOrEqual(s.maxX, size.width - EdgeLayout.margin, tag)
                    }
                    for s in [l.filmShoulder, l.framesShoulder] { XCTAssertTrue(s.maxX == l.island.minX || s.minX == l.island.maxX, tag) }
                    XCTAssertNotEqual(l.filmShoulder.midX < size.width / 2, l.framesShoulder.midX < size.width / 2, tag)
                    // Opened, the reading may lie over the top of the picture, never its centre.
                    if open {
                        XCTAssertGreaterThanOrEqual(l.reading.height, 120, tag)
                        XCTAssertTrue(l.reading.contains(l.island), tag)
                        XCTAssertLessThan(l.reading.maxY, centre.y - 40, tag)
                        XCTAssertGreaterThanOrEqual(l.reading.minX, phone.safe.left, tag)
                        XCTAssertLessThanOrEqual(l.reading.maxX, size.width - phone.safe.right, tag)
                    } else {
                        XCTAssertEqual(l.reading, .zero, tag)
                    }
                    // Every touch target: a full touch, inside the safe area, off the centre and off the top 60 pt.
                    for (name, r) in [("shutter", l.shutter), ("lens", l.lens), ("menu", l.menu)] {
                        XCTAssertGreaterThanOrEqual(r.width, 44, "\(tag) \(name)")
                        XCTAssertGreaterThanOrEqual(r.height, 44, "\(tag) \(name)")
                        XCTAssertTrue(safeRect.contains(r), "\(tag) \(name) \(r) outside \(safeRect)")
                        XCTAssertFalse(r.contains(centre), "\(tag) \(name) over the picture's centre")
                        XCTAssertGreaterThanOrEqual(r.minY, 60, "\(tag) \(name) under the island")
                    }
                    XCTAssertGreaterThanOrEqual(l.menu.height, 4 * 44, tag)   // four rows: roll, gallery, settings, Pro
                    XCTAssertFalse(l.lens.intersects(l.shutter), tag)
                    // The needle (a meter, not a touch target): a thin strip on the right edge, beside the Camera Control, about 62% down.
                    XCTAssertGreaterThanOrEqual(l.needle.minY, 60, tag)
                    XCTAssertEqual(l.needle.midY, size.height * 0.62, accuracy: 1, tag)
                    XCTAssertLessThanOrEqual(l.needle.width, 12, tag)
                }
                // The Camera Control is on the right whatever the hand: the needle stays there. The island keeps film left, frames right.
                // Only the shutter and the lens at the foot mirror.
                XCTAssertEqual(right.needle.maxX, size.width - phone.safe.right, phone.name)
                XCTAssertEqual(left.needle.maxX, size.width - phone.safe.right, phone.name)
                XCTAssertLessThan(left.filmShoulder.midX, left.framesShoulder.midX, phone.name)
                for ((name, r), (_, m)) in zip(all(right), all(left)) {
                    let mirrors = name == "shutter" || name == "lens"
                    XCTAssertEqual(m.minX, mirrors ? size.width - r.maxX : r.minX, accuracy: 0.001, "\(phone.name) \(name)")
                    XCTAssertEqual(m.minY, r.minY, accuracy: 0.001, "\(phone.name) \(name)")
                    XCTAssertEqual(m.size, r.size, "\(phone.name) \(name)")
                }
            }
        }
    }

    func testTheIslandCyclesKeysOnlyInPro() {
        MainActor.assumeIsolated {
            XCTAssertEqual(EdgeScreen.next(.bias, pro: false), .bias)   // auto: exposure compensation only
            XCTAssertEqual(EdgeScreen.next(.bias, pro: true), .key(.shutter))
            XCTAssertEqual(EdgeScreen.next(.key(.shutter), pro: true), .key(.iso))
            XCTAssertEqual(EdgeScreen.next(.key(.iso), pro: true), .key(.focus))
            XCTAssertEqual(EdgeScreen.next(.key(.focus), pro: true), .key(.whiteBalance))
            XCTAssertEqual(EdgeScreen.next(.key(.whiteBalance), pro: true), .bias)
            XCTAssertEqual(EdgeScreen.next(.key(.aperture), pro: true), .bias)
        }
    }

    func testProGoingOffLeavesNoStaleKey() {
        MainActor.assumeIsolated {
            XCTAssertEqual(EdgeScreen.keyed(.key(.iso), pro: false), .bias)
            XCTAssertEqual(EdgeScreen.keyed(.key(.iso), pro: true), .key(.iso))
            XCTAssertEqual(EdgeScreen.keyed(.bias, pro: true), .bias)
        }
    }

    func testAPullDownOpensTheMenuAndADragAcrossSetsAStopEvery20pt() {
        MainActor.assumeIsolated {
            XCTAssertTrue(EdgeScreen.pullsMenu(CGSize(width: 10, height: 60)))
            XCTAssertFalse(EdgeScreen.pullsMenu(CGSize(width: 0, height: 40)))
            XCTAssertFalse(EdgeScreen.pullsMenu(CGSize(width: 90, height: 60)))   // mostly sideways
            XCTAssertFalse(EdgeScreen.pullsMenu(CGSize(width: 0, height: -80)))
            XCTAssertEqual(EdgeScreen.stops(across: 19), 0)
            XCTAssertEqual(EdgeScreen.stops(across: 41), 2)
            XCTAssertEqual(EdgeScreen.stops(across: -20), -1)
        }
    }

    /// A drag measured in a space that does not move with the island: one stop each 20 pt, the direction of the finger.
    func testADragSetsOneStepPer20ptInItsOwnDirection() {
        MainActor.assumeIsolated {
            XCTAssertEqual(EdgeScreen.steps(across: 0, moved: 0).step, 0)
            XCTAssertEqual(EdgeScreen.steps(across: -25, moved: 0).step, -1)    // 25 pt left from closed: darker, once
            XCTAssertEqual(EdgeScreen.steps(across: -25, moved: -1).step, 0)    // held there: nothing more
            XCTAssertEqual(EdgeScreen.steps(across: 25, moved: 0).step, 1)
            XCTAssertEqual(EdgeScreen.steps(across: 61, moved: 1).step, 2)
            XCTAssertEqual(EdgeScreen.steps(across: 61, moved: 1).moved, 3)
            XCTAssertEqual(EdgeScreen.steps(across: 5, moved: 2).step, -2)      // back to the start
        }
    }

    /// While exposure is automatic the needle reads the bias (the camera's offset settles near 0 whatever it is); with shutter or ISO
    /// set it reads the meter's offset.
    func testTheNeedleReadsTheBiasUntilExposureIsSet() {
        MainActor.assumeIsolated {
            let auto = EdgeScreen.needle(pro: false, exposureAuto: false, bias: 1, meter: 0.1, ev: "EV 0")
            XCTAssertEqual(auto.stops, 1); XCTAssertEqual(auto.label, "+1")
            let proAuto = EdgeScreen.needle(pro: true, exposureAuto: true, bias: 1, meter: 0, ev: "EV 0")
            XCTAssertEqual(proAuto.stops, 1); XCTAssertEqual(proAuto.label, "+1")
            let set = EdgeScreen.needle(pro: true, exposureAuto: false, bias: 1, meter: -2.0 / 3, ev: "EV \u{2212}⅔")
            XCTAssertEqual(set.stops, -2.0 / 3, accuracy: 0.001); XCTAssertEqual(set.label, "\u{2212}⅔")
            XCTAssertEqual(EdgeScreen.needle(pro: true, exposureAuto: false, bias: 0, meter: nil, ev: "EV —").stops, 0)
        }
    }
}
