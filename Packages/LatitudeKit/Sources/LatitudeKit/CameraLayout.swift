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
/// Values come from the Liquid Glass mockup (05-glass.html, sections 3 and 4); where one would break a layout rule, the rule wins.
public struct CameraLayout: Sendable, Equatable {
    /// The viewfinder: the picture's shape (3:4 upright, 4:3 on a wide screen, unless the picture's own shape differs), as large as fits.
    /// Upright it spans the width under the status pill, ending above the dial's ring (on a short phone it starts at the top and the
    /// ring covers its foot); on a wide screen it spans the height on the side away from the dial.
    public let frame: CGRect
    public let dial: DialShape
    public let dialCentre: CGPoint
    public let dialRadius: CGFloat
    public let dialIndex: CGFloat       // radians, the direction of the index mark from the centre (y grows downward)
    public let keys: [CGRect]           // five: shutter, ISO, aperture, focus, white balance
    public let lens: CGRect
    /// The meter's bar, 34 wide, on the picture's edge away from the dial. Zero height when no place gives it 120 pt.
    public let meter: CGRect
    /// The readout strip (shutter · aperture · ISO · white balance · EV): along the picture's foot upright, along its top (a phone on
    /// its side) or foot (a tall wide screen) on the side away from the dial. Zero height on a short phone, where the ring covers that place.
    public let reading: CGRect
    public let status: CGRect
    /// Where a toast or a chip (the value while turning, the lock, a refusal) sits: just above the readout, or below it when the
    /// readout runs along the top.
    public let callout: CGRect
    /// Four 44 pt slots: settings, pro, gallery, swap. Upright, a column at the top right under the status pill; in a side strip below
    /// its cut-outs where the screen has one; on a wide screen the swap goes first, in the corner on the dial's side.
    public let tools: [CGRect]
    public var swap: CGRect? { dial == .quarter ? tools[3] : nil }    // swapping hands only matters with a quarter dial
    /// The ring's inner edge: the band between it and the rim carries the knurl, the ticks and the labels, and takes the turn.
    public var labelBandInner: CGFloat { dialRadius - 38 }

