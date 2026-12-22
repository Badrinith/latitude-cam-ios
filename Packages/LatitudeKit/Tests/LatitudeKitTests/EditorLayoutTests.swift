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

    private func check(_ s: Screen, aspect: CGFloat, hand: Hand, open: Bool) {
        let L = EditorLayout.resolve(size: s.size, safe: s.safe, fold: s.fold, cutouts: s.cutouts, pictureAspect: aspect, hand: hand, open: open)
        let tag = "\(s.name) aspect \(aspect) \(hand) \(open ? "open" : "closed")"
        // Closed, the strip and its words are not there and the picture may use their room.
        let rects: [(String, CGRect)] = [("picture", L.picture), ("keys", L.keys), ("bar", L.bar)] + (open ? [("words", L.words), ("strip", L.strip)] : [])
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
        XCTAssertEqual(L.picture.width / L.picture.height, aspect, accuracy: 0.01, "\(tag): picture shape")
        XCTAssertEqual(L.twoPanes, s.size.width > s.size.height, tag)
        XCTAssertGreaterThanOrEqual(min(L.picture.width, L.picture.height), s.homeBar && s.size.height < 320 ? 180 : 200, "\(tag): picture short edge")
        // Six groups and the part-of-the-photo key, each at least a finger wide.
        XCTAssertEqual(L.standing, s.size.width > s.size.height && s.size.height >= 600, tag)      // the open Duo sideways alone
        XCTAssertGreaterThanOrEqual((max(L.bar.width, L.bar.height) - 73) / 6, s.size.width < 700 && s.size.height < 400 ? 38 : 44, "\(tag): bar")
        XCTAssertGreaterThanOrEqual(max(L.keys.width, L.keys.height), 4 * 44 + 3 * 6, "\(tag): keys")
        if L.standing { XCTAssertEqual(L.bar.midY, L.strip.midY, accuracy: 0.01, tag); XCTAssertEqual(L.words.midY, L.strip.midY, accuracy: 0.01, tag) }
        else { XCTAssertEqual(L.bar.midX, L.strip.midX, accuracy: s.safe.left == s.safe.right || L.twoPanes ? 0.01 : 0.6, "\(tag): the strip's middle is over the dial") }
        if L.twoPanes { XCTAssertEqual(L.bar.midX > L.picture.midX, hand == .right, tag) }
        if s.name == "Duo open 951x669", hand == .right {
            XCTAssertLessThanOrEqual(L.picture.maxX, s.fold!.minX, tag)
            XCTAssertGreaterThanOrEqual(L.bar.minX, s.fold!.maxX, tag)
        }
    }

    func testEveryScreenAndPictureShape() {
        for s in Self.screens { for a in [0.75 as CGFloat, 4.0 / 3.0 as CGFloat] { for hand in [Hand.right, .left] { for open in [true, false] { check(s, aspect: a, hand: hand, open: open) } } } }
    }

    /// Opening a group moves the picture; it does not shrink it on a phone with the room.
    func testOpeningAGroupKeepsThePicturesSize() {
        let duo = Self.screens.first { $0.name == "Duo unfolded 951x669 wide cut-out" }!
        let sizes = [true, false].map { EditorLayout.resolve(size: duo.size, safe: duo.safe, cutouts: duo.cutouts, pictureAspect: 4 / 3, open: $0).picture }
        XCTAssertEqual(sizes[0].size, sizes[1].size); XCTAssertGreaterThan(sizes[0].width, 550)
        for name in ["402x874", "440x956"] {
            let s = Self.screens.first { $0.name == name }!
            let at = { EditorLayout.resolve(size: s.size, safe: s.safe, pictureAspect: 0.75, open: $0).picture }
            XCTAssertEqual(at(true).width, s.size.width, accuracy: 6, name); XCTAssertEqual(at(false).width, s.size.width, accuracy: 0.01, name)
            XCTAssertLessThan(at(true).midY, at(false).midY, name)
        }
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
