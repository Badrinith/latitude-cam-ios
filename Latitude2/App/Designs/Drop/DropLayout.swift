import CoreGraphics
import LatitudeKit

/// Where Drop's parts go at rest on an upright phone. The picture fills the screen; the bead sits under the thumb (low on the hand's
/// side) until it is dragged elsewhere, its frame count just under it. Settings and PRO sit in the top corners, PRO on the hand's side
/// with Pro's reset beside it.
/// The left hand mirrors it. y grows downward.
struct DropLayout: Equatable {
    let bead, caption, settings, pro, reset: CGRect

    static let beadSize: CGFloat = 76
    static let margin: CGFloat = 12
    static let corner: CGFloat = 44
    static let proWidth: CGFloat = 56
    static let captionWidth: CGFloat = 180
    static let captionHeight: CGFloat = 20

    /// `place` is where the bead was left, as a fraction of the screen (nil: its home); either way it is clamped.
    static func resolve(size: CGSize, safe: Insets, hand: Hand, place: CGPoint?) -> DropLayout {
        let wanted = place.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) } ?? home(size: size, safe: safe, hand: hand)
        let c = clamp(wanted, size: size, safe: safe, hand: hand), r = beadSize / 2
        let bead = CGRect(x: c.x - r, y: c.y - r, width: beadSize, height: beadSize)
        let x = min(max(c.x - captionWidth / 2, safe.left + margin), size.width - safe.right - margin - captionWidth)
        let caption = CGRect(x: x, y: bead.maxY + 2, width: captionWidth, height: captionHeight)
        let top = safe.top + 8
        let settings = CGRect(x: safe.left + margin, y: top, width: corner, height: corner)
        let pro = CGRect(x: size.width - safe.right - margin - proWidth, y: top, width: proWidth, height: corner)
        let reset = CGRect(x: pro.minX - 8 - corner, y: top, width: corner, height: corner)
        guard hand == .left else { return DropLayout(bead: bead, caption: caption, settings: settings, pro: pro, reset: reset) }
        func m(_ r: CGRect) -> CGRect { CGRect(x: size.width - r.maxX, y: r.minY, width: r.width, height: r.height) }
        return DropLayout(bead: bead, caption: caption, settings: m(settings), pro: m(pro), reset: m(reset))
    }

    /// Where the thumb rests: 140 pt in from the hand's edge, 150 pt above the foot (then clamped, so the band fits round it).
    static func home(size: CGSize, safe: Insets, hand: Hand) -> CGPoint {
        let y = size.height - foot(safe) - 150
        return CGPoint(x: hand == .right ? size.width - safe.right - 140 : safe.left + 140, y: y)
    }

    /// Clear of the home indicator: the bottom inset (at least 12 pt) and 8 pt more.
    static func foot(_ safe: Insets) -> CGFloat { max(safe.bottom, 12) + 8 }

    /// The bead's centre kept inside the safe area, below the corners, with room under it for its caption, and where the band opened
    /// on it fits whole: so the band always opens with its knob under the thumb.
    static func clamp(_ c: CGPoint, size: CGSize, safe: Insets, hand: Hand) -> CGPoint {
        let r = beadSize / 2, area = DropBand.area(size: size, safe: safe), f = DropBand.footprint(hand)
        let minX = max(safe.left + margin + r, area.minX - f.minX), maxX = min(size.width - safe.right - margin - r, area.maxX - f.maxX)
        let minY = max(safe.top + 8 + corner + 8 + r, area.minY - f.minY)
        let maxY = min(size.height - foot(safe) - captionHeight - 2 - r, area.maxY - f.maxY)
        return CGPoint(x: min(max(c.x, minX), maxX), y: min(max(c.y, minY), maxY))
    }

    /// A centre as the fraction of the screen it is kept as, so it carries to another screen size.
    static func fraction(_ c: CGPoint, size: CGSize) -> CGPoint {
        CGPoint(x: c.x / max(size.width, 1), y: c.y / max(size.height, 1))
    }
}

/// What the band sets: exposure compensation, or one of Pro's keys.
enum DropSetting: Hashable { case ev, key(ControlKey) }

/// The band a held bead stretches into: a thick arc along the thumb's sweep, round a pivot below and toward the hand. The knob (the
/// bead) rides the arc; the setting beads lie on an inner arc, toward the thumb. Slid along the arc it sets a stop every `pitch` of
/// arc, right (up the arc) for more; slid inward past `inward` it picks the nearest bead. It opens with its knob under the thumb: the
/// bead's clamp keeps the bead where it fits.
struct DropBand: Equatable {
    let anchor: CGPoint     // the knob at the start: under the thumb
    let hand: Hand
    let beads: [CGRect]