    public static func resolve(size: CGSize, safe: Insets, fold: CGRect? = nil, cutouts: [CGRect] = [],
                               pictureIsWide: Bool? = nil, hand: Hand = .right, readingHeight: CGFloat = 30) -> CameraLayout {
        let w = max(0, size.width), h = max(0, size.height)
        let wide = w > h, small = !wide && h < 700
        let dialLeft = wide && hand == .left
        // With a home bar (any bottom inset) nothing tappable sits in the bottom 34 pt.
        let bottom = h - (safe.bottom > 0 ? max(34, safe.bottom) : 0)
        let safeRect = CGRect(x: safe.left, y: safe.top, width: max(0, w - safe.left - safe.right), height: max(0, bottom - safe.top))
        let obstacles = cutouts + (fold.map { [$0] } ?? [])
        // Upright the status pill heads the screen, centred: the picture and the tool column start under it.
        let statusTop = wide ? safe.top + 8 : safe.top + 1

        // The tools. A side strip is a right inset at least a key wide that has a cut-out in it (the status icons).
        let strip = CGRect(x: w - safe.right, y: 0, width: safe.right, height: h)
        let stripTop = cutouts.filter { strip.width >= 52 && $0.intersects(strip) }.map(\.maxY).max()
        // A column starts 8 pt below the lowest cut-out in its way (the strip's status icons, or a corner cut-out), and upright under the pill.
        let columnX = stripTop != nil ? strip.midX - 22 : w - safe.right - 56
        let columnTop = max(stripTop.map { $0 + 8 } ?? (wide ? safe.top + 12 : statusTop + 52),
                            (cutouts.filter { $0.intersects(CGRect(x: columnX, y: 0, width: 44, height: h)) }.map(\.maxY).max() ?? -.infinity) + 8)
        let tools: [CGRect] = (0..<4).map { i in
            let step = CGFloat(wide ? 3 - i : i) * 52     // wide, the swap leads, in the corner
            if wide && stripTop == nil {
                return CGRect(x: dialLeft ? safe.left + 12 + step : w - safe.right - 56 - step, y: safe.top + 12, width: 44, height: 44)
            }
            return CGRect(x: columnX, y: columnTop + step, width: 44, height: 44)
        }

        // The dial. Upright, one 205 pt ring rising from the bottom edge (its centre on the edge, or 25 pt below it on a short phone
        // with no home bar), keys on a circle 74 pt inside the rim, 32 degrees apart (the mockup's 31 would put
        // the ISO and focus keys on the lens's socket), the lens 68 pt above the centre.
        let tableR: CGFloat, centre: CGPoint, index: CGFloat, step: CGFloat, tableKeyWidth: CGFloat, lensRadius: CGFloat
        if wide {
            tableR = max(0, min(300, 0.62 * h))
            centre = CGPoint(x: dialLeft ? safe.left + 6 : w - safe.right - 6, y: h - 34)
            index = dialLeft ? -.pi / 4 : -3 * .pi / 4
            (step, tableKeyWidth, lensRadius) = (18.5, 52, 32)
        } else {
            tableR = 205
            centre = CGPoint(x: safeRect.midX, y: bottom + (small && safe.bottom == 0 ? 25 : 34))
            index = -.pi / 2
            (step, tableKeyWidth, lensRadius) = (32, 58, 33)
        }
        // The key circle and the lens offset follow the dial radius.
        func keyRadius(_ R: CGFloat) -> CGFloat { wide ? 0.68 * R : R - 74 }
        func along(_ angle: CGFloat, _ distance: CGFloat) -> CGPoint {
            CGPoint(x: centre.x + distance * cos(angle), y: centre.y + distance * sin(angle))
        }
        func lens(_ R: CGFloat) -> CGRect {
            let c = along(index, wide ? 0.31 * R : 68)
            return CGRect(x: c.x - lensRadius, y: c.y - lensRadius, width: 2 * lensRadius, height: 2 * lensRadius)
        }

        // Keys on a circle about the dial centre, symmetric about the index. If the circle puts them on the lens
        // socket, within 1 pt of each other or outside the safe area, push them out toward the band, then narrow them (not under 44).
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
            // A wide dial larger than the 196 pt reference grows its keys with it: grown sizes first, largest first, the height shrinking
            // with the width, down to the table's width; then the table's sizes. The first that fits is kept.
            let grow = wide && R > 196 ? R / 196 : 1
            let widest = grow > 1 ? min(max(52 * grow, 44), 64) : tableKeyWidth, tallest = grow > 1 ? min(max(44 * grow, 44), 54) : 44
            let grown = stride(from: widest, to: tableKeyWidth, by: -2).map { width in
                CGSize(width: width, height: tallest - (tallest - 44) * (widest - width) / max(widest - 44, 1))
            }
            for key in grown + stride(from: tableKeyWidth, through: 44, by: -2).map({ CGSize(width: $0, height: 44) }) {
                let width = key.width, band = R - 38 - hypot(width / 2, key.height / 2)
                var radius = min(keyRadius(R), band)
                while radius <= band {
                    let k = place(radius, key)
                    if fits(k) { return k }
                    radius += 0.5
                }
            }
            return nil
        }
        // If the keys cannot fit (on a short wide screen the keys either side of the 45-degree index cannot clear each other at 0.62h),
        // grow the dial: wide, up to the height above its centre inside the safe area; upright, up to 215.
        var R = tableR, found = keys(R)
        while found == nil, R + 1 <= (wide ? centre.y - safe.top : 215) {
            R += 1
            found = keys(R)
        }
        // shortcut: keys keep the table placement even if they overlap on screens narrower than any iOS 26 iPhone (upright under about
        // 300 pt, wide under 320 pt); upgrade if such screens are supported.
        let keyRects = found ?? place(min(keyRadius(R), R - 38 - hypot(tableKeyWidth / 2, 22)), CGSize(width: tableKeyWidth, height: 44))
        let ringTop = centre.y - R

        // The picture: its own shape, as large as fits. Upright it starts 8 pt under the pill unless that runs it more than 20 pt under
        // the ring, when it starts at the safe area's top and the ring covers its foot. Wide it stands on the side away from the dial.
        let aspect: CGFloat = (pictureIsWide ?? wide) ? 4 / 3 : 3 / 4
        let fw = min(w, h * aspect), fh = fw / aspect
        let frame: CGRect
        if wide {
            frame = CGRect(x: dialLeft ? w - fw : 0, y: (h - fh) / 2, width: fw, height: fh)
        } else {
            let under = statusTop + 52
            frame = CGRect(x: (w - fw) / 2, y: min(under + fh <= ringTop + 20 ? under : safe.top, h - fh), width: fw, height: fh)
        }
        let overlap = frame.intersection(safeRect), picture = overlap.isNull ? safeRect : overlap

