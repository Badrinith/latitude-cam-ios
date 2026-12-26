import LatitudeKit
import XCTest
@testable import Latitude2

/// The always-true rules, on every screen and for either hand.
final class FilmLayoutTests: XCTestCase {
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
        for s in screens { for hand in [Hand.right, .left] { for wide in [false, true] { for long in [4.0 / 3, 16.0 / 9] {
            let l = FilmLayout.resolve(size: s.size, safe: s.safe, wide: wide, long: long, hand: hand, fold: s.fold), p = l.picture
            let what = "\(s.name) \(hand) wide \(wide) long \(long): \(l)", all = CGRect(origin: .zero, size: s.size)
            XCTAssertEqual(p.width / p.height, wide ? long : 1 / long, accuracy: 0.001, what)
            XCTAssertGreaterThan(min(p.width, p.height), 130, what)
            for r in [l.print, p, l.band] {
                XCTAssertTrue(all.insetBy(dx: -0.01, dy: -0.01).contains(r), what)
                if let fold = s.fold { XCTAssertFalse(r.intersects(fold), what) }
            }
            XCTAssertGreaterThanOrEqual(l.print.minY, p.maxY - 0.01, what); XCTAssertTrue(l.base.contains(l.print.intersection(l.base)) && l.base.maxY >= l.print.maxY - 0.01, what); XCTAssertFalse(l.band.intersects(p.union(l.print)), what)
            // On the open Duo sideways the controls stand between the picture and the button.
            XCTAssertEqual(l.turn, s.size.width > s.size.height ? 90 : 0, what); XCTAssertEqual(l.flips, l.turn != 0 && hand == .right, what)      // pulled out, they lie over the picture
            XCTAssertEqual(l.lying.pitch, l.pitch, accuracy: 0.001, what)
            if l.turn != 0 { XCTAssertGreaterThan(l.band.height, 500, what); XCTAssertEqual(l.band.midX > p.midX, hand == .right, what); XCTAssertEqual(l.shutter.x > l.band.midX, hand == .right, what) }
            else { XCTAssertLessThanOrEqual(p.maxY, l.band.minY, what) }
            XCTAssertGreaterThanOrEqual(l.hole.width, 44, what); XCTAssertGreaterThanOrEqual(l.hole.height, 44, what)

            // Nothing round the button lies on the film, on another key, or off the screen: a finger on the film never finds the shutter.
            func round(_ c: CGPoint, _ d: CGFloat) -> CGRect { CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d) }
            let shutter = round(l.shutter, 82 * l.scale), keys = [FilmLayout.Key.auto, .all, .last, .flip, .films].map { round(l.place($0), 44) }
            XCTAssertGreaterThanOrEqual(min(l.mode.width, l.mode.height), 44, what); XCTAssertGreaterThanOrEqual(max(l.mode.width, l.mode.height), 88, what)
            for (i, k) in (keys + [shutter, l.mode]).enumerated() {
                XCTAssertTrue(all.contains(k), "\(what) key \(i) \(k)"); XCTAssertFalse(k.intersects(l.band), "\(what) key \(i)"); XCTAssertFalse(k.intersects(p), what)
                XCTAssertLessThanOrEqual(k.maxY, s.size.height - s.safe.bottom, "\(what) key \(i)")
                for b in s.blocked { XCTAssertFalse(k.intersects(b), "\(what) key \(i)") }
                for other in (keys + [shutter, l.mode]).dropFirst(i + 1) { XCTAssertFalse(k.intersects(other), "\(what) key \(i)") }
            }
            // Looking back at a photograph: the way back is on its corner, or in the column at the thumb, clear of the words there.
            let back = round(l.place(.back), 44), away = round(l.place(.bin), 44), words = [FilmLayout.Key.edit, .roll].map { CGRect(x: l.place($0).x - 32, y: l.place($0).y - 22, width: 64, height: 44) }
            XCTAssertTrue(all.contains(back), what); XCTAssertEqual(p.contains(back), !l.isColumn, what)
            for b in s.blocked + [shutter, l.band] { XCTAssertFalse(back.intersects(b), "\(what) back"); XCTAssertFalse(away.intersects(b), "\(what) bin") }
            XCTAssertTrue(all.contains(away), what); XCTAssertFalse(back.intersects(away), what); XCTAssertFalse(away.intersects(keys[3]) || away.intersects(p), what)
            // Both are round, and so are the words' ends.
            for w in words { for k in [back, away] { let x = min(max(k.midX, w.minX + 22), w.maxX - 22); XCTAssertGreaterThan(hypot(k.midX - x, k.midY - w.midY), 48, what) } }
            let mirror = round(l.mirror, 44)      // over the button for a selfie
            XCTAssertTrue(all.contains(mirror), "\(what) mirror")
            for b in s.blocked + keys + [shutter, l.mode, l.band, p] { XCTAssertFalse(mirror.intersects(b), "\(what) mirror \(mirror) \(b)") }
            for j in 0..<6 {     // the bead on every lens
                let a = LensRing.angle(Double(j), of: 6) * .pi / 180, bead = round(CGPoint(x: l.shutter.x + l.lensRadius * sin(a), y: l.shutter.y - l.lensRadius * cos(a)), 40)
                XCTAssertFalse(bead.intersects(l.band), "\(what) lens \(j)"); XCTAssertTrue(all.contains(bead), "\(what) lens \(j)")
                XCTAssertFalse(bead.intersects(l.mode), "\(what) lens \(j)")
                for k in keys { XCTAssertGreaterThan(hypot(k.midX - bead.midX, k.midY - bead.midY), 40, "\(what) lens \(j)") }
            }
            if s.size.width > 600 { XCTAssertEqual(l.shutter.x > s.size.width / 2, hand == .right, what) }      // at the thumb on the open Duo
        } } } }
    }

    func testTheApprovedPhone() {
        let l = FilmLayout.resolve(size: CGSize(width: 440, height: 956), safe: Insets(top: 62, bottom: 34), wide: false, hand: .right)
        XCTAssertEqual(l.picture.integral, CGRect(x: 6, y: 58, width: 428, height: 571)); XCTAssertEqual(l.shutter, CGPoint(x: 220, y: 862)); XCTAssertEqual(l.per, 6)
        for (size, safe) in [(CGSize(width: 669, height: 951), Insets(top: 82, bottom: 34)), (CGSize(width: 951, height: 669), Insets(bottom: 34, right: 84))] {
            XCTAssertEqual(FilmLayout.resolve(size: size, safe: safe, wide: false, hand: .right).per, 10)      // all nineteen in two rows on the open Duo
        }
        XCTAssertEqual(l.band.minY, 662, accuracy: 1); XCTAssertEqual(l.band.height, 88)
    }
}
