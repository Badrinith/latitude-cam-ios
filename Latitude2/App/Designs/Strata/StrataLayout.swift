import CoreGraphics
import LatitudeKit

/// Strata's three sheets, in the order light travels: the lens and focus, the film, the exposure.
enum StrataSheet: CaseIterable { case glass, film, light }

/// Where Strata's parts go on an upright phone, for the right hand; the left hand mirrors it, but for settings and Pro, which are
/// every design's (`CameraDesign.keys`), at the top. The picture fills the screen. At the foot
/// the shutter sits on the hand's side, and beside it the edges of the three sheets: Glass, Film, Light, reading away from the hand.
/// A lifted sheet's controls lie in the panel, the full width above the foot row and below the picture's centre; the gallery key sits
/// just above the panel. y grows downward.
struct StrataLayout: Equatable {
    let picture, shutter, gallery, settings, pro: CGRect
    /// Glass, Film, Light, from the hand's side.
    let edges: [CGRect]
    /// Zero while every sheet is down.
    let panel: CGRect

    static let margin: CGFloat = 16
    static let gap: CGFloat = 8
    static let shutterSize: CGFloat = 76
    static let edgeHeight: CGFloat = 56
    static let panelHeight: CGFloat = 160

    static func resolve(size: CGSize, safe: Insets, hand: Hand, lifted: StrataSheet?) -> StrataLayout {
        let left = safe.left + margin, right = size.width - safe.right - margin
        let foot = size.height - max(safe.bottom, 12) - 8
        let shutter = CGRect(x: right - shutterSize, y: foot - shutterSize, width: shutterSize, height: shutterSize)
        let end = shutter.minX - 12
        let w = (end - left - 2 * gap) / 3
        let edges = (0..<3).map { i in CGRect(x: end - w - CGFloat(i) * (w + gap), y: foot - edgeHeight, width: w, height: edgeHeight) }
        let slot = CGRect(x: left, y: shutter.minY - 12 - panelHeight, width: right - left, height: panelHeight)
        let gallery = CGRect(x: left, y: slot.minY - 10 - 44, width: 52, height: 44)
        let (settings, pro) = CameraDesign.keys(size: size, safe: safe)
        let l = StrataLayout(picture: CGRect(origin: .zero, size: size), shutter: shutter, gallery: gallery, settings: settings, pro: pro,
                             edges: edges, panel: lifted == nil ? .zero : slot)
        return hand == .right ? l : l.mirrored(width: size.width)
    }

    /// The Light sheet's Auto key leads its row for the left hand, ends it for the right: on the thumb's side.
    static func modeKeysLead(_ hand: Hand) -> Bool { hand == .left }

    /// The Light sheet's Auto key's width: narrower beside five keys (aperture on a variable lens), so each key keeps 44 pt.
    static func modeKeyWidth(keys: Int) -> CGFloat { keys > 4 ? 44 : 52 }

    /// Auto shares the key row while every key there keeps 44 pt; otherwise (five keys on a narrow or zoomed screen) it moves down
    /// beside the ruler and the keys have the row to themselves.
    static func modeKeysInRow(panel: CGRect, count: Int) -> Bool {
        (panel.width - 24 - modeKeyWidth(keys: count) - CGFloat(count) * 6) / CGFloat(max(count, 1)) >= 44
    }

    /// One Light key's width, `count` of them across the panel (12 pt padding each side, 6 pt between), beside Auto when it fits in
    /// the row.
    static func lightKeyWidth(panel: CGRect, count: Int) -> CGFloat {
        let modes = modeKeysInRow(panel: panel, count: count) ? modeKeyWidth(keys: count) + 6 : 0
        return (panel.width - 24 - modes - CGFloat(max(count - 1, 0)) * 6) / CGFloat(max(count, 1))
    }

    /// One lens key's width, for `count` keys across the panel (12 pt padding each side, 6 pt between).
    static func lensKeyWidth(panel: CGRect, count: Int) -> CGFloat { (panel.width - 24 - CGFloat(max(count - 1, 0)) * 6) / CGFloat(max(count, 1)) }

    private func mirrored(width: CGFloat) -> StrataLayout {
        func m(_ r: CGRect) -> CGRect { r == .zero ? r : CGRect(x: width - r.maxX, y: r.minY, width: r.width, height: r.height) }
        return StrataLayout(picture: picture, shutter: m(shutter), gallery: m(gallery), settings: settings, pro: pro, edges: edges.map(m), panel: m(panel))
    }
}
