import XCTest
import CoreGraphics
import LatitudeKit
@testable import Latitude2

final class DropLayoutTests: XCTestCase {
    private func safeRect(_ phone: (name: String, size: CGSize, safe: Insets)) -> CGRect {
        CGRect(x: phone.safe.left, y: phone.safe.top, width: phone.size.width - phone.safe.left - phone.safe.right,
               height: phone.size.height - phone.safe.top - phone.safe.bottom)
    }

    /// At rest: the bead (at least 64 pt) under the thumb, the corners at the top, all inside the safe area and clear of the centre.
    func testDropFitsEveryPhone() {
        for phone in PopLayoutTests.phones {
            let size = phone.size, safe = safeRect(phone), centre = CGPoint(x: size.width / 2, y: size.height / 2)
            let right = DropLayout.resolve(size: size, safe: phone.safe, hand: .right, place: nil)
            let left = DropLayout.resolve(size: size, safe: phone.safe, hand: .left, place: nil)
            for (hand, l) in [("right", right), ("left", left)] {
                let tag = "\(phone.name) \(hand)"
                XCTAssertGreaterThanOrEqual(l.bead.width, 64, tag)
                XCTAssertEqual(l.bead.width, l.bead.height, tag)
                for (name, r) in [("bead", l.bead), ("settings", l.settings), ("pro", l.pro), ("reset", l.reset)] {
                    XCTAssertGreaterThanOrEqual(r.width, 44, "\(tag) \(name)")
                    XCTAssertGreaterThanOrEqual(r.height, 44, "\(tag) \(name)")
                    XCTAssertTrue(safe.contains(r), "\(tag) \(name) \(r)")
                    XCTAssertFalse(r.contains(centre), "\(tag) \(name) over the centre")
                }
                XCTAssertTrue(safe.contains(l.caption), tag)
                XCTAssertFalse(l.caption.intersects(l.bead), tag)
                XCTAssertFalse(l.settings.intersects(l.pro) || l.reset.intersects(l.pro) || l.reset.intersects(l.settings), tag)
                XCTAssertLessThan(l.reset.maxY, size.height / 4, tag)
                // The thumb's half of the foot.
                XCTAssertGreaterThan(l.bead.minY, size.height / 2, tag)
                XCTAssertLessThan(l.settings.maxY, size.height / 4, tag)
                XCTAssertLessThan(l.pro.maxY, size.height / 4, tag)
            }
            XCTAssertGreaterThan(right.bead.midX, size.width / 2, phone.name)
            // The left hand mirrors.
            for (name, a, b) in [("bead", left.bead, right.bead), ("settings", left.settings, right.settings), ("pro", left.pro, right.pro)] {
                XCTAssertEqual(a.minX, size.width - b.maxX, accuracy: 0.001, "\(phone.name) \(name)")
                XCTAssertEqual(a.minY, b.minY, accuracy: 0.001, "\(phone.name) \(name)")
            }
        }
    }

