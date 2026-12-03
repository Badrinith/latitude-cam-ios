import XCTest
import CoreGraphics
@testable import LatitudeKit

final class CameraLayoutTests: XCTestCase {
    struct Screen { let name: String, size: CGSize, safe: Insets, fold: CGRect?, cutouts: [CGRect], homeBar: Bool; var pictureIsWide: Bool? = nil }
    let screens: [Screen] = [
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
    private func check(_ s: Screen, _ hand: Hand, file: StaticString = #filePath, line: UInt = #line) {
        let L = CameraLayout.resolve(size: s.size, safe: s.safe, fold: s.fold, cutouts: s.cutouts, pictureIsWide: s.pictureIsWide, hand: hand), tag = "\(s.name) \(hand)"
        let wide = s.size.width > s.size.height
        // the picture
        XCTAssertEqual(L.frame.width / L.frame.height, (s.pictureIsWide ?? wide) ? 4.0 / 3.0 : 3.0 / 4.0, accuracy: 0.002, "\(tag): frame shape", file: file, line: line)
        XCTAssertTrue(CGRect(origin: .zero, size: s.size).insetBy(dx: -0.5, dy: -0.5).contains(L.frame), "\(tag): frame off screen", file: file, line: line)
        XCTAssertGreaterThan(L.frame.width * L.frame.height, s.size.width * s.size.height * 0.25, "\(tag): frame too small", file: file, line: line)
        for c in s.cutouts { XCTAssertFalse(L.frame.intersects(c), "\(tag): frame under a cut-out", file: file, line: line) }
        if L.dial == .half { XCTAssertGreaterThanOrEqual(L.dialCentre.x - L.dialRadius, s.safe.left - 0.5, "\(tag): dial leaves the safe area on the left", file: file, line: line); XCTAssertLessThanOrEqual(L.dialCentre.x + L.dialRadius, s.size.width - s.safe.right + 0.5, "\(tag): dial leaves the safe area on the right", file: file, line: line) }
        assertThePictureIsClear(L, tag, file: file, line: line)
        assertTheReadingAndMeterDoNotStraddleThePicture(L, tag, file: file, line: line)
        if !wide { XCTAssertEqual(L.frame.midX, L.dialCentre.x, accuracy: 0.5, "\(tag): picture and dial are not on one centre line", file: file, line: line) }
        // the controls
        XCTAssertEqual(L.keys.count, 5, file: file, line: line)
        XCTAssertEqual(L.dial, wide ? .quarter : .half, file: file, line: line)
        XCTAssertEqual(L.swap != nil, wide, "\(tag): swap key only on a wide screen", file: file, line: line)
        var named: [(String, CGRect)] = L.keys.enumerated().map { ("key \($0.offset)", $0.element) }
        named += [("lens", L.lens), ("meter", L.meter), ("reading", L.reading), ("status", L.status)]
        if let sw = L.swap { named.append(("swap", sw)) }
        let bottomLimit = s.size.height - (s.homeBar ? max(34, s.safe.bottom) : s.safe.bottom)
        let safeRect = CGRect(x: s.safe.left, y: s.safe.top, width: s.size.width - s.safe.left - s.safe.right, height: bottomLimit - s.safe.top)
        for (i, a) in named.enumerated() {
            XCTAssertTrue(safeRect.insetBy(dx: -0.5, dy: -0.5).contains(a.1), "\(tag): \(a.0) outside the safe area \(a.1)", file: file, line: line)
            for c in s.cutouts { XCTAssertFalse(a.1.intersects(c), "\(tag): \(a.0) under a cut-out", file: file, line: line) }
            if let f = s.fold { XCTAssertFalse(a.1.intersects(f), "\(tag): \(a.0) on the fold", file: file, line: line) }
            for b in named[(i + 1)...] { XCTAssertFalse(a.1.insetBy(dx: 0.5, dy: 0.5).intersects(b.1), "\(tag): \(a.0) overlaps \(b.0)", file: file, line: line) }
        }
        for (n, r) in named where n.hasPrefix("key") || n == "lens" || n == "status" || n == "swap" {
            XCTAssertGreaterThanOrEqual(min(r.width, r.height), 44, "\(tag): \(n) under 44 pt", file: file, line: line)
        }
        // keys stay inside the dial's label band, and clear of the lens's socket
        for (i, k) in L.keys.enumerated() {
            for p in [CGPoint(x: k.minX, y: k.minY), CGPoint(x: k.maxX, y: k.minY), CGPoint(x: k.minX, y: k.maxY), CGPoint(x: k.maxX, y: k.maxY)] {
                XCTAssertLessThanOrEqual(hypot(p.x - L.dialCentre.x, p.y - L.dialCentre.y), L.labelBandInner, "\(tag): key \(i) reaches the dial's labels", file: file, line: line)
            }
            XCTAssertFalse(k.intersects(L.lens.insetBy(dx: -7, dy: -7)), "\(tag): key \(i) touches the lens socket", file: file, line: line)
        }
    }
    /// The picture never sits under the status pill, the swap key or the dial's disc (closest point at least the radius away, 2 pt to spare).
    private func assertThePictureIsClear(_ L: CameraLayout, _ tag: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(L.frame.intersects(L.status), "\(tag): status sits on the picture", file: file, line: line)
        let nearest = CGPoint(x: max(L.frame.minX, min(L.dialCentre.x, L.frame.maxX)), y: max(L.frame.minY, min(L.dialCentre.y, L.frame.maxY)))
        XCTAssertGreaterThanOrEqual(hypot(nearest.x - L.dialCentre.x, nearest.y - L.dialCentre.y), L.dialRadius + 1.5, "\(tag): picture under the dial", file: file, line: line)
        if let sw = L.swap { XCTAssertFalse(L.frame.intersects(sw), "\(tag): swap key on the picture", file: file, line: line) }
    }
    /// The reading sits wholly on the picture (12 pt in) or wholly off it (6 pt clear); the meter likewise, 6 pt either way.
    private func assertTheReadingAndMeterDoNotStraddleThePicture(_ L: CameraLayout, _ tag: String, file: StaticString = #filePath, line: UInt = #line) {
        let r = L.reading, f = L.frame
        XCTAssertTrue(f.insetBy(dx: 11.5, dy: 11.5).contains(r) || !f.insetBy(dx: -5.5, dy: -5.5).intersects(r), "\(tag): reading straddles the picture's edge", file: file, line: line)
        let m = L.meter
        XCTAssertTrue(f.insetBy(dx: 5.5, dy: 5.5).contains(m) || !f.insetBy(dx: -5.5, dy: -5.5).intersects(m), "\(tag): meter straddles the picture's edge", file: file, line: line)
    }
    func testEveryScreenAndHand() { for s in screens { for h in [Hand.right, .left] { check(s, h) } } }
    func testHandMovesTheDialOnlyOnAWideScreen() {
        let phone = screens[2], open = screens[5]
        XCTAssertEqual(CameraLayout.resolve(size: phone.size, safe: phone.safe, hand: .right), CameraLayout.resolve(size: phone.size, safe: phone.safe, hand: .left))
        let r = CameraLayout.resolve(size: open.size, safe: open.safe, fold: open.fold, cutouts: open.cutouts, hand: .right)
        let l = CameraLayout.resolve(size: open.size, safe: open.safe, fold: open.fold, cutouts: open.cutouts, hand: .left)
        XCTAssertGreaterThan(r.dialCentre.x, open.size.width / 2); XCTAssertLessThan(l.dialCentre.x, open.size.width / 2)
        XCTAssertLessThan(r.meter.midX, open.size.width / 2); XCTAssertGreaterThan(l.meter.midX, open.size.width / 2)
    }
    func testAStandardPhoneMatchesTheMockup() {
        let s = screens[2], L = CameraLayout.resolve(size: s.size, safe: s.safe)
        XCTAssertEqual(L.dialRadius, 196, accuracy: 0.5); XCTAssertEqual(L.dialCentre.y, 874 - 34, accuracy: 0.5)
        XCTAssertEqual(L.frame, CGRect(x: 0.75, y: 108, width: 400.5, height: 534))
        XCTAssertEqual(L.keys[0].size, CGSize(width: 52, height: 44))
        XCTAssertLessThanOrEqual(L.frame.maxY, L.dialCentre.y - L.dialRadius + 0.5)   // frame and dial do not overlap on a standard phone
    }
    func testThePictureKeepsItsOwnShapeWhenItDiffersFromTheScreen() {
        // Unfolded and upright-shaped, the rear camera's level picture is wide.
        let up = screens[12], u = CameraLayout.resolve(size: up.size, safe: up.safe, fold: up.fold, cutouts: up.cutouts, pictureIsWide: true)
        XCTAssertEqual(u.frame.width / u.frame.height, 4.0 / 3.0, accuracy: 0.002)
        XCTAssertTrue(CGRect(origin: .zero, size: up.size).insetBy(dx: -0.5, dy: -0.5).contains(u.frame))
        for c in up.cutouts { XCTAssertFalse(u.frame.intersects(c)) }
        XCTAssertEqual(u.frame.midX, u.dialCentre.x, accuracy: 0.5)
        XCTAssertFalse(u.frame.intersects(u.status))
        assertThePictureIsClear(u, "upright screen, wide picture")
        assertTheReadingAndMeterDoNotStraddleThePicture(u, "upright screen, wide picture")
        // Wide screen, tall picture.
        let open = screens[5], o = CameraLayout.resolve(size: open.size, safe: open.safe, fold: open.fold, cutouts: open.cutouts, pictureIsWide: false)
        XCTAssertEqual(o.frame.width / o.frame.height, 3.0 / 4.0, accuracy: 0.002)
        XCTAssertTrue(CGRect(origin: .zero, size: open.size).insetBy(dx: -0.5, dy: -0.5).contains(o.frame))
        for c in open.cutouts { XCTAssertFalse(o.frame.intersects(c)) }
        assertThePictureIsClear(o, "wide screen, tall picture")
        assertTheReadingAndMeterDoNotStraddleThePicture(o, "wide screen, tall picture")
    }
    func testNonsenseSizesDoNotCrash() {
        for size in [CGSize.zero, CGSize(width: 10, height: 10), CGSize(width: 5000, height: 20)] {
            _ = CameraLayout.resolve(size: size, safe: Insets())
        }
        // Nonsense cut-outs: zero-size, negative-size, NaN origin, one covering the whole screen.
        let nonsense = [CGRect.zero, CGRect(x: 300, y: 40, width: -80, height: -30), CGRect(x: CGFloat.nan, y: 0, width: 50, height: 50),
                        CGRect(x: 0, y: 0, width: 951, height: 669)]
        for size in [CGSize(width: 402, height: 874), CGSize(width: 951, height: 669)] {
            for c in nonsense { for h in [Hand.right, .left] {
                let L = CameraLayout.resolve(size: size, safe: Insets(top: 20, bottom: 34), cutouts: [c], hand: h)
                var rects = L.keys + [L.frame, L.lens, L.meter, L.reading, L.status]
                if let sw = L.swap { rects.append(sw) }
                for r in rects { XCTAssertTrue([r.minX, r.minY, r.width, r.height].allSatisfy(\.isFinite), "\(size) \(c) \(h): \(r)") }
                XCTAssertTrue(L.dialCentre.x.isFinite && L.dialCentre.y.isFinite && L.dialRadius.isFinite)
            } }
        }
    }
    func testClearingACutOutRechecksEveryCutOut() {
        // Two cut-outs side by side, in both orders: moving clear of one must not leave an item under the other.
        let a = CGRect(x: 700, y: 0, width: 120, height: 60), b = CGRect(x: 807, y: 0, width: 144, height: 82)
        // A strip across the top (sliding inward would leave the screen) and, listed first, a cut-out right where "below it" lands.
        let strip = CGRect(x: 100, y: 0, width: 851, height: 82), under = CGRect(x: 700, y: 100, width: 100, height: 20)
        for cutouts in [[a, b], [b, a], [under, strip], [strip, under]] {
            let s = Screen(name: "two cut-outs \(cutouts.map(\.minX))", size: .init(width: 951, height: 669), safe: .init(bottom: 34, right: 84),
                           fold: nil, cutouts: cutouts, homeBar: true)
            for h in [Hand.right, .left] { check(s, h) }
        }
    }
    func testAPictureTooSmallForTheReadingLeavesItOffThePicture() {
        let s = screens.first { $0.name.hasPrefix("wide 640x300") }!
        for h in [Hand.right, .left] {
            let L = CameraLayout.resolve(size: s.size, safe: s.safe, pictureIsWide: s.pictureIsWide, hand: h)
            XCTAssertLessThan(L.frame.width, 2.2 * L.reading.width, "\(h): the picture must fail the size test")
            XCTAssertFalse(L.frame.insetBy(dx: -5.5, dy: -5.5).intersects(L.reading), "\(h): reading not wholly off the picture")
            XCTAssertGreaterThanOrEqual(L.reading.minY, L.status.maxY + 8, "\(h): reading not under the status pill")
            XCTAssertEqual(L.meter.height, 0, "\(h): a meter under 120 pt is hidden")
        }
    }
    func testStatusReadingMeterAndSwapStayWhereTheyWere() {
        func layout(_ name: String, _ hand: Hand) -> CameraLayout {
            let s = screens.first { $0.name == name }!
            return CameraLayout.resolve(size: s.size, safe: s.safe, fold: s.fold, cutouts: s.cutouts, hand: hand)
        }
        for h in [Hand.right, .left] {
            let p = layout("402x874", h)
            XCTAssertEqual(p.status, CGRect(x: 141, y: 62, width: 120, height: 44)); XCTAssertEqual(p.reading, CGRect(x: 12.75, y: 120, width: 120, height: 64))
            XCTAssertEqual(p.meter, CGRect(x: 10, y: 206, width: 30, height: 240)); XCTAssertNil(p.swap)
            let f = layout("Duo folded, real 461x678", h)
            XCTAssertEqual(f.status, CGRect(x: 128.5, y: 24, width: 120, height: 44)); XCTAssertEqual(f.reading, CGRect(x: 47.5, y: 82, width: 120, height: 64))
            XCTAssertEqual(f.meter, CGRect(x: 41.5, y: 154, width: 30, height: 150)); XCTAssertNil(f.swap)
        }
        let r = layout("Duo unfolded 951x669 wide cut-out", .right)
        XCTAssertEqual(r.status, CGRect(x: 14, y: 12, width: 120, height: 44)); XCTAssertEqual(r.reading, CGRect(x: 12, y: 70, width: 120, height: 64))
        XCTAssertEqual(r.meter, CGRect(x: 10, y: 190, width: 30, height: 304)); XCTAssertEqual(r.swap, CGRect(x: 755, y: 12, width: 44, height: 44))
        let l = layout("Duo unfolded 951x669 wide cut-out", .left)
        XCTAssertEqual(l.status, CGRect(x: 679, y: 12, width: 120, height: 44)); XCTAssertEqual(l.reading, CGRect(x: 747, y: 96, width: 120, height: 64))
        XCTAssertEqual(l.meter, CGRect(x: 827, y: 190, width: 30, height: 375)); XCTAssertEqual(l.swap, CGRect(x: 12, y: 12, width: 44, height: 44))
    }
}