    static let radius: CGFloat = 200
    static let tilt: CGFloat = 75 * .pi / 180  // the pivot's way from the knob: 75° below level, toward the hand
    static let thickness: CGFloat = 72
    static let reach: CGFloat = 96            // the arc each side of the knob's start: the gesture's range, six stops
    static let knobSize: CGFloat = DropLayout.beadSize
    static let beadSize: CGFloat = 44
    static let beadInset: CGFloat = 66        // the beads' arc inside the band's
    static let spacing: CGFloat = 22 * .pi / 180
    static let inward: CGFloat = 42           // past the band's inner edge (36), short of the beads (44)
    static let near: CGFloat = 12             // on the arc: stops set from here on toward the beads are taken back on going in
    static let pitch: CGFloat = 16
    static let slots = 6                      // room is kept for Pro's six beads, so the band does not change as Pro or the lens does

    /// Pro's keys after EV, aperture only where the lens's varies (`ControlsModel.proKeys`).
    static let proKeys: [ControlKey] = [.shutter, .aperture, .iso, .focus, .whiteBalance]
    /// EV in auto; in Pro EV and the keys offered. `aperture`: the lens's aperture varies.
    static func settings(pro: Bool, aperture: Bool) -> [DropSetting] {
        pro ? [.ev] + ControlsModel.proKeys(proKeys, apertureVaries: aperture).map(DropSetting.key) : [.ev]
    }
    /// The setting used: the one picked while it is offered, else EV.
    static func ruled(_ s: DropSetting, pro: Bool, aperture: Bool) -> DropSetting { settings(pro: pro, aperture: aperture).contains(s) ? s : .ev }
    static func index(of s: DropSetting, pro: Bool, aperture: Bool) -> Int { settings(pro: pro, aperture: aperture).firstIndex(of: s) ?? 0 }

    /// Bead `i` of `count`'s angle from the knob's, in radians toward more.
    static func offset(_ i: Int, count: Int) -> CGFloat { (CGFloat(i) - CGFloat(count - 1) / 2) * spacing }

    /// +1 when more turns the angle up (the right hand's sweep), -1 when it turns it down (the left's).
    static func sign(_ hand: Hand) -> CGFloat { hand == .right ? 1 : -1 }
    static func pivot(_ at: CGPoint, hand: Hand) -> CGPoint {
        CGPoint(x: at.x + sign(hand) * radius * cos(tilt), y: at.y + radius * sin(tilt))
    }
    /// The point `s` of arc (measured at `radius`) toward more from `from`, `depth` in toward the pivot.
    static func point(from: CGPoint, hand: Hand, along s: CGFloat, depth: CGFloat) -> CGPoint {
        let p = pivot(from, hand: hand), a = atan2(from.y - p.y, from.x - p.x) + sign(hand) * s / radius, r = radius - depth
        return CGPoint(x: p.x + r * cos(a), y: p.y + r * sin(a))
    }

    static func at(_ anchor: CGPoint, hand: Hand, count: Int) -> DropBand {
        let beads = (0..<count).map { i -> CGRect in
            let c = point(from: anchor, hand: hand, along: offset(i, count: count) * radius, depth: beadInset)
            return CGRect(x: c.x - beadSize / 2, y: c.y - beadSize / 2, width: beadSize, height: beadSize)
        }
        return DropBand(anchor: anchor, hand: hand, beads: beads)
    }

    /// Where the band may lie: inside the safe area, 8 pt in, under the corners, clear of the home indicator.
    static func area(size: CGSize, safe: Insets) -> CGRect {
        let top = safe.top + 8 + DropLayout.corner + 8
        return CGRect(x: safe.left + 8, y: top, width: size.width - safe.left - safe.right - 16, height: size.height - DropLayout.foot(safe) - top)
    }

    /// Everything a band opened at the origin can draw.
    static func footprint(_ hand: Hand) -> CGRect { at(.zero, hand: hand, count: slots).frame }

    /// The band opened at `centre` (the thumb), held inside `area` if the thumb is past where the bead's clamp keeps it.
    static func resolve(centre: CGPoint, size: CGSize, safe: Insets, hand: Hand, count: Int) -> DropBand {
        let a = area(size: size, safe: safe), f = footprint(hand)
        let x = min(max(centre.x, a.minX - f.minX), a.maxX - f.maxX), y = min(max(centre.y, a.minY - f.minY), a.maxY - f.maxY)
        return at(CGPoint(x: x, y: y), hand: hand, count: count)
    }

