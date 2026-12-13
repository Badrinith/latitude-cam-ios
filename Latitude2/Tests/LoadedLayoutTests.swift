import XCTest
import CoreGraphics
import LatitudeKit
@testable import Latitude2

final class LoadedLayoutTests: XCTestCase {
    private func all(_ l: LoadedLayout) -> [(String, CGRect)] {
        [("picture", l.picture), ("memo", l.memo), ("counter", l.counter), ("lever", l.lever), ("shutter", l.shutter),
         ("edgeLine", l.edgeLine), ("ruler", l.ruler), ("lens", l.lens), ("gallery", l.gallery), ("settings", l.settings),
         ("proSwitch", l.proSwitch), ("reset", l.reset)]
    }

    func testLoadedFitsEveryPhone() {
        for phone in PopLayoutTests.phones {
            let safeRect = CGRect(x: phone.safe.left, y: phone.safe.top, width: phone.size.width - phone.safe.left - phone.safe.right,
                                  height: phone.size.height - phone.safe.top - phone.safe.bottom)
            let right = LoadedLayout.resolve(size: phone.size, safe: phone.safe, hand: .right)
            let left = LoadedLayout.resolve(size: phone.size, safe: phone.safe, hand: .left)
            for (hand, l) in [("right", right), ("left", left)] {
                let tag = "\(phone.name) \(hand)"
                let p = l.picture
                XCTAssertEqual(p.width / p.height, 3.0 / 4, accuracy: 0.001, tag)
                XCTAssertGreaterThan(p.width, 180, tag)
                XCTAssertTrue(safeRect.contains(p), "\(tag) picture")
                let centre = CGRect(x: p.minX + p.width / 3, y: p.minY + p.height / 3, width: p.width / 3, height: p.height / 3)
                let targets = [("memo", l.memo), ("counter", l.counter), ("lever", l.lever), ("shutter", l.shutter), ("edgeLine", l.edgeLine),
                               ("ruler", l.ruler), ("lens", l.lens), ("gallery", l.gallery), ("settings", l.settings), ("proSwitch", l.proSwitch),
                               ("reset", l.reset)]
                for (name, r) in targets {
                    XCTAssertGreaterThanOrEqual(r.width, 44, "\(tag) \(name)")
                    XCTAssertGreaterThanOrEqual(r.height, 44, "\(tag) \(name)")
                    XCTAssertTrue(safeRect.contains(r), "\(tag) \(name) \(r) outside \(safeRect)")
                    XCTAssertFalse(r.intersects(centre), "\(tag) \(name) over the picture's centre")
                    if name == "ruler" { XCTAssertTrue(p.contains(r), "\(tag) the ruler rises inside the picture") }
                    else { XCTAssertFalse(r.intersects(p), "\(tag) \(name) over the picture") }
                }
                for i in targets.indices { for j in targets.indices where j > i {
                    XCTAssertFalse(targets[i].1.intersects(targets[j].1), "\(tag) \(targets[i].0) overlaps \(targets[j].0)")
                } }
            }
            for ((name, r), (_, m)) in zip(all(right), all(left)) {
                XCTAssertEqual(m.minX, phone.size.width - r.maxX, accuracy: 0.001, "\(phone.name) \(name) mirrors")
                XCTAssertEqual(m.minY, r.minY, accuracy: 0.001, "\(phone.name) \(name)")
                XCTAssertEqual(m.size, r.size, "\(phone.name) \(name)")
            }
        }
    }
}
