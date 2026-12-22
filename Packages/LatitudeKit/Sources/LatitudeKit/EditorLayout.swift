import CoreGraphics

/// Where the editor's picture and its one bar go. Geometry only; y grows downward.
/// Upright (height >= width) the picture stands over the bar, which ends at the foot of the screen, under the thumb; the tools' strip and
/// their words open between the two. Wider than tall (the open Duo, a sideways phone) the picture has one side to itself and everything
/// else is a column at `hand`'s side. On the open Duo sideways that column stands: keys, bar and tools run down the screen's edge under one
/// thumb, and the picture has the rest.
public struct EditorLayout: Sendable, Equatable {
    public let twoPanes: Bool
    /// The keys, the bar and the strip run down the screen; the words stand between the picture and the strip.
    public let standing: Bool
    /// `keys`: Close at its left, Undo, Redo and Save at its right. `words` and `strip` are empty space until a group is open.
    public let picture, keys, words, strip, bar: CGRect

    public static let barHeight: CGFloat = 60, keyGap: CGFloat = 6
    static let key: CGFloat = 44, stripHeight: CGFloat = 56, stripRise: CGFloat = 74, wordsRise: CGFloat = 120, wordsWidth: CGFloat = 112
    static let gap: CGFloat = 8, margin: CGFloat = 12, barMax: CGFloat = 392

    /// `open`: a group's tools are out, so an upright picture keeps clear of them.
    public static func resolve(size: CGSize, safe: Insets, fold: CGRect? = nil, cutouts: [CGRect] = [],
                               pictureAspect: CGFloat, hand: Hand = .right, open: Bool = true) -> EditorLayout {
        let w = max(0, size.width), h = max(0, size.height), wide = w > h
        if hand == .left {      // the right hand's layout of the mirrored screen, mirrored back; inside each row the order stays, as words read
            func flip(_ r: CGRect) -> CGRect { CGRect(x: w - r.maxX, y: r.minY, width: r.width, height: r.height) }
            let L = resolve(size: size, safe: Insets(top: safe.top, left: safe.right, bottom: safe.bottom, right: safe.left),
                            fold: fold.map(flip), cutouts: cutouts.map(flip), pictureAspect: pictureAspect, open: open)
            return EditorLayout(twoPanes: L.twoPanes, standing: L.standing, picture: flip(L.picture), keys: flip(L.keys), words: flip(L.words), strip: flip(L.strip), bar: flip(L.bar))
        }
        // Nothing tappable in the home-bar strip; with no inset, a gap above the edge.
        let bottom = h - (safe.bottom > 0 ? max(34, safe.bottom) : gap)
        let sx0 = safe.left + margin, sx1 = w - safe.right - margin
        var x0 = sx0
        if wide { x0 = fold.map { $0.maxX + margin } ?? (w / 2 + margin / 2) }
        let column = max(0, sx1 - x0), barW = min(barMax, column), barX = x0 + (column - barW) / 2, barY = bottom - barHeight

        // Below the safe area's top and any cut-out that reaches into the box.
        func top(_ x0: CGFloat, _ x1: CGFloat) -> CGFloat {
            cutouts.filter { $0.minX < x1 && $0.maxX > x0 && $0.minY <= safe.top + gap && $0.maxY < h / 2 }.reduce(safe.top + gap) { max($0, $1.maxY + gap) }
        }
        func fit(_ box: CGRect) -> CGRect {
            let bw = max(0, box.width), bh = max(0, box.height), a = max(0.01, pictureAspect)
            let pw = min(bw, bh * a), ph = pw / a
            return CGRect(x: box.midX - pw / 2, y: box.midY - ph / 2, width: pw, height: ph)
        }
        if wide, h >= 600 {
            let bx = sx1 - barHeight, y = top(bx, sx1), keysHeight = 4 * key + 3 * keyGap
            let long = min(barMax, bottom - y - keysHeight - 10), by = bottom - long
            let sx = bx - 14 - stripHeight, wx = sx - gap - wordsWidth
            // The picture keeps its size as a group opens; it only makes room.
            let px = top(sx0, wx), far = fold.map { $0.minX - margin }
            let box = CGRect(x: sx0, y: px, width: (far ?? wx - margin) - sx0, height: bottom - px)
            var picture = fit(box)
            if !open, far == nil { picture.origin.x = (sx0 + bx - margin - picture.width) / 2 }
            return EditorLayout(twoPanes: true, standing: true, picture: picture, keys: CGRect(x: bx + (barHeight - key) / 2, y: y, width: key, height: keysHeight),
                                words: CGRect(x: wx, y: by, width: wordsWidth, height: long), strip: CGRect(x: sx, y: by, width: stripHeight, height: long),
                                bar: CGRect(x: bx, y: by, width: barHeight, height: long))
        }
        let keys = CGRect(x: wide ? barX : x0, y: top(x0, sx1), width: wide ? barW : column, height: key)
        let words = CGRect(x: wide ? barX : safe.left, y: barY - wordsRise, width: wide ? barW : max(0, w - safe.left - safe.right), height: key)
        let picture: CGRect
        if wide {
            let right = fold.map { $0.minX - margin } ?? (w / 2 - margin / 2), y = top(sx0, right)
            picture = fit(CGRect(x: sx0, y: y, width: right - sx0, height: bottom - y))
        } else {
            // Edge to edge of the safe area; the controls keep the margin.
            let y = keys.maxY + gap
            picture = fit(CGRect(x: words.minX, y: y, width: words.width, height: (open ? words.minY - gap : barY - 2 * gap) - y))
        }
        return EditorLayout(twoPanes: wide, standing: false, picture: picture, keys: keys, words: words,
                            strip: CGRect(x: words.minX, y: barY - stripRise, width: words.width, height: stripHeight),
                            bar: CGRect(x: barX, y: barY, width: barW, height: barHeight))
    }
}
