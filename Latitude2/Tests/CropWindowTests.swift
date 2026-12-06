import XCTest
import LatitudeKit
@testable import Latitude2

final class CropWindowTests: XCTestCase {
    private let unit = CGRect(x: 0, y: 0, width: 1, height: 1)

    func testMovingKeepsTheWindowInside() {
        let r = CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.4)
        XCTAssertEqual(CropWindowMath.moved(r, by: CGSize(width: 1, height: 1), in: unit), CGRect(x: 0.6, y: 0.6, width: 0.4, height: 0.4))
        XCTAssertEqual(CropWindowMath.moved(r, by: CGSize(width: -1, height: 0.1), in: unit), CGRect(x: 0, y: 0.4, width: 0.4, height: 0.4))
    }

    func testResizingKeepsTheRatio() {
        let box = CGSize(width: 3000, height: 4000)                     // portrait: a 4:5 window is 4 wide, 5 tall
        let r = CropGeometry.centredRect(aspect: .fourFive, turned: false, transformedSize: box)
        let ratio = Double(r.width / r.height)
        func pixels(_ q: CGRect) -> Double { Double(q.width * box.width / (q.height * box.height)) }
        XCTAssertEqual(pixels(r), 0.8, accuracy: 1e-9)
        for corner in 0..<4 {
            for d in [CGSize(width: -0.3, height: 0.1), CGSize(width: 0.2, height: 0.2), CGSize(width: 0.05, height: -0.4)] {
                let q = CropWindowMath.resized(r, corner: corner, by: d, ratio: ratio, minimum: 0.05)
                XCTAssertEqual(pixels(q), 0.8, accuracy: 1e-9, "corner \(corner) by \(d)")
                XCTAssertTrue(unit.insetBy(dx: -1e-9, dy: -1e-9).contains(q), "corner \(corner) by \(d): \(q)")
            }
            // Dragged far past the opposite corner: never below the minimum.
            let tiny = CropWindowMath.resized(r, corner: corner, by: CGSize(width: corner == 0 || corner == 3 ? 5 : -5, height: corner < 2 ? 5 : -5),
                                              ratio: ratio, minimum: 0.05)
            XCTAssertGreaterThanOrEqual(min(tiny.width, tiny.height), 0.05 - 1e-12)
            XCTAssertEqual(pixels(tiny), 0.8, accuracy: 1e-9)
        }
        // The opposite corner stays put.
        let q = CropWindowMath.resized(r, corner: 2, by: CGSize(width: -0.1, height: -0.1), ratio: ratio, minimum: 0.05)
        XCTAssertEqual(q.minX, r.minX, accuracy: 1e-12); XCTAssertEqual(q.minY, r.minY, accuracy: 1e-12)
    }

    func testRefitFollowsAQuarterTurn() {
        let full = CGSize(width: 4000, height: 3000)
        var c = Crop(); c.rect = CGRect(x: 0, y: 0, width: 0.5, height: 0.5)       // the top-left quarter
        var turned = c; turned.quarterTurns = 1
        let r = CropWindowMath.refit(turned, from: c, fullSize: full)
        // Turned clockwise, the top-left quarter becomes the top-right one.
        XCTAssertEqual(r.minX, 0.5, accuracy: 1e-9); XCTAssertEqual(r.minY, 0, accuracy: 1e-9)
        XCTAssertEqual(r.width, 0.5, accuracy: 1e-9); XCTAssertEqual(r.height, 0.5, accuracy: 1e-9)
    }

    func testKeptStopsWhereTheWindowStillFits() {
        let full = CGSize(width: 4000, height: 3000)
        var c = Crop(); c.straighten = 10
        c.rect = CropGeometry.clampedRect(c, fullSize: full)
        let far = CropWindowMath.moved(c.rect, by: CGSize(width: 1, height: 1), in: unit)
        let kept = CropWindowMath.kept(far, from: c.rect, crop: c, fullSize: full)
        XCTAssertEqual(kept.size.width, c.rect.width, accuracy: 1e-9)       // moved, not shrunk
        var k = c; k.rect = kept
        let back = CropGeometry.clampedRect(k, fullSize: full)          // inside the source, to kept's 1e-9
        XCTAssertEqual(back.minX, kept.minX, accuracy: 1e-9); XCTAssertEqual(back.minY, kept.minY, accuracy: 1e-9)
        XCTAssertEqual(back.width, kept.width, accuracy: 1e-9); XCTAssertEqual(back.height, kept.height, accuracy: 1e-9)
    }

    func testAccessibilityValue() {
        var c = Crop(); c.aspect = .fourFive; c.rect = CGRect(x: 0.1, y: 0, width: 0.8, height: 1)
        XCTAssertEqual(CropWindowMath.accessibilityValue(c), "4:5, 80% of the picture")
    }
}

extension CropWindowTests {
    /// A window a hair off what `clampedRect` returns still counts as inside: a drag is not thrown back for rounding.
    func testKeptToleratesRounding() {
        let full = CGSize(width: 4000, height: 3000)
        var c = Crop(); c.straighten = 10
        c.rect = CropGeometry.clampedRect(c, fullSize: full)
        let hair = c.rect.offsetBy(dx: 1e-12, dy: 0)
        XCTAssertEqual(CropWindowMath.kept(hair, from: c.rect, crop: c, fullSize: full), hair)
    }
}
