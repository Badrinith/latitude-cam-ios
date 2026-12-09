import CoreGraphics

/// Where the editor's controls and picture go. Geometry only; y grows downward.
/// Upright (height >= width): one column, as the mockup: key row (close left; undo, redo, compare right), the picture edge to
/// edge, group row, panel, and the bottom row: round action keys, then Save as a lit capsule at the right.
/// Wider than tall (the open Duo, a sideways phone): the picture fills the left pane, the controls stack in the right pane.
public struct EditorLayout: Sendable, Equatable {
    public let twoPanes: Bool
    public let back, undo, redo, compare, done: CGRect
    public let picture, groups, panel: CGRect
    /// Recipes, Copy, Paste, Reset: round keys at the left of the bottom row; Save (`done`) takes the rest of it, up to 160 pt.
    public let actions: CGRect

    /// Every round key is the camera's tool size, 52 pt at a 60 pt pitch; the group row is 44 pt.
    public static let bar: CGFloat = 52
    /// The bottom row's round keys.
    public static let actionKeys = 4
    static let key: CGFloat = 44, doneMax: CGFloat = 160, gap: CGFloat = 8, margin: CGFloat = 12
    static let panelIdeal: CGFloat = 300, panelMin: CGFloat = 132, pictureShortMin: CGFloat = 200

    /// The panel takes up to 300 pt, giving way to keep the picture's short edge at 200 pt, and keeps at least 132 pt wherever
    /// the screen is tall enough (the shortest real screen, the SE sideways at 375 pt, is). On a screen too short for both, the
    /// panel takes only what is left (never under 44 pt) and the picture is the biggest that fits, so nothing overlaps.
    public static func resolve(size: CGSize, safe: Insets, fold: CGRect? = nil, cutouts: [CGRect] = [],
                               pictureAspect: CGFloat) -> EditorLayout {
        let w = max(0, size.width), h = max(0, size.height), wide = w > h
        // Nothing tappable in the home-bar strip; with no inset, a wide layout keeps a gap above the edge.
        let bottom = h - (safe.bottom > 0 ? max(34, safe.bottom) : (wide ? gap : 0))
        let sx0 = safe.left + margin, sx1 = w - safe.right - margin
        // The right pane (or the whole column): x range for the key row, groups, panel and actions.
        let cx0: CGFloat, cx1: CGFloat  // cx1 is set below
        if !wide { cx0 = sx0 } else if let fold { cx0 = fold.maxX + margin } else { cx0 = w / 2 + margin / 2 }
        cx1 = sx1
        let colW = max(0, cx1 - cx0)

        // The key row sits as high as it can without touching a cut-out.
        func keyRow(_ y: CGFloat) -> [CGRect] {
            [cx0, cx1 - 3 * bar - 2 * gap, cx1 - 2 * bar - gap, cx1 - bar].map { CGRect(x: $0, y: y, width: bar, height: bar) }
        }
        // shortcut: only the key row is tested against cut-outs (the rest of the column sits below it); a cut-out lower than the
        // key row's reach is not seen. Upgrade if a cut-out ever sits mid-screen.
        var top = safe.top + gap
        for _ in cutouts {
            guard let c = cutouts.first(where: { c in keyRow(top).contains { $0.intersects(c) } }), c.maxY + gap > top else { break }
            top = c.maxY + gap
        }
        let keys = keyRow(top)
        let afterKeys = top + bar + gap

        func fit(_ box: CGRect) -> CGRect {
            let bw = max(0, box.width), bh = max(0, box.height), a = max(0.01, pictureAspect)
            let pw = min(bw, bh * a), ph = pw / a
            return CGRect(x: box.midX - pw / 2, y: box.midY - ph / 2, width: pw, height: ph)
        }
        let groups: CGRect, panel: CGRect, actions: CGRect, picture: CGRect
        if wide {
            let gy = afterKeys
            let actionsY = max(gy + key + gap, bottom - bar)
            let py = gy + key + gap
            groups = CGRect(x: cx0, y: gy, width: colW, height: key)
            panel = CGRect(x: cx0, y: py, width: colW, height: max(key, actionsY - gap - py))
            actions = CGRect(x: cx0, y: actionsY, width: colW, height: bar)
            let right = fold?.minX.advanced(by: -margin) ?? (w / 2 - margin / 2)
            picture = fit(CGRect(x: sx0, y: safe.top + gap, width: right - sx0, height: bottom - safe.top - 2 * gap))
        } else {
            // Picture area for a given panel height; take the ideal panel unless the picture would be squeezed.
            // The picture runs edge to edge of the safe area; the controls keep the margin.
            let px0 = safe.left, pw = max(0, w - safe.left - safe.right)
            func area(_ p: CGFloat) -> CGRect {
                CGRect(x: px0, y: afterKeys, width: pw, height: bottom - afterKeys - key - bar - p - 3 * gap)
            }
            // The height the picture needs for a 200 pt short edge: a tall picture's short edge is its width.
            let a0 = max(0.01, pictureAspect.isFinite ? pictureAspect : 1)
            let need = pictureShortMin / min(a0, 1)
            let p = max(panelMin, min(panelIdeal, (area(0).height - need - 1).rounded(.down)))   // 1 pt spare: fit's divide can land a hair under
            let a = area(p)
            picture = fit(a)
            groups = CGRect(x: cx0, y: a.maxY + gap, width: colW, height: key)
            panel = CGRect(x: cx0, y: groups.maxY + gap, width: colW, height: p)
            actions = CGRect(x: cx0, y: panel.maxY + gap, width: colW, height: bar)
        }
        // The bottom row: the round keys, then Save at the right.
        let keysW = CGFloat(actionKeys) * bar + CGFloat(actionKeys - 1) * gap
        let doneW = min(doneMax, max(0, colW - keysW - 2 * gap))
        let done = CGRect(x: cx1 - doneW, y: actions.minY, width: doneW, height: bar)
        let row = CGRect(x: cx0, y: actions.minY, width: min(keysW, max(0, colW - doneW - 2 * gap)), height: bar)
        return EditorLayout(twoPanes: wide, back: keys[0], undo: keys[1], redo: keys[2], compare: keys[3], done: done,
                            picture: picture, groups: groups, panel: panel, actions: row)
    }
}
