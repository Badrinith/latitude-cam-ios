import LatitudeKit
import XCTest
@testable import Latitude2

/// The always-true rules, on every screen and in every hold.
final class BarrelLayoutTests: XCTestCase {
    private struct Screen { var name: String, size: CGSize, safe: Insets, blocked: [CGRect] = [], fold: CGRect? = nil }
    private let screens = [
        Screen(name: "18 Pro Max", size: CGSize(width: 440, height: 956), safe: Insets(top: 62, bottom: 34)),
        Screen(name: "18 Pro", size: CGSize(width: 402, height: 874), safe: Insets(top: 62, bottom: 34)),
        Screen(name: "SE", size: CGSize(width: 375, height: 667), safe: Insets(top: 20)),
        Screen(name: "mini", size: CGSize(width: 375, height: 812), safe: Insets(top: 50, bottom: 34)),
        Screen(name: "closed Duo", size: CGSize(width: 461, height: 678), safe: Insets(bottom: 34, right: 84)),
        Screen(name: "closed Duo, tall", size: CGSize(width: 466, height: 951), safe: Insets(top: 62, bottom: 34)),
        Screen(name: "open sideways", size: CGSize(width: 951, height: 669), safe: Insets(bottom: 34, right: 84), blocked: [CGRect(x: 879, y: 0, width: 72, height: 132)]),
        Screen(name: "open sideways, strip on top", size: CGSize(width: 951, height: 669), safe: Insets(top: 82, bottom: 34)),
        Screen(name: "open upright", size: CGSize(width: 669, height: 951), safe: Insets(top: 82, bottom: 34)),
        Screen(name: "half open upright", size: CGSize(width: 669, height: 951), safe: Insets(top: 82, bottom: 34), fold: CGRect(x: 0, y: 466, width: 669, height: 20)),
        Screen(name: "half open sideways", size: CGSize(width: 951, height: 669), safe: Insets(top: 82, bottom: 34), fold: CGRect(x: 466, y: 0, width: 20, height: 669)),
    ]

    func testTheRulesHoldEverywhere() {
        for s in screens { for hand in [Hand.right, .left] { for degrees in [0.0, 90, -90] { for wide in [false, true] {
            let l = BarrelLayout.resolve(size: s.size, safe: s.safe, wide: wide, hand: hand, degrees: degrees, fold: s.fold)
            let what = "\(s.name) \(hand) \(degrees) wide \(wide): \(l)", all = CGRect(origin: .zero, size: s.size)
            for p in [l.picture, l.panelPicture] {
                XCTAssertEqual(p.width / p.height, wide ? 4.0 / 3 : 0.75, accuracy: 0.001, what)
                XCTAssertGreaterThan(min(p.width, p.height), 130, what)
                XCTAssertTrue(all.contains(p), what); XCTAssertGreaterThanOrEqual(p.minY, s.safe.top, what)
                if let fold = s.fold { XCTAssertFalse(p.intersects(fold), what) }
            }
            for r in [l.deck, l.panel] {
                XCTAssertTrue(all.contains(r), what); XCTAssertLessThanOrEqual(r.maxY, s.size.height - s.safe.bottom, what)
                for b in s.blocked { XCTAssertFalse(r.intersects(b), what) }
            }
            XCTAssertFalse(l.deck.intersects(l.picture), what)
            if s.size.width > 600 { XCTAssertEqual(l.deck.midX > s.size.width / 2, hand == .right, what) }      // at the thumb on the open Duo
            XCTAssertFalse(l.panel.intersects(l.panelPicture), what)
        } } } }
    }

    func testTheApprovedPhone() {
        let l = BarrelLayout.resolve(size: CGSize(width: 440, height: 956), safe: Insets(top: 62, bottom: 34), wide: false, hand: .right)
        XCTAssertEqual(l.picture.integral, CGRect(x: 0, y: 62, width: 440, height: 587)); XCTAssertEqual(l.deck, CGRect(x: 0, y: 653, width: 440, height: 269))
    }

    func testTheDecksKeysAre44AndNeverOverlap() {
        for width in [440.0, 402, 377, 375, 372, 288] { for lenses in [2, 4, 6] {
            let d = DeckLayout(width: width, lenses: lenses), what = "\(width) with \(lenses)"
            let keys = [d.pro, d.lens, d.options, d.values, d.roll, d.shutter, d.film]
            for (i, a) in keys.enumerated() {
                XCTAssertGreaterThanOrEqual(min(a.width, a.height), 44, what)
                XCTAssertTrue(CGRect(x: 0, y: 0, width: width, height: DeckLayout.height(width)).contains(a), "\(what): \(a)")
                for b in keys[(i + 1)...] { XCTAssertFalse(a.intersects(b), "\(what): \(a) \(b)") }
            }
            XCTAssertGreaterThanOrEqual(d.values.width / 5, 44, what)
            for set in [[ControlKey.shutter], [.exposure], [.focus], [.tint, .whiteBalance]] {
                let rings = set.map(d.ring)
                for (i, r) in rings.enumerated() {
                    XCTAssertGreaterThanOrEqual(r.height, 44, what); XCTAssertTrue(d.window.contains(r), what); if set != [.exposure] { XCTAssertGreaterThanOrEqual(r.minY, d.values.maxY, what) }; XCTAssertLessThanOrEqual(r.maxY, d.shutter.minY, what)
                    for b in rings[(i + 1)...] { XCTAssertFalse(r.intersects(b), what) }
                }
            }
        } }
    }
}
