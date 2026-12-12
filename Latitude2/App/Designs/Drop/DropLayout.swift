import CoreGraphics
import LatitudeKit

/// Where Drop's parts go at rest on an upright phone. The picture fills the screen; the bead sits under the thumb (low on the hand's
/// side) until it is dragged elsewhere, its frame count just under it. Settings and PRO sit in the top corners, PRO on the hand's side.
/// The left hand mirrors it. y grows downward.
struct DropLayout: Equatable {
    let bead, caption, settings, pro: CGRect

    static let beadSize: CGFloat = 76
    static let margin: CGFloat = 12
    static let corner: CGFloat = 44
    static let proWidth: CGFloat = 56
    static let captionWidth: CGFloat = 180
    static let captionHeight: CGFloat = 20

    /// `place` is where the bead was left, as a fraction of the screen (nil: its home); either way it is clamped.
    static func resolve(size: CGSize, safe: Insets, hand: Hand, place: CGPoint?) -> DropLayout {
        let wanted = place.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) } ?? home(size: size, safe: safe, hand: hand)
        let c = clamp(wanted, size: size, safe: safe), r = beadSize / 2
        let bead = CGRect(x: c.x - r, y: c.y - r, width: beadSize, height: beadSize)
        let x = min(max(c.x - captionWidth / 2, safe.left + margin), size.width - safe.right - margin - captionWidth)
        let caption = CGRect(x: x, y: bead.maxY + 2, width: captionWidth, height: captionHeight)
        let top = safe.top + 8
        let settings = CGRect(x: safe.left + margin, y: top, width: corner, height: corner)
        let pro = CGRect(x: size.width - safe.right - margin - proWidth, y: top, width: proWidth, height: corner)
        guard hand == .left else { return DropLayout(bead: bead, caption: caption, settings: settings, pro: pro) }
        func m(_ r: CGRect) -> CGRect { CGRect(x: size.width - r.maxX, y: r.minY, width: r.width, height: r.height) }
        return DropLayout(bead: bead, caption: caption, settings: m(settings), pro: m(pro))
    }

    /// Where the thumb rests: 96 pt in from the hand's edge, 150 pt above the foot.
    static func home(size: CGSize, safe: Insets, hand: Hand) -> CGPoint {
        let y = size.height - foot(safe) - 150
        return CGPoint(x: hand == .right ? size.width - safe.right - 96 : safe.left + 96, y: y)
    }

    /// Clear of the home indicator: the bottom inset (at least 12 pt) and 8 pt more.
    static func foot(_ safe: Insets) -> CGFloat { max(safe.bottom, 12) + 8 }

    /// The bead's centre kept inside the safe area, below the corners and with room under it for its caption.
    static func clamp(_ c: CGPoint, size: CGSize, safe: Insets) -> CGPoint {
        let r = beadSize / 2
        let minX = safe.left + margin + r, maxX = size.width - safe.right - margin - r
        let minY = safe.top + 8 + corner + 8 + r, maxY = size.height - foot(safe) - captionHeight - 2 - r
        return CGPoint(x: min(max(c.x, minX), maxX), y: min(max(c.y, minY), maxY))
    }

    /// A centre as the fraction of the screen it is kept as, so it carries to another screen size.
    static func fraction(_ c: CGPoint, size: CGSize) -> CGPoint {
        CGPoint(x: c.x / max(size.width, 1), y: c.y / max(size.height, 1))
    }
}

/// What the band sets: exposure compensation, or one of Pro's keys.
enum DropSetting: Hashable { case ev, key(ControlKey) }

/// The band a held bead stretches into: a thick arc along the thumb's own sweep, round a pivot down and out toward the hand's corner.
/// The knob (the bead) rides the arc; the setting beads lie on an inner arc, toward the thumb. Slid along the arc it sets a stop every
/// `pitch` of arc, up for more; slid inward past `inward` it picks the nearest bead. It opens where the bead was, moved only as far as
/// it must to stay on the screen.
struct DropBand: Equatable {
    let anchor: CGPoint     // the knob at the start
    let hand: Hand
    let beads: [CGRect]

    static let radius: CGFloat = 300
    static let thickness: CGFloat = 72
    static let reach: CGFloat = 120          // the arc drawn each side of the knob
    static let knobSize: CGFloat = 88
    static let beadSize: CGFloat = 44
    static let beadInset: CGFloat = 84       // the beads' arc inside the band's
    static let spacing: CGFloat = 14 * .pi / 180
    static let inward: CGFloat = 42          // past the band's inner edge, short of the beads
    static let pitch: CGFloat = 16
    static let slots = 5                     // room is kept for Pro's five beads, so the band does not jump as Pro turns on

