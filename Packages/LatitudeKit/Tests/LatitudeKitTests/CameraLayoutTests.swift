import XCTest
import CoreGraphics
@testable import LatitudeKit

final class CameraLayoutTests: XCTestCase {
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
    private func check(_ s: Screen, _ hand: Hand, file: StaticString = #filePath, line: UInt = #line) {
        let L = CameraLayout.resolve(size: s.size, safe: s.safe, fold: s.fold, cutouts: s.cutouts, pictureIsWide: s.pictureIsWide, hand: hand), tag = "\(s.name) \(hand)"
        let wide = s.size.width > s.size.height
        // the picture
        XCTAssertEqual(L.frame.width / L.frame.height, (s.pictureIsWide ?? wide) ? 4.0 / 3.0 : 3.0 / 4.0, accuracy: 0.002, "\(tag): frame shape", file: file, line: line)
        assertThePictureFitsTheScreen(L, s.size, tag, fold: s.fold, strip: s.safe.right >= 60 ? s.safe.right : 0, file: file, line: line)
        if L.dial == .half { XCTAssertEqual(L.dialCentre.x, s.safe.left + (s.size.width - s.safe.left - s.safe.right) / 2, accuracy: 0.5, "\(tag): the ring is centred in the safe area", file: file, line: line) }
        assertTheReadingAndMeterDoNotStraddleThePicture(L, tag, file: file, line: line)
        // the controls
        XCTAssertEqual(L.keys.count, 5, file: file, line: line)
        XCTAssertEqual(L.dial, wide ? .quarter : .half, file: file, line: line)
        XCTAssertEqual(L.swap != nil, wide, "\(tag): swap key only on a wide screen", file: file, line: line)
        var named: [(String, CGRect)] = L.keys.enumerated().map { ("key \($0.offset)", $0.element) }
        named += [("lens", L.lens), ("meter", L.meter), ("reading", L.reading), ("status", L.status), ("film", L.film)]
        let bottomLimit = s.size.height - (s.homeBar ? max(34, s.safe.bottom) : s.safe.bottom)
        let safeRect = CGRect(x: s.safe.left, y: s.safe.top, width: s.size.width - s.safe.left - s.safe.right, height: bottomLimit - s.safe.top)
        for (i, a) in named.enumerated() {
            XCTAssertTrue(safeRect.insetBy(dx: -0.5, dy: -0.5).contains(a.1), "\(tag): \(a.0) outside the safe area \(a.1)", file: file, line: line)
            for c in s.cutouts { XCTAssertFalse(a.1.intersects(c), "\(tag): \(a.0) under a cut-out", file: file, line: line) }
            if let f = s.fold { XCTAssertFalse(a.1.intersects(f), "\(tag): \(a.0) on the fold", file: file, line: line) }
            for b in named[(i + 1)...] { XCTAssertFalse(a.1.insetBy(dx: 0.5, dy: 0.5).intersects(b.1), "\(tag): \(a.0) overlaps \(b.0)", file: file, line: line) }
        }
        // The tools: seven 52 pt slots (the swap only on a wide screen), all in the safe area, never in a side strip; clear of everything else.
        let screen = CGRect(origin: .zero, size: s.size)
        XCTAssertEqual(L.tools.count, 7, file: file, line: line)
        if let sw = L.swap { XCTAssertEqual(sw, L[.swap], file: file, line: line) }
        // With the lens wheel the front camera is on it, so there is no camera switch of its own.
        let wheel = L[.flip] == .zero
        let tools: [(String, CGRect)] = CameraLayout.Slot.allCases.filter { ($0 != .swap || L.swap != nil) && !($0 == .flip && wheel) }.map { ("tool \($0)", L[$0]) }
        for (i, t) in tools.enumerated() {
            XCTAssertEqual(t.1.size, CGSize(width: 52, height: 52), "\(tag): \(t.0) not 52 pt", file: file, line: line)
            XCTAssertTrue(screen.contains(t.1) && (safeRect.insetBy(dx: -0.5, dy: -0.5).contains(t.1) || (s.safe.right >= 60 && t.1.minX >= s.size.width - s.safe.right && !s.cutouts.contains { $0.intersects(t.1) })), "\(tag): \(t.0) off the screen or the safe area \(t.1)", file: file, line: line)
            if let f = s.fold { XCTAssertFalse(t.1.intersects(f), "\(tag): \(t.0) on the fold", file: file, line: line) }
            // Clear of the ring: its nearest point is outside the rim.
            let c = L.dialCentre, near = CGPoint(x: min(max(c.x, t.1.minX), t.1.maxX), y: min(max(c.y, t.1.minY), t.1.maxY))
            if L.dial == .half, t.1.width > 0 { XCTAssertGreaterThan(hypot(near.x - c.x, near.y - c.y), L.dialRadius, "\(tag): \(t.0) on the ring", file: file, line: line) }
            if wheel, ["tool settings", "tool pro", "tool gallery", "tool lens"].contains(t.0) {
                XCTAssertTrue(t.1.minX >= L.reading.minX && t.1.maxX <= L.reading.maxX, "\(tag): \(t.0) outside the readout's edges", file: file, line: line)
            }
            for c in s.cutouts { XCTAssertFalse(t.1.intersects(c), "\(tag): \(t.0) under a cut-out", file: file, line: line) }
            for b in named + tools[(i + 1)...] { XCTAssertFalse(t.1.insetBy(dx: 0.5, dy: 0.5).intersects(b.1), "\(tag): \(t.0) overlaps \(b.0)", file: file, line: line) }
        }
        // The lens wheel opened out never covers the dial, the film rail, the readout or the gallery, and stays on the screen.
        if wheel, L.dial == .half {
            let o = L.openWheel(), c = L.dialCentre, near = CGPoint(x: min(max(c.x, o.minX), o.maxX), y: min(max(c.y, o.minY), o.maxY))
            XCTAssertGreaterThanOrEqual(hypot(near.x - c.x, near.y - c.y), L.dialRadius + 4, "\(tag): the opened wheel \(o) on the ring", file: file, line: line)
            XCTAssertEqual(o.maxX, L[.lens].maxX, "\(tag): the opened wheel leaves the lens slot's edge", file: file, line: line)
            XCTAssertGreaterThanOrEqual(o.width, 52, file: file, line: line)
            XCTAssertTrue(screen.contains(o), "\(tag): the opened wheel off the screen \(o)", file: file, line: line)
            for (n, r) in [("film", L.film), ("readout", L.reading), ("gallery", L[.gallery])] { XCTAssertFalse(o.insetBy(dx: 0.5, dy: 0.5).intersects(r), "\(tag): the opened wheel over the \(n)", file: file, line: line) }
        }
        named += tools
        for (n, r) in named where n.hasPrefix("key") || n == "lens" || n == "status" || n.hasPrefix("tool") || n == "film" {
            XCTAssertGreaterThanOrEqual(min(r.width, r.height), 44, "\(tag): \(n) under 44 pt", file: file, line: line)
        }
        // The callout (toasts and chips) is on screen, off the fold and clear of the keys, the lens, the pill and the readout.
        XCTAssertTrue(screen.contains(L.callout), "\(tag): callout off the screen \(L.callout)", file: file, line: line)
        for (n, r) in named where r.height > 0 && (n.hasPrefix("key") || n == "lens" || n == "status" || n == "reading" || n == "film" || n.hasPrefix("tool")) {
            XCTAssertFalse(L.callout.insetBy(dx: 0.5, dy: 0.5).intersects(r), "\(tag): callout overlaps \(n)", file: file, line: line)
        }
        if let f = s.fold, L.reading.height > 0 { XCTAssertFalse(L.callout.intersects(f), "\(tag): callout on the fold", file: file, line: line) }
        // keys stay inside the ring's inner edge, and clear of the lens's socket
        for (i, k) in L.keys.enumerated() {
            for p in [CGPoint(x: k.minX, y: k.minY), CGPoint(x: k.maxX, y: k.minY), CGPoint(x: k.minX, y: k.maxY), CGPoint(x: k.maxX, y: k.maxY)] {
                XCTAssertLessThanOrEqual(hypot(p.x - L.dialCentre.x, p.y - L.dialCentre.y), L.labelBandInner, "\(tag): key \(i) reaches the dial's labels", file: file, line: line)
            }
            XCTAssertFalse(k.intersects(L.lens.insetBy(dx: -7, dy: -7)), "\(tag): key \(i) touches the lens socket", file: file, line: line)
        }
    }
    /// The picture keeps its shape and fits the screen, filling its width (upright) or its height (wide), or on a wide screen the
    /// room beside the ring, which it never runs under. On the open Duo (a fold down a wide screen) it fills the screen left of
    /// the side strip, and the dial sits over it.
    private func assertThePictureFitsTheScreen(_ L: CameraLayout, _ size: CGSize, _ tag: String, fold: CGRect? = nil, strip: CGFloat = 0,
                                               file: StaticString = #filePath, line: UInt = #line) {
        // Open, the picture fills the screen left of the strip, its overflow falling off the edges.
        if L.dial == .quarter, let fold, fold.height > fold.width {
            XCTAssertTrue(L.frame.insetBy(dx: -0.5, dy: -0.5).contains(CGRect(x: 0, y: 0, width: size.width - strip, height: size.height)),
                          "\(tag): open, picture does not fill the screen \(L.frame)", file: file, line: line)
            return
        }
        XCTAssertTrue(CGRect(origin: .zero, size: size).insetBy(dx: -0.5, dy: -0.5).contains(L.frame), "\(tag): picture runs off the screen \(L.frame)", file: file, line: line)
        if L.dial == .quarter, let fold, fold.height > fold.width {
            XCTAssertTrue(abs(L.frame.width - (size.width - strip)) < 0.5 || abs(L.frame.height - size.height) < 0.5, "\(tag): open, picture not full screen \(L.frame)", file: file, line: line)
            return
        }
        let gap = L.dialCentre.x > size.width / 2 ? L.dialCentre.x - L.dialRadius - L.frame.maxX : L.frame.minX - (L.dialCentre.x + L.dialRadius)
        XCTAssertTrue(abs(L.frame.width - size.width) < 0.5 || abs(L.frame.height - size.height) < 0.5 || (L.dial == .quarter && abs(gap - 8) < 0.5),
                      "\(tag): picture smaller than fitting allows", file: file, line: line)
        if L.dial == .quarter { XCTAssertGreaterThanOrEqual(gap, 7.5, "\(tag): picture runs under the ring", file: file, line: line) }
    }
    /// The reading sits wholly on the picture (12 pt in) or wholly off it (6 pt clear); the meter likewise, 6 pt either way.
    private func assertTheReadingAndMeterDoNotStraddleThePicture(_ L: CameraLayout, _ tag: String, file: StaticString = #filePath, line: UInt = #line) {
        let r = L.reading, f = L.frame
        if r.height > 0 { XCTAssertTrue(f.insetBy(dx: 7.5, dy: 7.5).contains(r) || !f.insetBy(dx: -5.5, dy: -5.5).intersects(r), "\(tag): reading straddles the picture's edge", file: file, line: line) }
        let m = L.meter
        if m.height > 0 { XCTAssertTrue(f.insetBy(dx: 5.5, dy: 5.5).contains(m) || !f.insetBy(dx: -5.5, dy: -5.5).intersects(m), "\(tag): meter straddles the picture's edge", file: file, line: line) }
    }
    func testEveryScreenAndHand() { for s in Self.screens { for h in [Hand.right, .left] { check(s, h) } } }
    /// No text box (the pill, the meter's foot, the readout, the toast or chip) overlaps another, a tool, a key or the ring's
    /// printed band, on every screen and hand, at the normal readout height and at AX3's two rows.
    func testNoTextOverlapsOtherTextOrControls() {
        for s in Self.screens { for h in [Hand.right, .left] { for rh in [CGFloat(30), 80] {
            let L = CameraLayout.resolve(size: s.size, safe: s.safe, fold: s.fold, cutouts: s.cutouts, pictureIsWide: s.pictureIsWide, hand: h, readingHeight: rh)
            let tag = "\(s.name) \(h) reading \(rh)"
            let text: [(String, CGRect)] = [("status", L.status), ("meter", L.meter), ("reading", L.reading), ("callout", L.callout), ("film", L.film)].filter { $0.1.height > 0 }
            let tools = L.tools.filter { $0.width > 0 }.map { ("tool", $0) }
            let others: [(String, CGRect)] = tools + L.keys.map { ("key", $0) } + [("lens", L.lens)]
            for (i, a) in text.enumerated() {
                for b in text[(i + 1)...] + others { XCTAssertFalse(a.1.insetBy(dx: 0.5, dy: 0.5).intersects(b.1), "\(tag): \(a.0) overlaps \(b.0) \(a.1) \(b.1)") }
                // The ring's numerals and walls are printed between labelBandInner and the rim: text stays outside the rim.
                let near = CGPoint(x: min(max(L.dialCentre.x, a.1.minX), a.1.maxX), y: min(max(L.dialCentre.y, a.1.minY), a.1.maxY))
                XCTAssertGreaterThanOrEqual(hypot(near.x - L.dialCentre.x, near.y - L.dialCentre.y), L.dialRadius - 0.5, "\(tag): \(a.0) over the dial's ring \(a.1)")
            }
        } } }
    }
    func testHandMovesTheDialOnlyOnAWideScreen() {
        let phone = Self.screens[2], open = Self.screens[5]
        XCTAssertEqual(CameraLayout.resolve(size: phone.size, safe: phone.safe, hand: .right), CameraLayout.resolve(size: phone.size, safe: phone.safe, hand: .left))
        let r = CameraLayout.resolve(size: open.size, safe: open.safe, fold: open.fold, cutouts: open.cutouts, hand: .right)
        let l = CameraLayout.resolve(size: open.size, safe: open.safe, fold: open.fold, cutouts: open.cutouts, hand: .left)
        XCTAssertGreaterThan(r.dialCentre.x, open.size.width / 2); XCTAssertLessThan(l.dialCentre.x, open.size.width / 2)
        XCTAssertLessThan(r.meter.midX, open.size.width / 2); XCTAssertGreaterThan(l.meter.midX, open.size.width / 2)
    }
    /// The mockup's phone (390 x 844): the picture under the pill, the readout on its foot, the ring rising from the bottom edge.
    func testAStandardPhoneMatchesTheMockup() {
        let L = CameraLayout.resolve(size: CGSize(width: 390, height: 844), safe: Insets(top: 47, bottom: 34))
        XCTAssertEqual(L.frame, CGRect(x: 0, y: 104, width: 390, height: 520))       // 4 pt under the film key
        XCTAssertEqual(L.status, CGRect(x: 68, y: 47, width: 254, height: 52))        // the 52 pt film key, between settings and Pro
        XCTAssertEqual(L.dialRadius, 205); XCTAssertEqual(L.dialCentre, CGPoint(x: 195, y: 844))
        XCTAssertEqual(L.keys[0].size, CGSize(width: 58, height: 44))
        XCTAssertEqual(L.keys[2].midY, 713, accuracy: 1); XCTAssertEqual(L.keys[2].midX, 195)
        XCTAssertEqual(L.lens.width, 66); XCTAssertEqual(L.lens.midY, 777, accuracy: 1)
        XCTAssertEqual(L.reading, CGRect(x: 12, y: 586, width: 366, height: 30))
        XCTAssertEqual(L.meter, CGRect(x: 12, y: 144, width: 34, height: 312))
        XCTAssertEqual(L.film, CGRect(x: 25, y: 534, width: 340, height: 44))         // the film rail just above the readout
        // Three zones. The top bar: settings and Pro either side of the film key; reset under Pro. Every key 52 pt, inside the
        // readout's edges; no swap upright.
        XCTAssertEqual(L[.settings], CGRect(x: 12, y: L.status.minY, width: 52, height: 52))
        XCTAssertEqual(L[.pro], CGRect(x: 326, y: L.status.minY, width: 52, height: 52))
        XCTAssertEqual(L.status.minX, L[.settings].maxX + 4); XCTAssertEqual(L.status.maxX, L[.pro].minX - 4)
        XCTAssertEqual(L[.reset].minX, 326); XCTAssertGreaterThan(L[.reset].minY, L[.pro].maxY)
        // The row under the picture: the gallery at the left, the lens wheel (52 pt like the gallery, the front camera on it too) at the right; no switch.
        XCTAssertEqual(L[.gallery], CGRect(x: L.reading.minX, y: L.frame.maxY + 4, width: 52, height: 52))
        XCTAssertEqual(L[.lens], CGRect(x: L.reading.maxX - 52, y: L[.gallery].minY, width: 52, height: 52))
        XCTAssertEqual(L[.settings].minX, L.reading.minX); XCTAssertEqual(L[.pro].maxX, L.reading.maxX)
        XCTAssertEqual(L[.flip], .zero)
        let M = CameraLayout.resolve(size: CGSize(width: 440, height: 956), safe: Insets(top: 62, bottom: 34))
XCTAssertEqual(M[.gallery].minY, M.frame.maxY + 4)                                              // the Pro Max: the full 120
        XCTAssertEqual(L.tools[CameraLayout.Slot.swap.rawValue], .zero)
        XCTAssertLessThanOrEqual(L.meter.maxY, L.callout.minY - 8)
    }
    /// The mockup's small phone (375 x 667, no home bar): the picture from the top, the ring over its foot, no readout.
    func testASmallPhoneLetsTheRimCoverThePicture() {
        let L = CameraLayout.resolve(size: CGSize(width: 375, height: 667), safe: Insets(top: 20))
        XCTAssertEqual(L.frame, CGRect(x: 0, y: 20, width: 375, height: 500))
        XCTAssertLessThan(L.dialCentre.y - L.dialRadius, L.frame.maxY)
        XCTAssertEqual(L.dialCentre.y, 692); XCTAssertEqual(L.lens.midY, 624)
        XCTAssertEqual(L.reading.height, 0)
        XCTAssertEqual(L.meter, CGRect(x: 10, y: 60, width: 34, height: 297))       // short of the toast over the film rail
        XCTAssertEqual(L.film.maxY, L.dialCentre.y - L.dialRadius - 26)            // the film rail just above the ring
        XCTAssertEqual(L.status.midY, 21 + 26, accuracy: 1)
    }
    /// The Duo's side strip carries the tools, folded and open, in a column under its clock and wifi, as the owner asked: off the picture.
    func testTheDuoPutsItsToolsInTheSideStripUnderTheStatusIcons() {
        let f = Self.screens.first { $0.name == "Duo folded, real 461x678" }!, F = CameraLayout.resolve(size: f.size, safe: f.safe, cutouts: f.cutouts)
        for (slot, y) in zip([CameraLayout.Slot.settings, .pro, .gallery, .lens, .flip, .reset], [203.67, 263.67, 323.67, 383.67, 443.67, 503.67]) {
            XCTAssertEqual(F[slot].minX, 393, accuracy: 0.01, "\(slot)"); XCTAssertEqual(F[slot].minY, y, accuracy: 0.01, "\(slot)")
        }
        XCTAssertEqual(F[.swap], .zero)                                            // upright: no quarter dial to swap
        let o = Self.screens[5]
        for hand in [Hand.right, .left] {
            let O = CameraLayout.resolve(size: o.size, safe: o.safe, fold: o.fold, cutouts: o.cutouts, hand: hand)
            for (slot, y) in zip([CameraLayout.Slot.settings, .pro, .gallery, .lens, .flip, .reset, .swap], [132.0, 192, 252, 312, 372, 432, 492]) {
                XCTAssertEqual(O[slot], CGRect(x: 883, y: y, width: 52, height: 52), "\(hand) \(slot)")
            }
        }
        // A phone has no side strip: its column stays inside the safe area.
        let p = CameraLayout.resolve(size: .init(width: 402, height: 874), safe: .init(top: 62, bottom: 34))
        XCTAssertLessThanOrEqual(p[.settings].maxX, 402 - 8)
    }
    func testThePictureKeepsItsOwnShapeWhenItDiffersFromTheScreen() {
        // Unfolded and upright-shaped, the rear camera's level picture is wide; a wide screen can show a tall one.
        let up = Self.screens[12], u = CameraLayout.resolve(size: up.size, safe: up.safe, fold: up.fold, cutouts: up.cutouts, pictureIsWide: true)
        XCTAssertEqual(u.frame.width / u.frame.height, 4.0 / 3.0, accuracy: 0.002)
        assertThePictureFitsTheScreen(u, up.size, "upright screen, wide picture")
        assertTheReadingAndMeterDoNotStraddleThePicture(u, "upright screen, wide picture")
        let open = Self.screens[5], o = CameraLayout.resolve(size: open.size, safe: open.safe, fold: open.fold, cutouts: open.cutouts, pictureIsWide: false)
        XCTAssertEqual(o.frame.width / o.frame.height, 3.0 / 4.0, accuracy: 0.002)
        assertThePictureFitsTheScreen(o, open.size, "wide screen, tall picture", fold: open.fold, strip: open.safe.right >= 60 ? open.safe.right : 0)
        assertTheReadingAndMeterDoNotStraddleThePicture(o, "wide screen, tall picture")
    }
    /// Open flat the Duo reports no fold: told by the hinge, the picture still fills the screen left of the strip.
    func testTheOpenDuoFillsTheScreenWithThePicture() {
        let L = CameraLayout.resolve(size: .init(width: 951, height: 669), safe: .init(bottom: 34, right: 84), cutouts: [CGRect(x: 867, y: 0, width: 84, height: 124)],
                                     pictureIsWide: true, hinge: .open)
        XCTAssertEqual(L.frame, CGRect(x: -12.5, y: 0, width: 892, height: 669))     // filled: no bars
    }
    /// Open with no hinge reported (lying flat): the status strip alone makes it full screen, and a portrait picture still fills the width.
    func testTheOpenDuoFillsTheWidthWithoutAHinge() {
        let L = CameraLayout.resolve(size: .init(width: 951, height: 669), safe: .init(bottom: 34, right: 84), cutouts: [CGRect(x: 867, y: 0, width: 84, height: 124)],
                                     pictureIsWide: false)
        XCTAssertEqual(L.frame.minX, 0, accuracy: 0.5)
        XCTAssertEqual(L.frame.width, 867, accuracy: 0.5)
        XCTAssertEqual(L.frame.midY, 669 / 2, accuracy: 0.5)
    }
    /// Half open and held like a laptop: the picture on the top screen, the dial, tools, film rail and readout on the bottom one.
    func testHalfOpenSplitsAtTheFold() {
        let fold = CGRect(x: 0, y: 455.5, width: 669, height: 40)
        let L = CameraLayout.resolve(size: .init(width: 669, height: 951), safe: .init(top: 0, bottom: 34), fold: fold, pictureIsWide: false, hinge: .halfOpen)
        XCTAssertLessThanOrEqual(L.frame.maxY, fold.minY + 0.5)
        XCTAssertEqual(L.frame.height, fold.minY, accuracy: 0.5)
        for (n, r) in [("film", L.film), ("reading", L.reading), ("lens", L.lens)] + L.keys.map { ("key", $0) } + L.tools.filter { $0.width > 0 }.map { ("tool", $0) } {
            XCTAssertGreaterThanOrEqual(r.minY, fold.maxY, "\(n) not on the bottom screen: \(r)")
        }
        XCTAssertGreaterThan(L.reading.height, 0)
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
                let rects = L.keys + L.tools + [L.frame, L.lens, L.meter, L.reading, L.status, L.callout]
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
    func testStatusReadingMeterAndSwapPositions() {
        func layout(_ name: String, _ hand: Hand) -> CameraLayout {
            let s = Self.screens.first { $0.name == name }!
            return CameraLayout.resolve(size: s.size, safe: s.safe, fold: s.fold, cutouts: s.cutouts, hand: hand)
        }
        for h in [Hand.right, .left] {
            let p = layout("402x874", h)
            XCTAssertEqual(p.status, CGRect(x: 68, y: 62, width: 266, height: 52)); XCTAssertEqual(p.reading, CGRect(x: 12, y: 617, width: 378, height: 30))
            XCTAssertEqual(p.meter, CGRect(x: 12, y: 159, width: 34, height: 312)); XCTAssertNil(p.swap)
            let f = layout("Duo folded, real 461x678", h)
            XCTAssertEqual(f.status, CGRect(x: 56, y: 1, width: 265, height: 52)); XCTAssertEqual(f.reading.height, 0)
            XCTAssertEqual(f.meter, CGRect(x: 10, y: 40, width: 34, height: 303)); XCTAssertNil(f.swap)
        }
        // Wide: the picture beside the ring, the pill centred over it, the readout along its foot with the film rail and the toast
        // above, the meter at its outer edge.
        for h in [Hand.right, .left] {
            let L = layout("Duo unfolded 951x669 wide cut-out", h)
            XCTAssertTrue(L.status.minX >= L.frame.minX && L.status.maxX <= L.frame.maxX); XCTAssertEqual(L.status.minY, 8)
            XCTAssertEqual(L.reading.maxY, L.frame.maxY - 14, accuracy: 0.5)
            XCTAssertTrue(L.reading.minX >= L.frame.minX + 12 && L.reading.maxX <= L.frame.maxX - 12)
            XCTAssertEqual(L.film.maxY, L.reading.minY - 8); XCTAssertEqual(L.callout.maxY, L.film.minY - 8)
            XCTAssertEqual(h == .right ? L.meter.minX - L.frame.minX : L.frame.maxX - L.meter.maxX, 10)
        }
        // A phone on its side: the readout along the picture's top beside the meter, the film rail and the toast under it.
        let side = layout("phone sideways 874x402", .right)
        XCTAssertEqual(side.reading.minY, side.status.maxY); XCTAssertEqual(side.reading.minX, side.meter.maxX + 12)
        XCTAssertEqual(side.film.minY, side.reading.maxY + 8); XCTAssertEqual(side.callout.minY, side.film.maxY + 8)
    }
    /// The open Duo keeps the pill, the readout and the meter off the fold, on the picture's side away from the dial.
    func testTheOpenDuoKeepsTheReadingsOffTheFold() {
        let s = Self.screens[5]
        for h in [Hand.right, .left] {
            let L = CameraLayout.resolve(size: s.size, safe: s.safe, fold: s.fold, cutouts: s.cutouts, hand: h)
            for r in [L.status, L.reading, L.meter, L.callout, L.film] { XCTAssertFalse(r.intersects(s.fold!), "\(h) \(r)") }
            XCTAssertEqual(L.reading.midX < s.size.width / 2, h == .right)
        }
    }
}
