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
    public let frame: CGRect            // the viewfinder: 3:4 upright, 4:3 on a wide screen, unless the picture's own shape differs
    public let dial: DialShape
    public let dialCentre: CGPoint
    public let dialRadius: CGFloat
    public let dialIndex: CGFloat       // radians, the direction of the index mark from the centre (y grows downward)
    public let keys: [CGRect]           // five: shutter, ISO, aperture, focus, white balance
    public let lens: CGRect
    /// Zero height when no clean place gives it at least 120 pt; the view hides a zero-height meter.
    public let meter: CGRect
    public let reading: CGRect
    public let status: CGRect
    public let swap: CGRect?            // only with a quarter dial
    public var labelBandInner: CGFloat { dialRadius - 43 }

    public static func resolve(size: CGSize, safe: Insets, fold: CGRect? = nil, cutouts: [CGRect] = [],
                               pictureIsWide: Bool? = nil, hand: Hand = .right) -> CameraLayout {
        let w = max(0, size.width), h = max(0, size.height)
        let wide = w > h, small = !wide && h < 700
        let dialLeft = wide && hand == .left
        // With a home bar (any bottom inset) nothing tappable sits in the bottom 34 pt.
        let bottom = h - (safe.bottom > 0 ? max(34, safe.bottom) : 0)
        let safeRect = CGRect(x: safe.left, y: safe.top, width: w - safe.left - safe.right, height: bottom - safe.top)
        let obstacles = cutouts + (fold.map { [$0] } ?? [])

        let tableSwap = wide ? CGRect(x: dialLeft ? safe.left + 12 : w - safe.right - 56, y: safe.top + 12, width: 44, height: 44) : nil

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

        // Keys on a circle about the dial centre, symmetric about the index. If the table's circle puts them on the lens
        // socket, within 1 pt of each other or outside the safe area, push them out toward the label band, then narrow them (not under 44).
        func place(_ radius: CGFloat, _ key: CGSize) -> [CGRect] {
            (0..<5).map { i in
                let p = along(index + CGFloat(i - 2) * step * .pi / 180, radius)
                return CGRect(x: p.x - key.width / 2, y: p.y - key.height / 2, width: key.width, height: key.height)
            }
        }
        func keys(_ R: CGFloat) -> [CGRect]? {
            let socket = lens(R).insetBy(dx: -7, dy: -7), blocked = obstacles + (tableSwap.map { [$0] } ?? [])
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
        var placed = keyRects + [lens(R)]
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
        let swap = tableSwap.map(clear)
        let statusTop = max(wide ? 12 : small ? 24 : 54, safe.top)
        let status = clear(CGRect(x: wide ? awaySide(14, 120) : safeRect.midX - 60, y: statusTop, width: 120, height: 44))
        var reading = clear(CGRect(x: awaySide(14, 120), y: max(wide ? 70 : small ? 74 : 116, status.maxY + 8), width: 120, height: 64))
        var meter = clear(CGRect(x: awaySide(10, 30), y: max(wide ? 190 : small ? 150 : 206, reading.maxY + 8),
                                 width: 30, height: max(0, wide ? h - 260 : small ? 150 : 240)))
        // The frame: the picture's own shape (on a foldable it need not be the screen's), never cropped, and shrunk as far as needed
        // so it never sits under a cut-out, the status pill, the swap key or the dial's disc (with 2 pt to spare). The reading and
        // the meter then move so neither sits across its edge.
        let aspect: CGFloat = (pictureIsWide ?? wide) ? 4 / 3 : 3 / 4
        func fit(_ r: CGRect) -> CGRect {
            let fw = max(0, min(r.width, r.height * aspect))
            return CGRect(x: r.midX - fw / 2, y: r.minY, width: fw, height: fw / aspect)
        }
        var frame: CGRect
        if !wide {
            // Upright: below the status pill (or the table top, if lower), above the dial's top, in the safe width, on the dial's centre line.
            let top = max(small ? 20 : 104, status.maxY + 2), dialTop = centre.y - R - 2
            var area = CGRect(x: safeRect.minX, y: top, width: safeRect.width, height: max(0, dialTop - top))
            for c in cutouts where area.intersects(c) {
                let sides = [
                    CGRect(x: area.minX, y: area.minY, width: max(0, c.minX - area.minX), height: area.height),
                    CGRect(x: c.maxX, y: area.minY, width: max(0, area.maxX - c.maxX), height: area.height),
                    CGRect(x: area.minX, y: area.minY, width: area.width, height: max(0, c.minY - area.minY)),
                    CGRect(x: area.minX, y: c.maxY, width: area.width, height: max(0, area.maxY - c.maxY)),
                ]
                area = sides.max { fit($0).width < fit($1).width } ?? area
            }
            frame = fit(area)
            frame.origin.x = max(area.minX, min(area.maxX - frame.width, safeRect.midX - frame.width / 2))
        } else {
            // Wide: the largest frame that fits, as high as it goes, then as far from the dial as it goes; 6 pt clear of the meter's
            // column too if that costs no size. A frame's highest spot is at the top or just under a blocker, and its spot
            // farthest from the dial is at the far edge or just past a blocker (the disc only limits it toward the dial).
            let blockers = cutouts + [status] + (swap.map { [$0] } ?? [])
            func clearOfDial(_ f: CGRect) -> Bool {
                hypot(max(f.minX, min(centre.x, f.maxX)) - centre.x, max(f.minY, min(centre.y, f.maxY)) - centre.y) >= R + 2
            }
            func place(_ height: CGFloat, clearOfMeter: Bool) -> CGRect? {
                let fw = height * aspect
                let tops = ([0] + blockers.map { $0.maxY + 2 }).filter { $0 + height <= h }.sorted()
                let past: [CGFloat] = dialLeft ? blockers.map { $0.minX - 2 - fw } + [meter.minX - 6 - fw] : blockers.map { $0.maxX + 2 } + [meter.maxX + 6]
                let sides = dialLeft ? ([w - fw] + past).filter { $0 >= 0 }.sorted(by: >) : ([0] + past).filter { $0 + fw <= w }.sorted()
                for y in tops { for x in sides {
                    let f = CGRect(x: x, y: y, width: fw, height: height)
                    if clearOfDial(f) && !blockers.contains(where: { f.intersects($0) })
                        && (!clearOfMeter || f.maxX <= meter.minX - 6 || f.minX >= meter.maxX + 6) { return f }
                } }
                return nil
            }
            // A smaller frame fits wherever a larger one does, so the largest height can be found by halving.
            var low: CGFloat = 0, high = min(h, w / aspect), best = place(high, clearOfMeter: false)
            if best == nil {
                for _ in 0..<24 {
                    let mid = (low + high) / 2
                    if let f = place(mid, clearOfMeter: false) { low = mid; best = f } else { high = mid }
                }
            }
            let height = best?.height ?? 0
            frame = place(height, clearOfMeter: true) ?? best ?? CGRect(x: 0, y: 0, width: 0, height: 0)
        }

        // The reading and the meter sit wholly on the picture or wholly off it, never across its edge. When the picture is at least
        // 2.2 readings wide and 3 high, the reading goes 12 pt inside its top corner on the meter's side (kept in the safe area,
        // dropped below any cut-out it meets); otherwise it stays in the meter's column, under the status pill and at least 6 pt off
        // the picture. If its first place is not free it takes the other. The meter stays in its column starting 8 pt below the reading, or
        // moves 6 pt inside the picture (trimmed to it) or 6 pt off it, whichever moves it less; under 120 pt it is not worth showing.
        let columnLeft = !dialLeft, fixed = keyRects + [lens(R), status] + (swap.map { [$0] } ?? [])
        func free(_ q: CGRect, _ others: [CGRect]) -> Bool {
            q.width > 0 && q.height > 0 && safeRect.contains(q) && !obstacles.contains { q.intersects($0) } && !others.contains { q.intersects($0) }
        }
        func wholly(_ q: CGRect, inset: CGFloat) -> Bool {
            frame.insetBy(dx: inset, dy: inset).contains(q) || !frame.insetBy(dx: -6, dy: -6).intersects(q)
        }
        let inner = frame.insetBy(dx: 12, dy: 12)
        var inside = CGRect(x: columnLeft ? inner.minX : inner.maxX - reading.width, y: inner.minY, width: reading.width, height: reading.height)
        inside.origin = CGPoint(x: max(safeRect.minX, min(inside.minX, safeRect.maxX - inside.width)),
                                y: max(safeRect.minY, min(inside.minY, safeRect.maxY - inside.height)))
        for _ in 0...cutouts.count {
            guard let c = cutouts.first(where: { inside.intersects($0) }) else { break }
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
                            keys: keyRects, lens: lens(R), meter: meter, reading: reading, status: status, swap: swap)
    }
}
