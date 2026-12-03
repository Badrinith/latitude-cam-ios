import XCTest
import CoreGraphics
@testable import LatitudeKit

final class EditorLayoutTests: XCTestCase {
    private func check(_ s: CameraLayoutTests.Screen, aspect: CGFloat) {
        let L = EditorLayout.resolve(size: s.size, safe: s.safe, fold: s.fold, cutouts: s.cutouts, pictureAspect: aspect)
        let tag = "\(s.name) aspect \(aspect)"
        let rects: [(String, CGRect)] = [("back", L.back), ("undo", L.undo), ("redo", L.redo), ("compare", L.compare), ("done", L.done),
                                         ("picture", L.picture), ("groups", L.groups), ("panel", L.panel), ("actions", L.actions)]
        let screen = CGRect(origin: .zero, size: s.size)
        let limit = s.size.height - s.safe.bottom
        for (n, r) in rects {
            XCTAssertTrue(screen.insetBy(dx: -0.01, dy: -0.01).contains(r), "\(tag): \(n) off screen")
            XCTAssertGreaterThanOrEqual(r.minX, s.safe.left - 0.01, "\(tag): \(n) left of the safe area")
            XCTAssertLessThanOrEqual(r.maxX, s.size.width - s.safe.right + 0.01, "\(tag): \(n) right of the safe area")
            XCTAssertGreaterThanOrEqual(r.minY, s.safe.top - 0.01, "\(tag): \(n) above the safe area")
            XCTAssertLessThanOrEqual(r.maxY, limit + 0.01, "\(tag): \(n) below the safe bottom")
            if s.homeBar { XCTAssertLessThanOrEqual(r.maxY, s.size.height - 34 + 0.01, "\(tag): \(n) in the home-bar strip") }
            for c in s.cutouts { XCTAssertFalse(r.intersects(c), "\(tag): \(n) under a cut-out") }
            if let f = s.fold { XCTAssertFalse(r.intersects(f), "\(tag): \(n) on the fold") }
        }
        for i in rects.indices { for j in rects.indices where j > i {
            XCTAssertFalse(rects[i].1.intersects(rects[j].1), "\(tag): \(rects[i].0) overlaps \(rects[j].0)")
        } }
        for (n, r) in rects.prefix(5) { XCTAssertGreaterThanOrEqual(r.width, 44, "\(tag): \(n) narrow"); XCTAssertGreaterThanOrEqual(r.height, 44, "\(tag): \(n) short") }
        XCTAssertGreaterThanOrEqual(L.groups.height, 44, tag); XCTAssertGreaterThanOrEqual(L.actions.height, 44, tag)
        XCTAssertEqual(L.picture.width / L.picture.height, aspect, accuracy: 0.01, "\(tag): picture shape")
        XCTAssertEqual(L.twoPanes, s.size.width > s.size.height, tag)
        // The minimums hold on every real screen; only a synthetic screen under 375 pt tall gets the fallback (panel keeps what is left).
        if s.size.height >= s.size.width || s.size.height >= 375 {
            XCTAssertGreaterThanOrEqual(L.panel.height, 132, "\(tag): panel")
            XCTAssertGreaterThanOrEqual(min(L.picture.width, L.picture.height), 200, "\(tag): picture short edge")
        } else {
            XCTAssertGreaterThanOrEqual(L.panel.height, 44, "\(tag): panel fallback")
        }
        if s.name == "Duo open 951x669" {
            XCTAssertLessThanOrEqual(L.picture.maxX, s.fold!.minX, tag)
            XCTAssertGreaterThanOrEqual(L.panel.minX, s.fold!.maxX, tag)
        }
    }

    func testEveryScreenAndPictureShape() {
        for s in CameraLayoutTests.screens { for a in [0.75 as CGFloat, 4.0 / 3.0 as CGFloat] { check(s, aspect: a) } }
    }
}