    /// The knob `s` of arc toward more, held to the arc's ends.
    func knob(along s: CGFloat) -> CGRect {
        let c = Self.point(from: anchor, hand: hand, along: min(max(s, -Self.reach), Self.reach), depth: 0)
        return CGRect(x: c.x - Self.knobSize / 2, y: c.y - Self.knobSize / 2, width: Self.knobSize, height: Self.knobSize)
    }

    /// Everything the band can draw: the arc, the knob anywhere on it and every bead slot.
    var frame: CGRect {
        var r = knob(along: 0)
        for i in 0...12 {
            let s = -Self.reach + CGFloat(i) * Self.reach / 6
            r = r.union(knob(along: s))
            for depth in [-Self.thickness / 2, Self.thickness / 2] {
                r = r.union(CGRect(origin: Self.point(from: anchor, hand: hand, along: s, depth: depth), size: .zero))
            }
        }
        for b in Self.at(anchor, hand: hand, count: Self.slots).beads { r = r.union(b) }
        return r
    }
}

/// One hold's finger on the band as drawn: both in the screen's own space, so a thumb slid onto a bead it sees picks that bead.
struct DropTrack: Equatable {
    let anchor: CGPoint
    let hand: Hand
    /// The bead picked, of the count offered.
    private(set) var picked: Int
    private(set) var base: CGFloat            // the arc where counting began: the finger as the band opened, or where it last came out
    private(set) var moved = 0
    private(set) var inward = false
    /// A stop was set or a bead picked: the hold did something.
    private(set) var acted = false
    /// Stops the value really took since the finger was last on the arc (within `near`): a slide in to the beads takes them back.
    private(set) var sinceNear = 0
    private var wasNear = true

    /// The band drawn at `anchor`, the finger at `finger` as it opens: counting starts there, so opening sets nothing.
    init(anchor: CGPoint, hand: Hand, finger: CGPoint, picked: Int) {
        self.anchor = anchor; self.hand = hand; self.picked = picked
        base = 0
        base = min(max(along(finger), -DropBand.reach), DropBand.reach)
    }

    private var pivot: CGPoint { DropBand.pivot(anchor, hand: hand) }

    /// The finger's arc from the knob's start, toward more, measured at the band's radius.
    func along(_ p: CGPoint) -> CGFloat {
        let o = pivot, a0 = atan2(anchor.y - o.y, anchor.x - o.x)
        var d = atan2(p.y - o.y, p.x - o.x) - a0
        if d > .pi { d -= 2 * .pi } else if d <= -.pi { d += 2 * .pi }
        return DropBand.sign(hand) * d * DropBand.radius
    }
    /// How far in from the arc toward the pivot.
    func depth(_ p: CGPoint) -> CGFloat { DropBand.radius - hypot(p.x - pivot.x, p.y - pivot.y) }

    /// The stops the value really took for the last `update`'s step (fewer at a wall).
    mutating func applied(_ n: Int) { if !wasNear { sinceNear += n } }

    /// The finger at `p` of `count` beads: the stops to set now, a bead newly picked, whether counting began again (back out of the
    /// beads), and the stops to set first, on the setting in use before any pick, to take back what the slide in set.
    mutating func update(_ p: CGPoint, count: Int) -> (step: Int, pick: Int?, rebased: Bool, undo: Int) {
        let s = along(p), d = depth(p)
        if d >= DropBand.inward {
            var undo = 0
            if !inward { undo = -sinceNear; sinceNear = 0 }   // going in: whatever the slide set on the way is taken back
            inward = true; wasNear = false
            let i = min(max(Int((s / DropBand.radius / DropBand.spacing + CGFloat(count - 1) / 2).rounded()), 0), max(count - 1, 0))
            guard i != picked else { return (0, nil, false, undo) }
            picked = i; acted = true
            return (0, i, false, undo)
        }
        wasNear = d <= DropBand.near
        if wasNear { sinceNear = 0 }
        let held = min(max(s, -DropBand.reach), DropBand.reach)   // held to the arc's ends: the value stops where the knob does
        var rebased = false
        if inward { inward = false; base = held; moved = 0; rebased = true; sinceNear = 0 }
        let now = Int((held - base) / DropBand.pitch)
        defer { moved = now }
        if now != moved { acted = true }
        return (now - moved, nil, rebased, 0)
    }
}
