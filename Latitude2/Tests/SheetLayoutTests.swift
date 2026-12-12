import XCTest
import CoreGraphics
import LatitudeKit
@testable import Latitude2

final class SheetLayoutTests: XCTestCase {
    private func all(_ l: SheetLayout) -> [(String, CGRect)] {
        [("picture", l.picture), ("header", l.header), ("settings", l.settings), ("readout", l.readout), ("pro", l.pro), ("lens", l.lens),
         ("gallery", l.gallery), ("strip", l.strip), ("shutter", l.shutter), ("ruler", l.ruler), ("auto", l.auto)]
            + l.frames.enumerated().map { ("frame \($0.offset)", $0.element) }
    }

    func testSheetFitsEveryPhone() {
        for phone in PopLayoutTests.phones {
            let safeRect = CGRect(x: phone.safe.left, y: phone.safe.top, width: phone.size.width - phone.safe.left - phone.safe.right,
                                  height: phone.size.height - phone.safe.top - phone.safe.bottom)
            let reach = phone.size.height - phone.safe.bottom - 260
            for open in [false, true] {
                let right = SheetLayout.resolve(size: phone.size, safe: phone.safe, hand: .right, rulerOpen: open)
                let left = SheetLayout.resolve(size: phone.size, safe: phone.safe, hand: .left, rulerOpen: open)
                for (hand, l) in [("right", right), ("left", left)] {
                    let tag = "\(phone.name) \(hand) ruler \(open ? "open" : "shut")"
                    let p = l.picture
                    XCTAssertEqual(p.width, p.height * 2 / 3, accuracy: 0.5, tag)
                    XCTAssertGreaterThan(p.width, 200, tag)
                    XCTAssertTrue(safeRect.contains(p), "\(tag) picture")
                    XCTAssertLessThanOrEqual(p.maxY, l.strip.minY, tag)
                    XCTAssertLessThanOrEqual(p.maxY, l.readout.minY, tag)
                    let centre = CGPoint(x: p.midX, y: p.midY)
                    var controls = [("header", l.header), ("settings", l.settings), ("readout", l.readout), ("pro", l.pro), ("lens", l.lens),
                                    ("gallery", l.gallery), ("strip", l.strip), ("shutter", l.shutter)]
                        + l.frames.enumerated().map { ("frame \($0.offset)", $0.element) }
                    if open { controls += [("ruler", l.ruler), ("auto", l.auto)] }
                    else { XCTAssertEqual(l.ruler, .zero, tag); XCTAssertEqual(l.auto, .zero, tag) }
                    for (name, r) in controls {
                        XCTAssertGreaterThanOrEqual(r.width, 44, "\(tag) \(name)")
                        XCTAssertGreaterThanOrEqual(r.height, 44, "\(tag) \(name)")
                        XCTAssertTrue(safeRect.contains(r), "\(tag) \(name) \(r) outside \(safeRect)")
                        XCTAssertFalse(r.contains(centre), "\(tag) \(name) over the picture's centre")
                        if name != "header" && name != "settings" {   // all the hand reaches for is in the bottom 260 pt
                            XCTAssertGreaterThanOrEqual(r.minY, reach, "\(tag) \(name) out of reach")
                        }
                    }
                    // The shutter is the empty frame in the strip; open, it shrinks beside the ruler, which never covers it.
                    XCTAssertTrue(l.strip.contains(l.shutter), tag)
                    for f in l.frames { XCTAssertTrue(l.strip.contains(f), tag); XCTAssertFalse(f.intersects(l.shutter), tag) }
                    if open {
                        XCTAssertFalse(l.ruler.intersects(l.shutter), tag)
                        XCTAssertFalse(l.auto.intersects(l.shutter), tag)
                        XCTAssertLessThan(l.shutter.width, l.frames[0].width + 1, tag)
                    }
                    XCTAssertFalse(l.readout.intersects(l.pro), tag)
                    XCTAssertFalse(l.lens.intersects(l.gallery), tag)
                }
                // The shutter is on the hand's side.
                XCTAssertGreaterThan(right.shutter.midX, phone.size.width / 2)
                XCTAssertLessThan(left.shutter.midX, phone.size.width / 2)
                for ((name, r), (_, m)) in zip(all(right), all(left)) {
                    XCTAssertEqual(m.minX, r == .zero ? 0 : phone.size.width - r.maxX, accuracy: 0.001, "\(phone.name) \(name) mirrors")
                    XCTAssertEqual(m.minY, r.minY, accuracy: 0.001, "\(phone.name) \(name)")
                    XCTAssertEqual(m.size, r.size, "\(phone.name) \(name)")
                }
            }
        }
    }
}