        // Wide, the status, readout and meter keep to the picture on the side away from the dial and off the fold.
        var lo = picture.minX, hi = picture.maxX
        if wide {
            if dialLeft { lo = max(lo, centre.x + R + 12, fold.map { $0.maxX } ?? -.infinity) }
            else { hi = min(hi, centre.x - R - 12, fold.map { $0.minX } ?? .infinity) }
            hi = max(hi, lo)
        }

        // One that would sit under a cut-out slides inward past the cut-out's inner edge plus 8 pt, or if that collides, drops below it
        // plus 8 pt. A move can land under another cut-out, so it repeats (bounded) until the item is under none.
        var placed = keyRects + [lens(R)] + tools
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
        // The pill: 44 tall for the touch (the glass is drawn 32), up to 300 wide, clear of the meter's column on either side.
        let statusWidth = max(120, min(300, (wide ? hi - lo : safeRect.width) - 2 * 56))
        let status = clear(CGRect(x: (wide ? (lo + hi) / 2 : safeRect.midX) - statusWidth / 2, y: statusTop, width: statusWidth, height: 44))

        // The meter's column: 10 pt in from the picture's edge away from the dial, 40 pt down from its top.
        let meterX = wide && dialLeft ? hi - 10 - 34 : (wide ? lo : picture.minX) + 10
        let column = CGRect(x: meterX, y: 0, width: 34, height: h)
        let meterTop = max(max(frame.minY, safeRect.minY) + 40, ((cutouts + [status]).filter { $0.intersects(column) }.map(\.maxY).max() ?? -.infinity) + 8)
        let readingH = max(0, readingHeight)
        var reading: CGRect
        if !wide {
            let x = picture.minX + 12, foot = min(frame.maxY - 8, ringTop - 18, safeRect.maxY)
            reading = CGRect(x: x, y: foot - readingH, width: max(0, picture.maxX - 12 - x), height: small ? 0 : readingH)
        } else if h < 500 {
            // A phone on its side: along the picture's top, under the pill and beside the meter.
            let x = dialLeft ? lo + 12 : meterX + 34 + 12, right = dialLeft ? meterX - 12 : hi - 12
            reading = CGRect(x: x, y: status.maxY, width: max(0, right - x), height: readingH)
        } else {
            reading = CGRect(x: lo + 12, y: min(frame.maxY, safeRect.maxY) - 14 - readingH, width: max(0, hi - lo - 24), height: readingH)
        }
        reading = clear(reading)

        // The meter runs 312 pt (its bars, the limit and the lost-highlights figure), stopping 8 pt short of the picture's foot, the
        // ring and a readout under it; under 120 pt it is not worth showing.
        var limit = min(frame.maxY, safeRect.maxY) - 8
        if !wide { limit = min(limit, ringTop - 8) }
        if reading.height > 0, reading.minY > meterTop, reading.maxX > meterX, reading.minX < meterX + 34 { limit = min(limit, reading.minY - 8) }
        var meter = CGRect(x: meterX, y: meterTop, width: 34, height: max(0, min(312, limit - meterTop)))
        if meter.height < 120 || obstacles.contains(where: meter.intersects) || placed.contains(where: meter.intersects) {
            meter = CGRect(x: meterX, y: meterTop, width: 34, height: 0)
        }

        // The callout: centred just above the readout (or the ring, where there is none), or under a readout along the top.
        let calloutWidth = max(0, min(340, wide ? reading.width : safeRect.width - 24))
        let calloutMid = wide ? reading.midX : safeRect.midX
        let calloutY = wide && h < 500 ? reading.maxY + 8 : (reading.height > 0 ? reading.minY : ringTop - 18) - 8 - 44
        let callout = CGRect(x: calloutMid - calloutWidth / 2, y: calloutY, width: calloutWidth, height: 44)

        return CameraLayout(frame: frame, dial: wide ? .quarter : .half, dialCentre: centre, dialRadius: R, dialIndex: index,
                            keys: keyRects, lens: lens(R), meter: meter, reading: reading, status: status, callout: callout, tools: tools)
    }
}
