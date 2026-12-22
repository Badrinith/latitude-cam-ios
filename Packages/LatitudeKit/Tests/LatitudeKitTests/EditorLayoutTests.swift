import XCTest
import CoreGraphics
@testable import LatitudeKit

final class EditorLayoutTests: XCTestCase {
    struct Screen { let name: String, size: CGSize, safe: Insets, fold: CGRect?, cutouts: [CGRect], homeBar: Bool; var pictureIsWide: Bool? = nil }
    static let screens: [Screen] = [
        .init(name: "small 375x667", size: .init(width: 375, height: 667), safe: .init(top: 20), fold: nil, cutouts: [], homeBar: false),
        .init(name: "393x852", size: .init(width: 393, height: 852), safe: .init(top: 59, bottom: 34), fold: nil, cutouts: [], homeBar: true),
        .init(name: "402x874", size: .init(width: 402, height: 874), safe: .init(top: 62, bottom: 34), fold: nil, cutouts: [], homeBar: true),
        .init(name: "440x956", size: .init(width: 440, height: 956), safe: .init(top: 62, bottom: 34), fold: nil, cutouts: [], homeBar: true),
        // From the owner's Duo, read from its console log.
        .init(name: "Duo folded 457x951", size: .init(width: 457, height: 951), safe: .init(bottom: 34, right: 84), fold: nil,
              cutouts: [CGRect(x: 390.67, y: 29.33, width: 37, height: 37), CGRect(x: 373, y: 0, width: 84, height: 195.67)], homeBar: true),
        .init(name: "Duo open 951x669", size: .init(width: 951, height: 669), safe: .init(bottom: 34, right: 84),
              fold: CGRect(x: 455.5, y: 0, width: 40, height: 669), cutouts: [CGRect(x: 867, y: 0, width: 84, height: 124)], homeBar: true),
        .init(name: "phone sideways 874x402", size: .init(width: 874, height: 402), safe: .init(left: 62, bottom: 21, right: 62), fold: nil, cutouts: [], homeBar: true),
        .init(name: "small sideways 667x375", size: .init(width: 667, height: 375), safe: .init(), fold: nil, cutouts: [], homeBar: false),
        .init(name: "sideways 844x390", size: .init(width: 844, height: 390), safe: .init(left: 47, bottom: 21, right: 47), fold: nil, cutouts: [], homeBar: true),
        .init(name: "sideways 852x393", size: .init(width: 852, height: 393), safe: .init(left: 59, bottom: 21, right: 59), fold: nil, cutouts: [], homeBar: true),
        .init(name: "sideways 932x430", size: .init(width: 932, height: 430), safe: .init(left: 59, bottom: 21, right: 59), fold: nil, cutouts: [], homeBar: true),
        // The owner's Duo, folded, as the phone itself reported on 2026-11-29 (the simulator says 466 wide).
        .init(name: "Duo folded, real 461x678", size: .init(width: 461, height: 678), safe: .init(bottom: 34, right: 84), fold: nil,
              cutouts: [CGRect(x: 394.67, y: 29.33, width: 37, height: 37), CGRect(x: 377, y: 0, width: 84, height: 195.67)], homeBar: true),
        // The owner's Duo, unfolded and held upright-shaped, as the phone reported on 2026-11-29.
        .init(name: "Duo unfolded upright 669x951", size: .init(width: 669, height: 951), safe: .init(top: 82, bottom: 34), fold: nil,
              cutouts: [CGRect(x: 525, y: 0, width: 144, height: 82)], homeBar: true),
        // Other states the owner's Duo reported while being turned unfolded (2026-11-29); some may be passing states.
        .init(name: "Duo unfolded turned 951x669 top inset", size: .init(width: 951, height: 669), safe: .init(top: 82, bottom: 34), fold: nil,
              cutouts: [CGRect(x: 807, y: 0, width: 144, height: 82)], homeBar: true),
        .init(name: "Duo unfolded 951x669 wide cut-out", size: .init(width: 951, height: 669), safe: .init(bottom: 34, right: 84), fold: nil,
              cutouts: [CGRect(x: 807, y: 0, width: 144, height: 82)], homeBar: true),
        .init(name: "Duo unfolded upright 669x951 corner cut-out", size: .init(width: 669, height: 951), safe: .init(top: 82, bottom: 34), fold: nil,
              cutouts: [CGRect(x: 585, y: 0, width: 84, height: 124)], homeBar: true),
        // A picture too small for the reading (225 wide, under 2.2 readings), so the reading stays off it and the meter has no 120 pt.
        .init(name: "wide 640x300, tall picture", size: .init(width: 640, height: 300), safe: .init(bottom: 21), fold: nil, cutouts: [], homeBar: true,
              pictureIsWide: false),
    ]

