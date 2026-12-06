import CoreGraphics

/// The hand that holds the phone. It matters only on a wide screen, where the dial goes to that hand's bottom corner.
public enum Hand: String, Sendable, Codable { case right, left }

public enum DialShape: Sendable, Equatable { case half, quarter }

public struct Insets: Sendable, Equatable {
    public var top, left, bottom, right: CGFloat
    public init(top: CGFloat = 0, left: CGFloat = 0, bottom: CGFloat = 0, right: CGFloat = 0) {
        self.top = top; self.left = left; self.bottom = bottom; self.right = right
    }
}

/// Where the viewfinder and every control of the camera screen go. Geometry only; y grows downward.
/// Starting values come from the mockup; where one would break a layout rule, the rule wins and the value moves.
public struct CameraLayout: Sendable, Equatable {
    /// The viewfinder: the picture's shape (3:4 upright, 4:3 on a wide screen, unless the picture's own shape differs), centred and
    /// covering the whole screen, so it runs off the screen's edges on the long side. The controls sit on top of it.
    public let frame: CGRect
    public let dial: DialShape
    public let dialCentre: CGPoint
    public let dialRadius: CGFloat
    public let dialIndex: CGFloat       // radians, the direction of the index mark from the centre (y grows downward)
    public let keys: [CGRect]           // five: shutter, ISO, aperture, focus, white balance
    public let lens: CGRect
    /// The film cartridge at the bottom: 56 by 104 upright in the corner under the tools, 124 by 56 beside the dial on a wide screen.
    public let film: CGRect
    /// Zero height when no clean place gives it at least 120 pt; the view hides a zero-height meter.
    public let meter: CGRect
    public let reading: CGRect
    public let status: CGRect
    /// Four 44 pt slots, top first: settings, pro, gallery, swap. A column in the right-hand strip below its cut-outs where the screen
    /// has one (a side strip of status icons), else a column in the safe area's top-right corner; on a wide screen a row along the top
    /// on the dial's side, so it stays off the dial's disc.
    public let tools: [CGRect]
    public var swap: CGRect? { dial == .quarter ? tools[3] : nil }    // swapping hands only matters with a quarter dial
    public var labelBandInner: CGFloat { dialRadius - 43 }

