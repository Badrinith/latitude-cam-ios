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
                        if !["header", "settings", "pro"].contains(name) {   // all the hand reaches for is in the bottom 260 pt; settings and Pro are every design's, at the top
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
                    // The lens is printed at the end of the settings line, after the readout.
                    XCTAssertEqual(l.lens.minY, l.readout.minY, tag)
                    XCTAssertFalse(l.lens.intersects(l.readout) || l.lens.intersects(l.pro), tag)
                }
                // The shutter is on the hand's side.
                XCTAssertGreaterThan(right.shutter.midX, phone.size.width / 2)
                XCTAssertLessThan(left.shutter.midX, phone.size.width / 2)
                for ((name, r), (_, m)) in zip(all(right), all(left)) where !["settings", "pro"].contains(name) {   // those two stay put: DesignKeysTests
                    XCTAssertEqual(m.minX, r == .zero ? 0 : phone.size.width - r.maxX, accuracy: 0.001, "\(phone.name) \(name) mirrors")
                    XCTAssertEqual(m.minY, r.minY, accuracy: 0.001, "\(phone.name) \(name)")
                    XCTAssertEqual(m.size, r.size, "\(phone.name) \(name)")
                }
            }
        }
    }

    func testProGoingOffTurnsAKeyRulerIntoTheEVRuler() {
        MainActor.assumeIsolated {
            XCTAssertEqual(SheetScreen.ruling(.key(.shutter), pro: false), .bias)
            XCTAssertEqual(SheetScreen.ruling(.key(.iso), pro: true), .key(.iso))
            XCTAssertNil(SheetScreen.ruling(.bias, pro: true))   // Pro's settings line prints no EV to rule
            XCTAssertEqual(SheetScreen.ruling(.bias, pro: false), .bias)
            XCTAssertNil(SheetScreen.ruling(nil, pro: false))
        }
    }

    /// Pro's settings line prints aperture after the shutter on a lens whose aperture varies, and not on a fixed one.
    func testTheSettingsLinePrintsApertureOnlyWhereItVaries() {
        MainActor.assumeIsolated {
            XCTAssertEqual(ControlsModel.proKeys(SheetScreen.proKeys, apertureVaries: true), [.shutter, .aperture, .iso, .whiteBalance, .focus])
            XCTAssertEqual(ControlsModel.proKeys(SheetScreen.proKeys, apertureVaries: false), [.shutter, .iso, .whiteBalance, .focus])
        }
    }

    /// The strip moves on only when the roll does, one frame: not for a roll being counted, a new roll or a jump.
    func testTheStripAdvancesOnlyOnTheNextFrame() {
        MainActor.assumeIsolated {
            XCTAssertTrue(SheetScreen.advances(from: 13, to: 14))
            XCTAssertTrue(SheetScreen.advances(from: 0, to: 1))
            XCTAssertFalse(SheetScreen.advances(from: 14, to: 16))   // a jump (two frames seen at once) is no single advance
            XCTAssertFalse(SheetScreen.advances(from: 0, to: 14))    // the roll counted at start
            XCTAssertFalse(SheetScreen.advances(from: 14, to: 0))    // a new roll
            XCTAssertFalse(SheetScreen.advances(from: nil, to: 1))
        }
    }

    func testAPullDownTheStripOpensTheGallery() {
        MainActor.assumeIsolated {
            XCTAssertTrue(SheetScreen.pullsToGallery(CGSize(width: 10, height: 80)))
            XCTAssertFalse(SheetScreen.pullsToGallery(CGSize(width: 0, height: 50)))
            XCTAssertFalse(SheetScreen.pullsToGallery(CGSize(width: 100, height: 70)))   // mostly sideways
            XCTAssertFalse(SheetScreen.pullsToGallery(CGSize(width: 0, height: -80)))
        }
    }
}