    private func check(_ s: Screen, aspect: CGFloat, hand: Hand) {
        let L = EditorLayout.resolve(size: s.size, safe: s.safe, fold: s.fold, cutouts: s.cutouts, pictureAspect: aspect, hand: hand)
        let tag = "\(s.name) aspect \(aspect) \(hand)"
        let rects: [(String, CGRect)] = [("done", L.done),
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
        let side = 44.0
        XCTAssertGreaterThanOrEqual(L.done.width, 44, "\(tag): Save")
        XCTAssertEqual(L.actions.width, 5 * side + 4 * 6, accuracy: 0.01, "\(tag): action keys")
        XCTAssertEqual(L.done.minY, L.actions.minY, "\(tag): Save sits in the bottom row")
        XCTAssertGreaterThanOrEqual(L.groups.height, 44, tag); XCTAssertGreaterThanOrEqual(L.actions.height, 44, tag)
        XCTAssertEqual(L.picture.width / L.picture.height, aspect, accuracy: 0.01, "\(tag): picture shape")
        XCTAssertEqual(L.twoPanes, s.size.width > s.size.height, tag)
        // The minimums hold on every screen but the synthetic 640x300, which gets the fallback (the panel keeps what is left).
        if s.name != "wide 640x300, tall picture" {
            XCTAssertGreaterThanOrEqual(L.panel.height, 132, "\(tag): panel")
            XCTAssertGreaterThanOrEqual(min(L.picture.width, L.picture.height), 200, "\(tag): picture short edge")
        } else {
            XCTAssertGreaterThanOrEqual(L.panel.height, 84, "\(tag): panel fallback")
            XCTAssertGreaterThanOrEqual(min(L.picture.width, L.picture.height), 180, "\(tag): picture fallback")
        }
        if !L.twoPanes { XCTAssertGreaterThanOrEqual(L.done.maxY, limit - 8 - 0.01, "\(tag): column leaves height unused") }
        if s.name == "Duo open 951x669", hand == .right {
            XCTAssertLessThanOrEqual(L.picture.maxX, s.fold!.minX, tag)
            XCTAssertGreaterThanOrEqual(L.panel.minX, s.fold!.maxX, tag)
        }
    }

    func testEveryScreenAndPictureShape() {
        for s in Self.screens { for a in [0.75 as CGFloat, 4.0 / 3.0 as CGFloat] { for hand in [Hand.right, .left] { check(s, aspect: a, hand: hand) } } }
    }

    func testPanelIsIdealWhereItFitsAndGivesWayOnASmallPhone() {
        let big = Self.screens.first { $0.name == "402x874" }!
        XCTAssertEqual(EditorLayout.resolve(size: big.size, safe: big.safe, pictureAspect: 0.75).panel.height, 300)
        let low = EditorLayout.resolve(size: big.size, safe: big.safe, pictureAspect: 0.75, panelHeight: 200)
        XCTAssertEqual(low.panel.height, 200); XCTAssertGreaterThan(low.picture.height, 400)      // a low panel gives its height to the picture
        let small = Self.screens.first { $0.name == "small 375x667" }!
        let L = EditorLayout.resolve(size: small.size, safe: small.safe, pictureAspect: 0.75)
        XCTAssertLessThan(L.panel.height, 300)
        XCTAssertEqual(L.picture.width, 201, accuracy: 1.5)   // the panel takes all but what the picture's short edge needs
    }

    /// One column with one pair of edges: the panel, the tabs and the row of keys line up, under the thumb, and change sides with the hand.
    func testTheControlsAreOneAlignedColumnAtTheHand() {
        for s in Self.screens { for hand in [Hand.right, .left] {
            let L = EditorLayout.resolve(size: s.size, safe: s.safe, fold: s.fold, cutouts: s.cutouts, pictureAspect: 4.0 / 3.0, hand: hand), tag = "\(s.name) \(hand)"
            XCTAssertEqual(L.groups.minX, L.panel.minX, accuracy: 0.01, tag); XCTAssertEqual(L.groups.maxX, L.panel.maxX, accuracy: 0.01, tag)
            XCTAssertEqual(L.actions.minX, L.panel.minX, accuracy: 0.01, tag); XCTAssertEqual(L.done.maxX, L.panel.maxX, accuracy: 0.01, tag)
            XCTAssertLessThan(L.panel.maxY, L.groups.minY, tag); XCTAssertLessThan(L.groups.maxY, L.actions.minY, tag)
            if L.twoPanes { XCTAssertEqual(L.panel.midX > L.picture.midX, hand == .right, tag) }
        } }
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