    static func settings(pro: Bool) -> [DropSetting] { pro ? [.ev, .key(.shutter), .key(.iso), .key(.focus), .key(.whiteBalance)] : [.ev] }
    /// The setting used: the one picked while Pro offers it, else EV.
    static func ruled(_ s: DropSetting, pro: Bool) -> DropSetting { settings(pro: pro).contains(s) ? s : .ev }
    static func index(of s: DropSetting, pro: Bool) -> Int { settings(pro: pro).firstIndex(of: s) ?? 0 }

    /// Bead `i` of `count`'s angle from the knob's, in radians toward more.
    static func offset(_ i: Int, count: Int) -> CGFloat { (CGFloat(i) - CGFloat(count - 1) / 2) * spacing }

    /// +1 when more turns the angle up (the right hand's sweep), -1 when it turns it down (the left's).
    static func sign(_ hand: Hand) -> CGFloat { hand == .right ? 1 : -1 }
    /// The pivot, `radius` down and out from `at` toward the hand's corner.
    static func pivot(_ at: CGPoint, hand: Hand) -> CGPoint {
        let d = radius * 0.5.squareRoot()
        return CGPoint(x: at.x + sign(hand) * d, y: at.y + d)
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

    /// The band opened from the bead at `centre`, shifted only as far as it must to lie inside the safe area, under the corners.
    static func resolve(centre: CGPoint, size: CGSize, safe: Insets, hand: Hand, count: Int) -> DropBand {
        let f = at(centre, hand: hand, count: count).frame
        let top = safe.top + 8 + DropLayout.corner + 8
        let area = CGRect(x: safe.left + 8, y: top, width: size.width - safe.left - safe.right - 16, height: size.height - DropLayout.foot(safe) - top)
        let dx = f.minX < area.minX ? area.minX - f.minX : f.maxX > area.maxX ? area.maxX - f.maxX : 0
        let dy = f.minY < area.minY ? area.minY - f.minY : f.maxY > area.maxY ? area.maxY - f.maxY : 0
        return at(CGPoint(x: centre.x + dx, y: centre.y + dy), hand: hand, count: count)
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

/// One hold's finger on the band, in a space that does not move (`.global`), from where the hold began.
struct DropTrack: Equatable {
    let start: CGPoint
    let hand: Hand
    /// The bead picked, of the count offered.
    private(set) var picked: Int
    private(set) var base: CGFloat = 0      // the arc where counting began: the start, or where the finger last came out of the beads
    private(set) var moved = 0
    private(set) var inward = false

    init(start: CGPoint, hand: Hand, picked: Int) { self.start = start; self.hand = hand; self.picked = picked }

    private var pivot: CGPoint { DropBand.pivot(start, hand: hand) }

    /// The finger's arc from the start, toward more, measured at the band's radius.
    func along(_ p: CGPoint) -> CGFloat {
        let o = pivot, a0 = atan2(start.y - o.y, start.x - o.x)
        var d = atan2(p.y - o.y, p.x - o.x) - a0
        if d > .pi { d -= 2 * .pi } else if d <= -.pi { d += 2 * .pi }
        return DropBand.sign(hand) * d * DropBand.radius
    }
    /// How far in from the arc toward the pivot.
    func depth(_ p: CGPoint) -> CGFloat { DropBand.radius - hypot(p.x - pivot.x, p.y - pivot.y) }

    func point(along s: CGFloat, depth: CGFloat) -> CGPoint { DropBand.point(from: start, hand: hand, along: s, depth: depth) }

    /// The finger at `p` of `count` beads: the stops to set now, and a bead newly picked.
    mutating func update(_ p: CGPoint, count: Int) -> (step: Int, pick: Int?) {
        let s = along(p)
        if depth(p) >= DropBand.inward {
            inward = true
            let i = min(max(Int((s / DropBand.radius / DropBand.spacing + CGFloat(count - 1) / 2).rounded()), 0), max(count - 1, 0))
            guard i != picked else { return (0, nil) }
            picked = i
            return (0, i)
        }
        if inward { inward = false; base = s; moved = 0 }
        let now = Int((s - base) / DropBand.pitch)
        defer { moved = now }
        return (now - moved, nil)
    }
}
