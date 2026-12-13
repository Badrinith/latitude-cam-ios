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
        // Every round key is the camera's 52 pt tool size, Save too at its narrowest (it then shows its check alone).
        for (n, r) in rects.prefix(5) { XCTAssertGreaterThanOrEqual(r.width, 52, "\(tag): \(n) narrow"); XCTAssertGreaterThanOrEqual(r.height, 52, "\(tag): \(n) short") }
        XCTAssertEqual(L.actions.width, 4 * 52 + 3 * 8, accuracy: 0.01, "\(tag): action keys")
        XCTAssertEqual(L.done.minY, L.actions.minY, "\(tag): Save sits in the bottom row")
        XCTAssertGreaterThanOrEqual(L.groups.height, 44, tag); XCTAssertGreaterThanOrEqual(L.actions.height, 52, tag)
        XCTAssertEqual(L.picture.width / L.picture.height, aspect, accuracy: 0.01, "\(tag): picture shape")
        XCTAssertEqual(L.twoPanes, s.size.width > s.size.height, tag)
        // The minimums hold on every screen but the synthetic 640x300, which gets the fallback (the panel keeps what is left).
        if s.name != "wide 640x300, tall picture" {
            XCTAssertGreaterThanOrEqual(L.panel.height, 132, "\(tag): panel")
            XCTAssertGreaterThanOrEqual(min(L.picture.width, L.picture.height), 200, "\(tag): picture short edge")
        } else {
            XCTAssertGreaterThanOrEqual(L.panel.height, 84, "\(tag): panel fallback")   // 16 pt went to the 52 pt key and bottom rows
            XCTAssertGreaterThanOrEqual(min(L.picture.width, L.picture.height), 180, "\(tag): picture fallback")
        }
        if !L.twoPanes { XCTAssertGreaterThanOrEqual(L.done.maxY, limit - 8 - 0.01, "\(tag): column leaves height unused") }
        if s.name == "Duo open 951x669" {
            XCTAssertLessThanOrEqual(L.picture.maxX, s.fold!.minX, tag)
            XCTAssertGreaterThanOrEqual(L.panel.minX, s.fold!.maxX, tag)
        }
    }

    func testEveryScreenAndPictureShape() {
        for s in CameraLayoutTests.screens { for a in [0.75 as CGFloat, 4.0 / 3.0 as CGFloat] { check(s, aspect: a) } }
    }

    func testPanelIsIdealWhereItFitsAndGivesWayOnASmallPhone() {
        let big = CameraLayoutTests.screens.first { $0.name == "402x874" }!
        XCTAssertEqual(EditorLayout.resolve(size: big.size, safe: big.safe, pictureAspect: 0.75).panel.height, 300)
        let small = CameraLayoutTests.screens.first { $0.name == "small 375x667" }!
        let L = EditorLayout.resolve(size: small.size, safe: small.safe, pictureAspect: 0.75)
        XCTAssertLessThan(L.panel.height, 300)
        XCTAssertEqual(L.picture.width, 201, accuracy: 1.5)   // the panel takes all but what the picture's short edge needs
    }

    func testCloseLeftTheRestRightAndSaveAtTheFoot() {
        let s = CameraLayoutTests.screens.first { $0.name == "402x874" }!
        let L = EditorLayout.resolve(size: s.size, safe: s.safe, pictureAspect: 4.0 / 3.0)
        XCTAssertEqual(L.back.minX, 12, accuracy: 0.5); XCTAssertEqual(L.compare.maxX, s.size.width - 12, accuracy: 0.5)
        XCTAssertEqual(L.redo.minX - L.undo.minX, 60, accuracy: 0.01); XCTAssertEqual(L.compare.minX - L.redo.minX, 60, accuracy: 0.01)
        XCTAssertEqual(L.done.maxX, s.size.width - 12, accuracy: 0.5); XCTAssertGreaterThan(L.done.minY, L.panel.maxY)
        XCTAssertGreaterThanOrEqual(L.picture.width, s.size.width - 16)   // all but edge to edge: the panel keeps its 300 pt
    }

    func testNonsenseInputReturns() {
        let big = CGRect(x: -1, y: -1, width: 10_000, height: 10_000)
        let cases: [(CGSize, Insets, [CGRect])] = [
            (.zero, Insets(), []),
            (CGSize(width: CGFloat.nan, height: 800), Insets(), []),
            (CGSize(width: 400, height: 800), Insets(), [big]),
            (CGSize(width: 800, height: 400), Insets(top: .nan), [CGRect(x: 0, y: 0, width: CGFloat.infinity, height: CGFloat.infinity)]),
        ]
        for (size, safe, cuts) in cases { for a in [0.75 as CGFloat, 0, .nan] {
            _ = EditorLayout.resolve(size: size, safe: safe, cutouts: cuts, pictureAspect: a)
        } }
    }
}
