import CoreGraphics

/// Where the editor's controls and picture go. Geometry only; y grows downward.
/// The controls are one column that ends at the foot of the screen, under the thumb: the panel, the tabs, and one row of keys with Save.
/// Upright (height >= width) the picture stands over it; wider than tall (the open Duo, a sideways phone) beside it, the controls at
/// `hand`'s side.
public struct EditorLayout: Sendable, Equatable {
    public let twoPanes: Bool
    public let picture, panel, groups: CGRect
    /// Close, Undo, Redo, Compare, More: round keys at the left of the bottom row; Save (`done`) takes the rest of it.
    public let actions, done: CGRect

    /// The bottom row's round keys, at 48 pt with 6 pt between; 44 pt where the column is very narrow.
    public static let keys = 5, keyGap: CGFloat = 6
    static let key: CGFloat = 48, tabs: CGFloat = 50, doneMax: CGFloat = 170, gap: CGFloat = 8, margin: CGFloat = 12, columnMax: CGFloat = 440
    static let panelIdeal: CGFloat = 300, panelMin: CGFloat = 132, pictureShortMin: CGFloat = 200

    public static func side(column: CGFloat) -> CGFloat { min(key, max(44, (column - 48 - CGFloat(keys) * keyGap) / CGFloat(keys))) }

    /// The panel takes up to 300 pt, giving way to keep the picture's short edge at 200 pt, and keeps at least 132 pt wherever
    /// the screen is tall enough. On a screen too short for both, the panel takes only what is left (never under 44 pt).
    public static func resolve(size: CGSize, safe: Insets, fold: CGRect? = nil, cutouts: [CGRect] = [],
                               pictureAspect: CGFloat, hand: Hand = .right) -> EditorLayout {
        let w = max(0, size.width), h = max(0, size.height), wide = w > h
        if hand == .left {      // the right hand's layout of the mirrored screen, mirrored back
            func flip(_ r: CGRect) -> CGRect { CGRect(x: w - r.maxX, y: r.minY, width: r.width, height: r.height) }
            let L = resolve(size: size, safe: Insets(top: safe.top, left: safe.right, bottom: safe.bottom, right: safe.left),
                            fold: fold.map(flip), cutouts: cutouts.map(flip), pictureAspect: pictureAspect)
            // The column changes sides; inside it Save stays at the right, as words read.
            let column = flip(L.panel), done = CGRect(x: column.maxX - L.done.width, y: L.done.minY, width: L.done.width, height: L.done.height)
            return EditorLayout(twoPanes: L.twoPanes, picture: flip(L.picture), panel: column, groups: flip(L.groups),
                                actions: CGRect(x: column.minX, y: L.actions.minY, width: L.actions.width, height: L.actions.height), done: done)
        }
        // Nothing tappable in the home-bar strip; with no inset, a wide layout keeps a gap above the edge.
        let bottom = h - (safe.bottom > 0 ? max(34, safe.bottom) : (wide ? gap : 0))
        let sx0 = safe.left + margin, sx1 = w - safe.right - margin
        var x0 = sx0
        if wide { x0 = fold.map { $0.maxX + margin } ?? (w / 2 + margin / 2) }
        x0 = max(x0, sx1 - columnMax)
        let column = max(0, sx1 - x0), side = side(column: column)

        // Below the safe area's top and any cut-out that reaches into the box.
        func top(_ x0: CGFloat, _ x1: CGFloat) -> CGFloat {
            cutouts.filter { $0.minX < x1 && $0.maxX > x0 && $0.minY <= safe.top + gap && $0.maxY < h / 2 }.reduce(safe.top + gap) { max($0, $1.maxY + gap) }
        }
        func fit(_ box: CGRect) -> CGRect {
            let bw = max(0, box.width), bh = max(0, box.height), a = max(0.01, pictureAspect)
            let pw = min(bw, bh * a), ph = pw / a
            return CGRect(x: box.midX - pw / 2, y: box.midY - ph / 2, width: pw, height: ph)
        }
        let actionsY = bottom - side, tabsY = actionsY - gap - tabs, panelEnd = tabsY - gap
        let height: CGFloat, picture: CGRect
        if wide {
            height = max(44, min(panelIdeal, panelEnd - top(x0, sx1)))
            let right = fold.map { $0.minX - margin } ?? (min(x0, w / 2 + margin / 2) - margin), y = top(sx0, right)
            picture = fit(CGRect(x: sx0, y: y, width: right - sx0, height: bottom - y))
        } else {
            // The picture runs edge to edge of the safe area; the controls keep the margin.
            let left = safe.left, right = max(left, w - safe.right), y = top(left, right)
            let a0 = max(0.01, pictureAspect.isFinite ? pictureAspect : 1), need = pictureShortMin / min(a0, 1)
            height = max(44, max(min(panelMin, panelEnd - y - gap), min(panelIdeal, (panelEnd - gap - y - need - 1).rounded(.down))))
            picture = fit(CGRect(x: left, y: y, width: right - left, height: panelEnd - height - gap - y))
        }
        let keysW = CGFloat(keys) * side + CGFloat(keys - 1) * keyGap, doneW = min(doneMax, max(0, column - keysW - keyGap))
        return EditorLayout(twoPanes: wide, picture: picture,
                            panel: CGRect(x: x0, y: panelEnd - height, width: column, height: height),
                            groups: CGRect(x: x0, y: tabsY, width: column, height: tabs),
                            actions: CGRect(x: x0, y: actionsY, width: min(keysW, column), height: side),
                            done: CGRect(x: sx1 - doneW, y: actionsY, width: doneW, height: side))
    }
}
