import XCTest
import CoreGraphics
import LatitudeKit
@testable import Latitude2

final class PopLayoutTests: XCTestCase {
    /// The upright phones of CameraLayoutTests.screens, with their safe insets.
    static let phones: [(name: String, size: CGSize, safe: Insets)] = [
        ("small 375x667", CGSize(width: 375, height: 667), Insets(top: 20)),
        ("393x852", CGSize(width: 393, height: 852), Insets(top: 59, bottom: 34)),
        ("402x874", CGSize(width: 402, height: 874), Insets(top: 62, bottom: 34)),
        ("440x956", CGSize(width: 440, height: 956), Insets(top: 62, bottom: 34)),
        ("375x812 (a zoomed 402 pt phone)", CGSize(width: 375, height: 812), Insets(top: 50, bottom: 34)),
    ]

    private func all(_ l: PopLayout) -> [(String, CGRect)] {
        [("picture", l.picture), ("shutter", l.shutter), ("film", l.film), ("pro", l.pro), ("flap", l.flap), ("wheelLeft", l.wheelLeft),
         ("wheelRight", l.wheelRight), ("lens", l.lens), ("gallery", l.gallery), ("settings", l.settings), ("print", l.print)]
    }

    func testPopFitsEveryPhone() {
        for phone in Self.phones {
            let safeRect = CGRect(x: phone.safe.left, y: phone.safe.top, width: phone.size.width - phone.safe.left - phone.safe.right,
                                  height: phone.size.height - phone.safe.top - phone.safe.bottom)
            for open in [false, true] {
                let right = PopLayout.resolve(size: phone.size, safe: phone.safe, hand: .right, flapOpen: open)
                let left = PopLayout.resolve(size: phone.size, safe: phone.safe, hand: .left, flapOpen: open)
                for (hand, l) in [("right", right), ("left", left)] {
                    let tag = "\(phone.name) \(hand) flap \(open ? "open" : "shut")"
                    let p = l.picture
                    XCTAssertEqual(p.width / p.height, 3.0 / 4, accuracy: 0.001, tag)
                    XCTAssertGreaterThan(p.width, 180, tag)
                    let centre = CGRect(x: p.minX + p.width / 3, y: p.minY + p.height / 3, width: p.width / 3, height: p.height / 3)
                    var targets = [("shutter", l.shutter), ("film", l.film), ("pro", l.pro), ("flap", l.flap), ("lens", l.lens),
                                   ("gallery", l.gallery), ("settings", l.settings), ("print", l.print)]
                    if open { targets += [("wheelLeft", l.wheelLeft), ("wheelRight", l.wheelRight)] }
                    else { XCTAssertEqual(l.wheelLeft, .zero, tag); XCTAssertEqual(l.wheelRight, .zero, tag) }
                    XCTAssertTrue(safeRect.contains(p), "\(tag) picture")
                    for (name, r) in targets {
                        XCTAssertGreaterThanOrEqual(r.width, 44, "\(tag) \(name)")
                        XCTAssertGreaterThanOrEqual(r.height, 44, "\(tag) \(name)")
                        XCTAssertTrue(safeRect.contains(r), "\(tag) \(name) \(r) outside \(safeRect)")
                        XCTAssertFalse(r.intersects(centre), "\(tag) \(name) over the picture's centre")
                        if name != "print" { XCTAssertFalse(r.intersects(p), "\(tag) \(name) over the picture") }
                    }
                    for i in targets.indices { for j in targets.indices where j > i {
                        XCTAssertFalse(targets[i].1.intersects(targets[j].1), "\(tag) \(targets[i].0) overlaps \(targets[j].0)")
                    } }
                }
                for ((name, r), (_, m)) in zip(all(right), all(left)) where !["settings", "pro"].contains(name) {   // those two stay put: DesignKeysTests
                    XCTAssertEqual(m.minX, r.width == 0 ? 0 : phone.size.width - r.maxX, accuracy: 0.001, "\(phone.name) \(name) mirrors")
                    XCTAssertEqual(m.minY, r.minY, accuracy: 0.001, "\(phone.name) \(name)")
                    XCTAssertEqual(m.size, r.size, "\(phone.name) \(name)")
                }
            }
        }
    }

    /// The KEY wheel turns through the keys in the dial's order, aperture only on a lens whose aperture varies.
    func testTheKeyWheelOffersApertureOnlyWhereItVaries() {
        MainActor.assumeIsolated {
            XCTAssertEqual(ControlsModel.proKeys(PopScreen.proKeys, apertureVaries: true), [.shutter, .iso, .aperture, .focus, .whiteBalance])
            XCTAssertEqual(ControlsModel.proKeys(PopScreen.proKeys, apertureVaries: false), [.shutter, .iso, .focus, .whiteBalance])
        }
    }
}