    public static func resolve(size: CGSize, safe: Insets, fold: CGRect? = nil, cutouts: [CGRect] = [],
                               pictureIsWide: Bool? = nil, hand: Hand = .right, readingHeight: CGFloat = 64) -> CameraLayout {
        let w = max(0, size.width), h = max(0, size.height)
        let wide = w > h, small = !wide && h < 700
        let dialLeft = wide && hand == .left
        // With a home bar (any bottom inset) nothing tappable sits in the bottom 34 pt.
        let bottom = h - (safe.bottom > 0 ? max(34, safe.bottom) : 0)
        let safeRect = CGRect(x: safe.left, y: safe.top, width: w - safe.left - safe.right, height: bottom - safe.top)
        let obstacles = cutouts + (fold.map { [$0] } ?? [])

        // The tools. A side strip is a right inset at least a key wide that has a cut-out in it (the status icons).
        let strip = CGRect(x: w - safe.right, y: 0, width: safe.right, height: h)
        let stripTop = cutouts.filter { strip.width >= 52 && $0.intersects(strip) }.map(\.maxY).max()
        // A column starts 8 pt below the lowest cut-out in its way (the strip's status icons, or a corner cut-out).
        let columnX = stripTop != nil ? strip.midX - 22 : w - safe.right - 56
        let columnTop = max(stripTop.map { $0 + 8 } ?? safe.top + 12,
                            (cutouts.filter { $0.intersects(CGRect(x: columnX, y: 0, width: 44, height: h)) }.map(\.maxY).max() ?? -.infinity) + 8)
        let tools: [CGRect] = (0..<4).map { i in
            let step = CGFloat(i) * 52
            if wide && stripTop == nil {
                return CGRect(x: dialLeft ? safe.left + 12 + step : w - safe.right - 56 - step, y: safe.top + 12, width: 44, height: 44)
            }
            return CGRect(x: columnX, y: columnTop + step, width: 44, height: 44)
        }

        // The dial, from the mockup table.
        let tableR: CGFloat, centre: CGPoint, index: CGFloat, step: CGFloat, tableKeyWidth: CGFloat, lensRadius: CGFloat
        if wide {
            tableR = max(0, min(300, 0.62 * h))
            centre = CGPoint(x: dialLeft ? safe.left + 6 : w - safe.right - 6, y: h - 34)
            index = dialLeft ? -.pi / 4 : -3 * .pi / 4
            (step, tableKeyWidth, lensRadius) = (18.5, 52, 32)
        } else if small {
            tableR = max(0, min(180, safeRect.width / 2 - 5))
            centre = CGPoint(x: safeRect.midX, y: min(h - 8, bottom + 40 - 24))   // lens (offset 40, radius 24) above any home bar
            index = -.pi / 2
            (step, tableKeyWidth, lensRadius) = (34, 48, 24)
        } else {
            tableR = max(0, min(196, safeRect.width / 2 - 5))   // the half dial stays inside the safe area's width
            centre = CGPoint(x: safeRect.midX, y: h - 34)
            index = -.pi / 2
            (step, tableKeyWidth, lensRadius) = (35, 52, 32)
        }
        // The key circle and the lens offset follow the dial radius as the table says.
        func keyRadius(_ R: CGFloat) -> CGFloat { wide ? 0.68 * R : small ? 100 : R - 82 }
        func along(_ angle: CGFloat, _ distance: CGFloat) -> CGPoint {
            CGPoint(x: centre.x + distance * cos(angle), y: centre.y + distance * sin(angle))
        }
        func lens(_ R: CGFloat) -> CGRect {
            let c = along(index, wide ? 0.31 * R : small ? 40 : 46)
            return CGRect(x: c.x - lensRadius, y: c.y - lensRadius, width: 2 * lensRadius, height: 2 * lensRadius)
        }

        // The film cartridge, at the bottom. Upright: 56 by 104 in the corner under the tool column, as low as it sits clear of the
        // dial's ring. Wide: 124 by 56 along the bottom beside the dial, as near it as it sits clear of the ring.
        func film(_ R: CGFloat) -> CGRect {
            func offDial(_ f: CGRect) -> Bool {
                hypot(max(abs(centre.x - f.midX) - f.width / 2, 0), max(abs(centre.y - f.midY) - f.height / 2, 0)) > R + 12
            }
            let screen = CGRect(x: 0, y: 0, width: w, height: bottom)
            let tries: [CGRect]
            if wide {
                let y = bottom - 56 - 8, toward = dialLeft ? centre.x + R + 12 : centre.x - R - 12 - 124
                tries = stride(from: 0.0, through: w, by: 4).map { d in CGRect(x: toward + (dialLeft ? d : -d), y: y, width: 124, height: 56) }
            } else {
                let x = tools[2].maxX - 56
                tries = stride(from: bottom - 104 - 8, through: tools[2].maxY + 8, by: -4).map { CGRect(x: x, y: $0, width: 56, height: 104) }
            }
            return tries.first { screen.contains($0) && offDial($0) && !(obstacles + tools.prefix(wide ? 4 : 3)).contains(where: $0.intersects) }
                ?? tries.last ?? .zero
        }

        // Keys on a circle about the dial centre, symmetric about the index. If the table's circle puts them on the lens
        // socket, within 1 pt of each other or outside the safe area, push them out toward the label band, then narrow them (not under 44).
        func place(_ radius: CGFloat, _ key: CGSize) -> [CGRect] {
            (0..<5).map { i in
                let p = along(index + CGFloat(i - 2) * step * .pi / 180, radius)
                return CGRect(x: p.x - key.width / 2, y: p.y - key.height / 2, width: key.width, height: key.height)
            }
        }
        func keys(_ R: CGFloat) -> [CGRect]? {
            let socket = lens(R).insetBy(dx: -7, dy: -7), blocked = obstacles + tools
            func fits(_ k: [CGRect]) -> Bool {
                k.allSatisfy { r in safeRect.contains(r) && !r.intersects(socket) && !blocked.contains { r.intersects($0) } }
                    && k.indices.allSatisfy { i in k[(i + 1)...].allSatisfy { !k[i].insetBy(dx: -1, dy: -1).intersects($0) } }
            }
            // A dial larger than the 196 pt reference grows its keys with it (phones keep the table's): grown sizes first, largest first,
            // the height shrinking with the width, down to the table's width; then the table's sizes as before. The first that fits is kept.
            let grow = R > 196 ? R / 196 : 1
            let widest = R > 196 ? min(max(52 * grow, 44), 64) : tableKeyWidth, tallest = R > 196 ? min(max(44 * grow, 44), 54) : 44
            let grown = stride(from: widest, to: tableKeyWidth, by: -2).map { width in
                CGSize(width: width, height: tallest - (tallest - 44) * (widest - width) / max(widest - 44, 1))
            }
            for key in grown + stride(from: tableKeyWidth, through: 44, by: -2).map({ CGSize(width: $0, height: 44) }) {
                let width = key.width, band = R - 43 - hypot(width / 2, key.height / 2)
                var radius = min(keyRadius(R), band)
                while radius <= band {
                    let k = place(radius, key)
                    if fits(k) { return k }
                    radius += 0.5
                }
            }
            return nil
        }
        // If the keys cannot fit at the table radius (on a short wide screen the keys either side of the 45-degree index
        // cannot clear each other at 0.62h), grow the dial: wide, up to the height above its centre inside the safe area;
        // upright, up to the phone table's 196 and never past the safe area's sides.
        var R = tableR, found = keys(R)
        while found == nil, R + 1 <= (wide ? centre.y - safe.top : min(196, safeRect.width / 2 - 5)) {
            R += 1
            found = keys(R)
        }
        // shortcut: keys keep the table placement even if they overlap on screens narrower than any iOS 26 iPhone (upright under about 372 pt, where the safe width caps the dial; wide under 320 pt); upgrade if such screens are supported.
        let keyRects = found ?? place(min(keyRadius(R), R - 43 - hypot(tableKeyWidth / 2, 22)), CGSize(width: tableKeyWidth, height: 44))

        // Status, reading and meter: on a wide screen they go to the side away from the dial, which also keeps them off the fold.
        func awaySide(_ inset: CGFloat, _ width: CGFloat) -> CGFloat {
            dialLeft ? w - safe.right - inset - width : safe.left + inset
        }
        // Each starts from the table. One that would sit under a cut-out slides inward past the cut-out's inner edge plus 8 pt,
        // or if that collides, drops below it plus 8 pt; the items under it in its column follow it down. A move can land
        // under another cut-out, so it repeats (bounded) until the item is under none; with no valid spot it takes the lowest.
        var placed = keyRects + [lens(R), film(R)] + tools
        func clear(_ table: CGRect) -> CGRect {
            func valid(_ q: CGRect) -> Bool {
                safeRect.contains(q) && !obstacles.contains { q.intersects($0) } && !placed.contains { q.intersects($0) }
            }
            var r = table
            for _ in 0...cutouts.count {
                guard let c = cutouts.first(where: { r.intersects($0) }) else { break }
                let across = r.offsetBy(dx: c.midX > w / 2 ? c.minX - 8 - r.maxX : c.maxX + 8 - r.minX, dy: 0)
                let below = r.offsetBy(dx: 0, dy: c.maxY + 8 - r.minY)   // the lowest: r overlaps c, so r.minY < c.maxY
                r = [across, below].first(where: valid) ?? below
            }
            placed.append(r)
            return r
        }
        let statusTop = max(wide ? 12 : small ? 24 : 54, safe.top)
        let status = clear(CGRect(x: wide ? awaySide(14, 120) : safeRect.midX - 60, y: statusTop, width: 120, height: 44))
        var reading = clear(CGRect(x: awaySide(14, 120), y: max(wide ? 70 : small ? 74 : 116, status.maxY + 8), width: 120, height: max(64, readingHeight)))
        var meter = clear(CGRect(x: awaySide(10, 30), y: max(wide ? 190 : small ? 150 : 206, reading.maxY + 8),
                                 width: 30, height: max(0, wide ? h - 260 : small ? 150 : 240)))
        // The frame: the picture's own shape, centred, as small as it can be while covering the whole screen.
        let aspect: CGFloat = (pictureIsWide ?? wide) ? 4 / 3 : 3 / 4
        let coverHeight = max(h, w / aspect)
        let frame = CGRect(x: (w - coverHeight * aspect) / 2, y: (h - coverHeight) / 2, width: coverHeight * aspect, height: coverHeight)

        // The reading and the meter sit wholly on the picture or wholly off it, never across its edge. When the picture is at least
        // 2.2 readings wide and 3 high, the reading goes 12 pt inside its top corner on the meter's side (kept in the safe area,
        // dropped below any cut-out it meets); otherwise it stays in the meter's column, under the status pill and at least 6 pt off
        // the picture. If its first place is not free it takes the other. The meter stays in its column starting 8 pt below the reading, or
        // moves 6 pt inside the picture (trimmed to it) or 6 pt off it, whichever moves it less; under 120 pt it is not worth showing.
        let columnLeft = !dialLeft, fixed = keyRects + [lens(R), film(R), status] + tools
        func free(_ q: CGRect, _ others: [CGRect]) -> Bool {
            q.width > 0 && q.height > 0 && safeRect.contains(q) && !obstacles.contains { q.intersects($0) } && !others.contains { q.intersects($0) }
        }
        func wholly(_ q: CGRect, inset: CGFloat) -> Bool {
            frame.insetBy(dx: inset, dy: inset).contains(q) || !frame.insetBy(dx: -6, dy: -6).intersects(q)
        }
        let inner = frame.insetBy(dx: 12, dy: 12)
        var inside = CGRect(x: columnLeft ? inner.minX : inner.maxX - reading.width, y: inner.minY, width: reading.width, height: reading.height)
        let margin = safeRect.insetBy(dx: 12, dy: 12)   // the picture runs to the screen's edge: keep the reading 12 pt in from the safe area
        inside.origin = CGPoint(x: max(margin.minX, min(inside.minX, margin.maxX - inside.width)),
                                y: max(margin.minY, min(inside.minY, margin.maxY - inside.height)))
        // Under the pill when it shares the corner, and under any cut-out in the way; each move can land on the other, so it repeats.
        for _ in 0...cutouts.count + 1 {
            guard let c = ([status] + cutouts).first(where: { inside.intersects($0) }) else { break }
            inside.origin.y = c.maxY + 8
        }
        let outside = reading.offsetBy(dx: columnLeft ? min(0, frame.minX - 6 - reading.maxX) : max(0, frame.maxX + 6 - reading.minX), dy: 0)
        let places = frame.width >= 2.2 * reading.width && frame.height >= 3 * reading.height ? [inside, outside] : [outside, inside]
        // shortcut: with neither place free (no real screen) the reading takes the first place that at least does not straddle.
        reading = places.first { free($0, fixed) && wholly($0, inset: 12) } ?? places.first { wholly($0, inset: 12) } ?? reading
        // In the reading's column the meter starts 8 pt under it: moving down it keeps its length, moving up it keeps its bottom.
        func underReading(_ q: CGRect) -> CGRect {
            guard q.maxX > reading.minX && q.minX < reading.maxX else { return q }
            let top = reading.maxY + 8
            return CGRect(x: q.minX, y: top, width: q.width, height: top > q.minY ? q.height : q.maxY - top)
        }
        func trimmed(_ q: CGRect, to bottom: CGFloat) -> CGRect {
            q.maxY <= bottom ? q : CGRect(x: q.minX, y: q.minY, width: q.width, height: floor(bottom) - q.minY)
        }
        func usable(_ q: CGRect) -> Bool { q.height >= 120 && free(q, fixed + [reading]) && wholly(q, inset: 6) }
        let column = trimmed(underReading(meter), to: safeRect.maxY)
        if !usable(column) {
            var on = underReading(CGRect(x: max(frame.minX + 6, min(meter.minX, frame.maxX - 6 - meter.width)), y: meter.minY, width: meter.width, height: meter.height))
            on = trimmed(on.offsetBy(dx: 0, dy: max(0, frame.minY + 6 - on.minY)), to: min(frame.maxY - 6, safeRect.maxY))
            let off = trimmed(underReading(CGRect(x: columnLeft ? frame.minX - 6 - meter.width : frame.maxX + 6, y: meter.minY,
                                                  width: meter.width, height: meter.height)), to: safeRect.maxY)
            func change(_ q: CGRect) -> CGFloat { abs(q.minX - meter.minX) + abs(q.minY - meter.minY) + abs(q.height - meter.height) }
            meter = [on, off].filter(usable).min { change($0) < change($1) }
                ?? CGRect(x: column.minX, y: min(column.minY, safeRect.maxY), width: column.width, height: 0)
        } else {
            meter = column
        }

        return CameraLayout(frame: frame, dial: wide ? .quarter : .half, dialCentre: centre, dialRadius: R, dialIndex: index,
                            keys: keyRects, lens: lens(R), film: film(R), meter: meter, reading: reading, status: status, tools: tools)
    }
}