    /// A place dragged anywhere, or remembered from another screen, is clamped inside the safe area, clear of the corners and the
    /// home indicator.
    func testThePlaceIsClamped() {
        for phone in PopLayoutTests.phones {
            let safe = safeRect(phone)
            for place in [CGPoint(x: -1, y: -1), CGPoint(x: 2, y: 2), CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 0), CGPoint(x: 0.5, y: 0.999)] {
                for hand in [Hand.right, .left] {
                    let l = DropLayout.resolve(size: phone.size, safe: phone.safe, hand: hand, place: place)
                    let tag = "\(phone.name) \(place)"
                    XCTAssertTrue(safe.contains(l.bead), tag)
                    XCTAssertTrue(safe.contains(l.caption), tag)
                    XCTAssertFalse(l.bead.intersects(l.settings) || l.bead.intersects(l.pro) || l.bead.intersects(l.reset), tag)
                    XCTAssertLessThanOrEqual(l.caption.maxY, phone.size.height - max(phone.safe.bottom, 12), tag)
                }
            }
            // A place in the open stays where it was left, as a fraction of the screen.
            let mid = DropLayout.resolve(size: phone.size, safe: phone.safe, hand: .right, place: CGPoint(x: 0.5, y: 0.6))
            XCTAssertEqual(mid.bead.midX, phone.size.width * 0.5, accuracy: 0.001)
            XCTAssertEqual(mid.bead.midY, phone.size.height * 0.6, accuracy: 0.001)
            let back = DropLayout.fraction(CGPoint(x: mid.bead.midX, y: mid.bead.midY), size: phone.size)
            XCTAssertEqual(back.x, 0.5, accuracy: 0.0001)
            XCTAssertEqual(back.y, 0.6, accuracy: 0.0001)
        }
    }

    /// The band: from the bead at its home, or from any corner it can be dragged to, its arc, its knob at both ends and the inner
    /// beads are on the screen and clear of the corners; beads at least 44 pt and apart; at home, nothing over the picture's centre.
    func testTheBandStaysOnScreen() {
        for phone in PopLayoutTests.phones {
            let size = phone.size, safe = safeRect(phone), centre = CGPoint(x: size.width / 2, y: size.height / 2)
            for hand in [Hand.right, .left] {
                for place in [nil, CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 1)] {
                    let l = DropLayout.resolve(size: size, safe: phone.safe, hand: hand, place: place)
                    for count in [1, 5, 6] {
                        let b = DropBand.resolve(centre: CGPoint(x: l.bead.midX, y: l.bead.midY), size: size, safe: phone.safe, hand: hand, count: count)
                        let tag = "\(phone.name) \(hand) \(String(describing: place)) \(count)"
                        XCTAssertEqual(b.beads.count, count, tag)
                        XCTAssertEqual(b.anchor, CGPoint(x: l.bead.midX, y: l.bead.midY), "\(tag): no shift, the knob is the bead")
                        XCTAssertTrue(safe.contains(b.frame), "\(tag) \(b.frame) outside \(safe)")
                        XCTAssertFalse(b.frame.intersects(l.settings) || b.frame.intersects(l.pro) || b.frame.intersects(l.reset), tag)
                        for s in [-DropBand.reach, 0, DropBand.reach] { XCTAssertTrue(safe.contains(b.knob(along: s)), tag) }
                        for r in b.beads { XCTAssertGreaterThanOrEqual(r.width, 44, tag); XCTAssertGreaterThanOrEqual(r.height, 44, tag) }
                        // Round targets: their circles stay apart.
                        func apart(_ a: CGRect, _ b: CGRect) -> Bool { hypot(a.midX - b.midX, a.midY - b.midY) >= (a.width + b.width) / 2 }
                        for (i, r) in b.beads.enumerated() {
                            for o in b.beads[(i + 1)...] { XCTAssertTrue(apart(r, o), tag) }
                            XCTAssertTrue(apart(r, b.knob(along: 0)), tag)
                        }
                        if place == nil {
                            XCTAssertFalse(b.knob(along: 0).contains(centre), tag)
                            for r in b.beads { XCTAssertFalse(r.contains(centre), tag) }
                        }
                    }
                }
            }
        }
    }

    /// The band runs along the thumb's arc: for the right hand from lower left to upper right, the beads inward (toward the thumb);
    /// the left hand mirrors it. EV is the first bead, the lowest.
    func testTheBandMirrorsForTheLeftHand() {
        let phone = PopLayoutTests.phones[2]
        let r = DropBand.resolve(centre: CGPoint(x: 150, y: 600), size: phone.size, safe: phone.safe, hand: .right, count: 5)
        let l = DropBand.resolve(centre: CGPoint(x: phone.size.width - 150, y: 600), size: phone.size, safe: phone.safe, hand: .left, count: 5)
        let rUp = r.knob(along: DropBand.reach), lUp = l.knob(along: DropBand.reach)
        XCTAssertGreaterThan(rUp.midX, r.knob(along: 0).midX)
        XCTAssertLessThan(rUp.midY, r.knob(along: 0).midY)
        XCTAssertLessThan(lUp.midX, l.knob(along: 0).midX)
        XCTAssertLessThan(lUp.midY, l.knob(along: 0).midY)
        XCTAssertGreaterThan(r.beads[0].midY, r.beads[4].midY)
        XCTAssertGreaterThan(r.beads[2].midX, r.knob(along: 0).midX)   // inward: toward the thumb
        XCTAssertLessThan(l.beads[2].midX, l.knob(along: 0).midX)
        XCTAssertEqual(l.anchor.x, phone.size.width - r.anchor.x, accuracy: 0.001)
        for (a, b) in zip(l.beads, r.beads) { XCTAssertEqual(a.midX, phone.size.width - b.midX, accuracy: 0.001) }
    }

    /// Sliding along the arc sets a stop every 16 pt of arc, right for more, held to the arc's ends; inward past the threshold picks the
    /// nearest bead, and back out the count starts again from there. Opening sets nothing.
    func testTheTrackSetsAndPicks() {
        for hand in [Hand.right, .left] {
            let anchor = CGPoint(x: 220, y: 600)
            var t = DropTrack(anchor: anchor, hand: hand, finger: anchor, picked: 1)
            func at(_ s: CGFloat, in depth: CGFloat = 0) -> CGPoint { DropBand.point(from: anchor, hand: hand, along: s, depth: depth) }
            XCTAssertFalse(t.acted)
            XCTAssertEqual(t.update(at(15), count: 5).step, 0, "\(hand)")
            XCTAssertFalse(t.acted)
            XCTAssertEqual(t.update(at(16.5), count: 5).step, 1, "\(hand)")
            XCTAssertTrue(t.acted)
            XCTAssertEqual(t.update(at(50), count: 5).step, 2, "\(hand)")
            XCTAssertEqual(t.update(at(-20), count: 5).step, -4, "\(hand)")
            XCTAssertEqual(t.update(at(500), count: 5).step, 7, "\(hand): held to the arc's end, six stops")
            XCTAssertEqual(t.update(at(300), count: 5).step, 0, "\(hand): past the end, nothing more")
            XCTAssertLessThan(at(16).y, anchor.y, "\(hand): more is up the arc")
            // Inward: the nearest bead is picked once; no stops while there.
            var r = t.update(at(DropBand.offset(0, count: 5) * DropBand.radius, in: DropBand.inward + 1), count: 5)
            XCTAssertEqual(r.step, 0); XCTAssertEqual(r.pick, 0)
            XCTAssertNil(t.update(at(DropBand.offset(0, count: 5) * DropBand.radius + 3, in: DropBand.inward + 20), count: 5).pick)
            XCTAssertEqual(t.update(at(0, in: DropBand.inward + 10), count: 5).pick, 2)
            // Back out: counting starts where it came out.
            r = t.update(at(10), count: 5)
            XCTAssertEqual(r.step, 0); XCTAssertTrue(r.rebased)
            XCTAssertEqual(t.update(at(26.5), count: 5).step, 1)
            // A finger off the knob as the band opens (it was held on screen): counting starts where the finger is.
            var off = DropTrack(anchor: anchor, hand: hand, finger: at(40), picked: 0)
            XCTAssertEqual(off.update(at(40), count: 1).step, 0)
            XCTAssertEqual(off.update(at(56.5), count: 1).step, 1)
            // Auto has one bead: inward picks nothing new.
            var auto = DropTrack(anchor: anchor, hand: hand, finger: anchor, picked: 0)
            XCTAssertNil(auto.update(at(60, in: 80), count: 1).pick)
            XCTAssertEqual(auto.picked, 0)
        }
    }

    /// The band opens with its knob under the thumb wherever the bead may be, and a thumb put on any bead it draws picks that bead
    /// without setting a stop: straight on, or slid in from the knob and round the inner arc.
    func testAFingerOnADrawnBeadPicksIt() {
        for phone in PopLayoutTests.phones {
            for hand in [Hand.right, .left] {
                for place in [nil, CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 1), CGPoint(x: 0.5, y: 0.5)] {
                    let l = DropLayout.resolve(size: phone.size, safe: phone.safe, hand: hand, place: place)
                    let finger = CGPoint(x: l.bead.midX + 3, y: l.bead.midY - 4)   // a thumb lands a little off centre
                    for count in [1, 5, 6] {
                        let tag = "\(phone.name) \(hand) \(String(describing: place)) \(count)"
                        let band = DropBand.resolve(centre: finger, size: phone.size, safe: phone.safe, hand: hand, count: count)
                        // Under the thumb; at the clamp's edge a thumb landed off the bead's centre may sit up to that far from it.
                        XCTAssertLessThanOrEqual(hypot(band.anchor.x - finger.x, band.anchor.y - finger.y), 5.001, tag)
                        for (i, bead) in band.beads.enumerated() {
                            let first = (i + 1) % count
                            var t = DropTrack(anchor: band.anchor, hand: hand, finger: finger, picked: first)
                            let r = t.update(CGPoint(x: bead.midX, y: bead.midY), count: count)
                            XCTAssertEqual(r.step, 0, "\(tag) bead \(i)")
                            XCTAssertEqual(t.picked, i, "\(tag) bead \(i)")
                            if count > 1 { XCTAssertEqual(r.pick, i, "\(tag) bead \(i)") }
                            // Slid: straight in from the knob to the beads' arc, then round it to the bead. No stop on the way.
                            var slid = DropTrack(anchor: band.anchor, hand: hand, finger: finger, picked: first)
                            let s = DropBand.offset(i, count: count) * DropBand.radius
                            var steps = 0
                            for k in 0...20 { steps += slid.update(DropBand.point(from: band.anchor, hand: hand, along: 0, depth: DropBand.beadInset * CGFloat(k) / 20), count: count).step }
                            for k in 0...20 { steps += slid.update(DropBand.point(from: band.anchor, hand: hand, along: s * CGFloat(k) / 20, depth: DropBand.beadInset), count: count).step }
                            XCTAssertEqual(steps, 0, "\(tag) bead \(i)")
                            XCTAssertEqual(slid.picked, i, "\(tag) bead \(i)")
                        }
                    }
                }
            }
        }
    }

    /// A thumb slid in a straight line from the knob to any bead picks it and leaves the setting it was on where it was: the stops the
    /// slide set on the way in are taken back. At a wall only what the value really took is taken back.
    func testAStraightSlideToABeadLeavesNoStop() {
        for phone in PopLayoutTests.phones {
            for hand in [Hand.right, .left] {
                for place in [nil, CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 1)] {
                    let l = DropLayout.resolve(size: phone.size, safe: phone.safe, hand: hand, place: place)
                    let finger = CGPoint(x: l.bead.midX, y: l.bead.midY)
                    for count in [5, 6] {
                        let band = DropBand.resolve(centre: finger, size: phone.size, safe: phone.safe, hand: hand, count: count)
                        for (i, bead) in band.beads.enumerated() {
                            let tag = "\(phone.name) \(hand) \(String(describing: place)) \(count) bead \(i)"
                            var t = DropTrack(anchor: band.anchor, hand: hand, finger: finger, picked: (i + 1) % count)
                            var value = 0, picked = false
                            for k in 1...40 {
                                let p = CGPoint(x: finger.x + (bead.midX - finger.x) * CGFloat(k) / 40, y: finger.y + (bead.midY - finger.y) * CGFloat(k) / 40)
                                let r = t.update(p, count: count)
                                if !picked { value += r.undo }        // the old setting, before the pick
                                if r.pick != nil { picked = true }
                                if !picked { value += r.step; t.applied(r.step) }
                            }
                            XCTAssertTrue(picked, tag)
                            XCTAssertEqual(t.picked, i, tag)
                            XCTAssertEqual(value, 0, "\(tag): stops left on the old setting")
                        }
                    }
                }
            }
        }
        // At a wall: three stops asked on the way in, one taken; going in takes back one.
        let anchor = CGPoint(x: 220, y: 600)
        var t = DropTrack(anchor: anchor, hand: .right, finger: anchor, picked: 0)
        let out = t.update(DropBand.point(from: anchor, hand: .right, along: 50, depth: 30), count: 5)
        XCTAssertEqual(out.step, 3)
        t.applied(1)
        XCTAssertEqual(t.update(DropBand.point(from: anchor, hand: .right, along: 50, depth: 60), count: 5).undo, -1)
        // Stops set along the arc itself are kept.
        var kept = DropTrack(anchor: anchor, hand: .right, finger: anchor, picked: 0)
        XCTAssertEqual(kept.update(DropBand.point(from: anchor, hand: .right, along: 33, depth: 4), count: 5).step, 2)
        kept.applied(2)
        XCTAssertEqual(kept.update(DropBand.point(from: anchor, hand: .right, along: 33, depth: 60), count: 5).undo, 0)
    }

    /// In auto the band sets EV only; in Pro EV, shutter, aperture (only where the lens's varies), ISO, focus and WB, in that order.
    func testTheSettings() {
        XCTAssertEqual(DropBand.settings(pro: false, aperture: true), [.ev])
        XCTAssertEqual(DropBand.settings(pro: true, aperture: false), [.ev, .key(.shutter), .key(.iso), .key(.focus), .key(.whiteBalance)])
        XCTAssertEqual(DropBand.settings(pro: true, aperture: true), [.ev, .key(.shutter), .key(.aperture), .key(.iso), .key(.focus), .key(.whiteBalance)])
        XCTAssertLessThanOrEqual(DropBand.settings(pro: true, aperture: true).count, DropBand.slots)
        // A setting no longer offered (Pro off, or aperture on a fixed lens) falls back to EV; the one picked is kept where it is offered.
        XCTAssertEqual(DropBand.ruled(.key(.iso), pro: false, aperture: true), .ev)
        XCTAssertEqual(DropBand.ruled(.key(.iso), pro: true, aperture: false), .key(.iso))
        XCTAssertEqual(DropBand.ruled(.key(.aperture), pro: true, aperture: true), .key(.aperture))
        XCTAssertEqual(DropBand.ruled(.key(.aperture), pro: true, aperture: false), .ev)
        XCTAssertEqual(DropBand.index(of: .key(.focus), pro: true, aperture: false), 3)
        XCTAssertEqual(DropBand.index(of: .key(.focus), pro: true, aperture: true), 4)
        XCTAssertEqual(DropBand.index(of: .key(.focus), pro: false, aperture: true), 0)
    }

    /// The bead's place is kept as a fraction of the screen, nil until it is moved.
    func testThePlaceIsRemembered() {
        let saved = Preferences.defaults
        Preferences.defaults = UserDefaults(suiteName: "DropLayoutTests")!
        Preferences.defaults.removePersistentDomain(forName: "DropLayoutTests")
        defer { Preferences.defaults = saved }
        XCTAssertNil(Preferences.dropPlace)
        Preferences.dropPlace = CGPoint(x: 0.25, y: 0.75)
        XCTAssertEqual(Preferences.dropPlace, CGPoint(x: 0.25, y: 0.75))
    }
}
