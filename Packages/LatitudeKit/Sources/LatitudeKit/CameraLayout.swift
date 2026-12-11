import CoreGraphics

/// The hand that holds the phone. It matters only on a wide screen, where the dial goes to that hand's bottom corner.
public enum Hand: String, Sendable, Codable { case right, left }

public enum DialShape: Sendable, Equatable { case half, quarter }

/// A foldable's hinge, where there is one: the Duo reports no fold region while it lies flat, so the layout is told.
public enum Hinge: Sendable, Equatable { case none, open, halfOpen }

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
    /// Upright it spans the width under the film key, ending above the dial's ring (on a short phone it starts at the top and the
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
    /// Where a toast or a chip (the value while turning, the lock, a refusal) sits: just above the film rail, or below it when the
    /// readout runs along the top.
    public let callout: CGRect
    /// The film rail: the loaded film's name with its neighbours, just above the readout (or the ring, where there is none), or under
    /// a readout along the top.
    public let film: CGRect
    /// The tool buttons, `toolSide` square, in `Slot` order. Never in the safe insets, so never under a side strip's status icons.
    /// Upright, a column at the picture's right edge, at a 60 pt pitch, reset beside Pro (the swap is not shown: zero). Wide, a block of two columns in the
    /// corner just above the ring, on the dial's side of the fold, in the thumb's reach; the nearest slots go to Pro and its reset.
    public let tools: [CGRect]
    public enum Slot: Int, CaseIterable, Sendable { case settings, pro, gallery, swap, lens, reset, flip }
    public static let toolSide: CGFloat = 52
    /// The film rail's height: a 44 pt touch for one line of the film's name, with its neighbours (the glass is drawn 36).
    public static let filmHeight: CGFloat = 44
    public subscript(slot: Slot) -> CGRect { tools[slot.rawValue] }
    public var swap: CGRect? { dial == .quarter ? tools[Slot.swap.rawValue] : nil }    // swapping hands only matters with a quarter dial
    /// Everything radial on the dial (ticks, numerals, the index, type) grows with it; the 196 pt dial is the reference.
    public var dialScale: CGFloat { Self.scale(dialRadius) }
    static func scale(_ R: CGFloat) -> CGFloat { min(max(R / 196, 0.9), 1.3) }
    /// The width of the ring's printed band. The quarter ring's grows with its type and holds the value under the index and its mark
    /// line too (50 pt at scale 1); the half ring's is 38, its mark line just clear of the top key's cap.
    public let labelBand: CGFloat
    /// The ring's inner edge: the band between it and the rim carries the knurl, the ticks and the labels, and takes the turn.
    public var labelBandInner: CGFloat { dialRadius - labelBand }

    public static func resolve(size: CGSize, safe: Insets, fold: CGRect? = nil, cutouts: [CGRect] = [],
                               pictureIsWide: Bool? = nil, hand: Hand = .right, readingHeight: CGFloat = 30, hinge: Hinge = .none) -> CameraLayout {
        let w = max(0, size.width), h = max(0, size.height)
        let wide = w > h, small = !wide && h < 700, shape: DialShape = wide ? .quarter : .half
        // The open Duo's fold runs down the screen: the picture fills the screen across it. Half open and held like a laptop, the
        // fold runs across: the picture takes the top screen and every control the bottom one.
        // The Duo's status strip (a cut-out at least 60 wide, taller than wide, down the right edge from the top) also says open: the hinge may report late
        // or not at all while the phone lies flat, and the picture must still fill the screen.
        let dualStrip = cutouts.contains { $0.width >= 60 && $0.height > $0.width && $0.maxX >= w - 1 && $0.minY <= 1 }
        let fullScreen = wide && (hinge != .none || dualStrip || fold.map { $0.height > $0.width } == true)
        // With no region reported, the fold is taken as 40 pt across the middle.
        let split = !wide && hinge == .halfOpen ? (fold.flatMap { $0.width > $0.height ? $0 : nil } ?? CGRect(x: 0, y: h / 2 - 20, width: w, height: 40)) : nil
        let dialLeft = wide && hand == .left
        // With a home bar (any bottom inset) nothing tappable sits in the bottom 34 pt.
        let bottom = h - (safe.bottom > 0 ? max(34, safe.bottom) : 0)
        let safeRect = CGRect(x: safe.left, y: safe.top, width: max(0, w - safe.left - safe.right), height: max(0, bottom - safe.top))
        let obstacles = cutouts + (fold.map { [$0] } ?? [])
        // Upright the film key (a 52 pt capsule) heads the screen, centred: the picture starts 4 pt under it.
        let statusTop = wide ? safe.top + 8 : safe.top + 1, under = statusTop + Self.toolSide + 4

        // Upright, the tools: a column 8 pt in from the safe edge, 8 pt under the picture's top (under the key on a short phone) and
        // 8 pt below any cut-out in its way, in the order settings, Pro, gallery, the lens picker, the camera switch; reset, shown with
        // Pro, sits beside Pro on the picture's side, so the column never reaches the film rail. Wide, they are placed once the ring is known (below).
        let side = Self.toolSide, pitch = side + 8
        let columnX = safeRect.maxX - 8 - side
        let columnTop = max(small ? statusTop + side : under + 8, (cutouts.filter { $0.intersects(CGRect(x: columnX, y: 0, width: side, height: h)) }.map(\.maxY).max() ?? -.infinity) + 8)
        let columnRow: [Slot: CGFloat] = [.settings: 0, .pro: 1, .gallery: 2, .lens: 3, .flip: 4, .reset: 5]
        // A side strip (the Duo's: a right inset wider than a tool, its status icons at the top) carries the tools, folded and open,
        // in a column under the icons, off the picture, as the owner asked. Upright there is no swap (no quarter dial).
        let stripOrder: [Slot] = wide ? [.settings, .pro, .gallery, .lens, .flip, .reset, .swap] : [.settings, .pro, .gallery, .lens, .flip, .reset]
        let stripTop = (cutouts.filter { $0.maxX > w - safe.right }.map(\.maxY).max() ?? safe.top) + 8
        let strip: [CGRect]? = safe.right >= side + 8 && stripTop + CGFloat(stripOrder.count) * pitch - 8 <= bottom ? {
            var t = Array(repeating: CGRect.zero, count: Slot.allCases.count)
            for (i, slot) in stripOrder.enumerated() {
                t[slot.rawValue] = CGRect(x: w - safe.right + (safe.right - side) / 2, y: stripTop + CGFloat(i) * pitch, width: side, height: side)
            }
            return t
        }() : nil
        var tools: [CGRect] = strip ?? (wide ? [] : Slot.allCases.map { slot in
            if slot == .reset { return CGRect(x: columnX - pitch, y: columnTop + pitch, width: side, height: side) }
            return columnRow[slot].map { CGRect(x: columnX, y: columnTop + $0 * pitch, width: side, height: side) } ?? .zero
        })
        // Split, with no strip: a row just under the fold, from the right, on the bottom screen.
        if let split, strip == nil {
            tools = Slot.allCases.map { slot in
                columnRow[slot].map { CGRect(x: safeRect.maxX - 8 - side - $0 * pitch, y: split.maxY + 8, width: side, height: side) } ?? .zero
            }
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
        // shortcut: a wide screen too short for the keys inside the full band (none is an iPhone or the Duo) falls back to the half ring's 38.
        var fullBand = wide
        func bandWidth(_ R: CGFloat) -> CGFloat { fullBand ? 50 * scale(R) : 38 }
        func keys(_ R: CGFloat) -> [CGRect]? {
            let socket = lens(R).insetBy(dx: -7, dy: -7), blocked = obstacles + tools.filter { $0.width > 0 }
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
                let width = key.width, band = R - bandWidth(R) - hypot(width / 2, key.height / 2) - 0.01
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
        if found == nil, fullBand {
            fullBand = false
            R = tableR; found = keys(R)
            while found == nil, R + 1 <= centre.y - safe.top {
                R += 1
                found = keys(R)
            }
        }
        // shortcut: keys keep the table placement even if they overlap on screens narrower than any iOS 26 iPhone (upright under about
        // 300 pt, wide under 320 pt); upgrade if such screens are supported.
        let ringTop = centre.y - R
        let keyRects = found ?? place(min(keyRadius(R), R - bandWidth(R) - hypot(tableKeyWidth / 2, 22)), CGSize(width: tableKeyWidth, height: 44))

        // The picture: its own shape, as large as fits. Upright it starts 8 pt under the pill unless that runs it more than 20 pt under
        // the ring, when it starts at the safe area's top and the ring covers its foot. Wide it stands on the side away from the dial,
        // ending 8 pt short of the ring, so the ring and the keys never sit on it.
        let aspect: CGFloat = (pictureIsWide ?? wide) ? 4 / 3 : 3 / 4
        let beside = wide ? max(0, dialLeft ? safeRect.maxX - (centre.x + R + 8) : centre.x - R - 8 - safeRect.minX) : w
        let fw = min(w, h * aspect, beside), fh = fw / aspect
        let frame: CGRect
        if fullScreen {
            // Full screen, left of a side strip: the picture fills it edge to edge (its overflow, top and bottom or at the sides, falls off
            // the screen), and the dial, keys and readings sit over it.
            let across = strip == nil ? w : w - safe.right
            let fw = max(across, h * aspect), fh = fw / aspect
            frame = CGRect(x: (across - fw) / 2, y: (h - fh) / 2, width: fw, height: fh)
        } else if let split {
            let top = safe.top, fh0 = max(0, split.minY - top)
            let fw = min(w, fh0 * aspect), fh = fw / aspect
            frame = CGRect(x: (w - fw) / 2, y: split.minY - fh, width: fw, height: fh)
        } else if wide {
            frame = CGRect(x: dialLeft ? safeRect.maxX - fw : safeRect.minX, y: (h - fh) / 2, width: fw, height: fh)
        } else {
            frame = CGRect(x: (w - fw) / 2, y: min(under + fh <= ringTop + 20 ? under : safe.top, h - fh), width: fw, height: fh)
        }
        let overlap = frame.intersection(safeRect), picture = overlap.isNull ? safeRect : overlap

        // Wide, the tools: in rows going up from 8 pt above the ring, two to a row from the safe edge on the dial's side (more to a row
        // only where there are not rows enough), on the dial's side of the fold and 8 pt clear of every cut-out. Not with a side strip.
        if wide && strip == nil {
            func valid(_ r: CGRect) -> Bool {
                safeRect.contains(r) && !cutouts.contains { r.intersects($0.insetBy(dx: -8, dy: -8)) }
                    && (fold.map { dialLeft ? r.maxX <= $0.minX - 8 : r.minX >= $0.maxX + 8 } ?? true)
            }
            var cells: [CGRect] = []
            for columns in 2...8 where cells.count < Slot.allCases.count {
                cells = []
                var y = ringTop - 8 - side
                while y >= safeRect.minY, cells.count < Slot.allCases.count {
                    for c in 0..<columns {
                        let x = dialLeft ? safeRect.minX + 8 + CGFloat(c) * pitch : safeRect.maxX - 8 - side - CGFloat(c) * pitch
                        let r = CGRect(x: x, y: y, width: side, height: side)
                        if valid(r) { cells.append(r) }
                    }
                    y -= pitch
                }
            }
            // shortcut: a wide screen with no room above the ring stacks the rest along its top; no supported screen is that short.
            while cells.count < Slot.allCases.count {
                let c = CGFloat(cells.count)
                cells.append(CGRect(x: dialLeft ? safeRect.minX + 8 + c * pitch : safeRect.maxX - 8 - side - c * pitch, y: safeRect.minY + 8, width: side, height: side))
            }
            // The cell nearest the thumb (just above the ring, at the edge) takes Pro, then reset, the gallery, the lens picker, the camera
            // switch, settings, the swap.
            let order: [Slot] = [.pro, .reset, .gallery, .lens, .flip, .settings, .swap]
            tools = Array(repeating: .zero, count: Slot.allCases.count)
            for (slot, cell) in zip(order, cells) { tools[slot.rawValue] = cell }
        }

        // Wide, the status, readout and meter keep to the picture on the side away from the dial and off the fold.
        var lo = picture.minX, hi = picture.maxX
        if wide {
            if dialLeft { lo = max(lo, centre.x + R + 12, fold.map { $0.maxX } ?? -.infinity) }
            else { hi = min(hi, centre.x - R - 12, fold.map { $0.minX } ?? .infinity) }
            // Tools that had to go over the picture keep the pill and the readings off them.
            for t in tools where t.width > 0 && strip == nil {
                if dialLeft, t.maxX > lo { lo = max(lo, t.maxX + 12) } else if !dialLeft, t.minX < hi { hi = min(hi, t.minX - 12) }
            }
            hi = max(hi, lo)
        }

        // One that would sit under a cut-out slides inward past the cut-out's inner edge plus 8 pt, or if that collides, drops below it
        // plus 8 pt. A move can land under another cut-out, so it repeats (bounded) until the item is under none.
        var placed = keyRects + [lens(R)] + tools.filter { $0.width > 0 }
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
        // The film key: a 52 pt capsule, up to 300 wide, clear of the meter's column on either side.
        let statusWidth = max(120, min(300, (wide ? hi - lo : safeRect.width) - 2 * 56))
        var status = clear(CGRect(x: (wide ? (lo + hi) / 2 : safeRect.midX) - statusWidth / 2, y: statusTop, width: statusWidth, height: Self.toolSide))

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
        // ... and short of the film rail and the callout over it, which cross its column except under a readout along the top.
        let below = wide && h < 500
        if !below { limit = min(limit, (reading.height > 0 ? reading.minY : ringTop - 18) - 8 - Self.filmHeight - 8 - 44 - 8) }
        var meter = CGRect(x: meterX, y: meterTop, width: 34, height: max(0, min(312, limit - meterTop)))
        if meter.height < 120 || obstacles.contains(where: meter.intersects) || placed.contains(where: meter.intersects) {
            meter = CGRect(x: meterX, y: meterTop, width: 34, height: 0)
        }

        // The film rail, then the callout over it: centred just above the readout (upright, above the ring where there is no readout),
        // or under a readout along the top.
        let calloutWidth = max(0, min(340, wide ? reading.width : safeRect.width - 24))
        let mid = wide ? reading.midX : safeRect.midX
        var film = CGRect(x: mid - calloutWidth / 2, y: below ? reading.maxY + 8 : (reading.height > 0 ? reading.minY : ringTop - 18) - 8 - Self.filmHeight,
                          width: calloutWidth, height: Self.filmHeight)
        var callout = CGRect(x: mid - calloutWidth / 2, y: below ? film.maxY + 8 : film.minY - 8 - 44, width: calloutWidth, height: 44)

        if let split {
            // The bottom screen: under the tools, the film rail, then the readout; the meter keeps to the picture's edge, above the fold.
            let under = (tools.filter { $0.width > 0 && $0.minY > split.minY }.map(\.maxY).max() ?? split.maxY) + 8
            let railWidth = max(0, min(340, safeRect.width - 24))
            film = CGRect(x: safeRect.midX - railWidth / 2, y: under, width: railWidth, height: Self.filmHeight)
            reading = CGRect(x: safeRect.minX + 12, y: film.maxY + 8, width: max(0, safeRect.width - 24), height: readingH)
            if reading.maxY > ringTop - 8 { reading.size.height = 0 }
            callout = CGRect(x: safeRect.midX - railWidth / 2, y: split.minY - 8 - 44, width: railWidth, height: 44)
            let m = CGRect(x: meterX, y: meterTop, width: 34, height: max(0, min(312, min(frame.maxY, split.minY) - 8 - meterTop)))
            meter = m.height < 120 || cutouts.contains(where: m.intersects) || m.intersects(status) ? CGRect(x: meterX, y: meterTop, width: 34, height: 0) : m
        }
        // Upright, on a phone tall enough, three zones so nothing floats over the picture, as the owner asked:
        // - the top bar: settings left of the film key, Pro right of it; reset (shown with Pro) under Pro, at the picture's corner;
        // - a row on the dark panel under the picture (over the film rail if the ring leaves no room): the gallery at the left, the lens wheel
        //   (every back lens and the front camera, one at a time) at the right, so there is no camera switch of its own;
        // - the dial. The meter stops short of the callout.
        // A cut-out across the top bar (a corner camera), or a picture reaching the foot of the screen, keeps the column.
        let bar = CGRect(x: reading.minX, y: statusTop, width: reading.width, height: side)
        if !wide, !small, strip == nil, split == nil, !cutouts.contains(where: { $0.intersects(bar) }), frame.maxY + 4 + side <= safeRect.maxY {
            // Every key 52 pt and inside the readout's edges, so none stands out past the column: settings and Pro in the top bar,
            // reset under Pro, the gallery and the lens wheel in the row.
            let left = reading.minX, right = reading.maxX - side
            let top = max(safeRect.minY, statusTop - 3)   // up to the safe edge: the keys' 3 pt side wall below them ends in the bar, clear of the picture
            status = CGRect(x: left + side + 4, y: top, width: max(0, right - 4 - (left + side + 4)), height: side)   // 4 pt gaps: the film key keeps its full line
            func clear(_ r: CGRect) -> Bool {
                let near = CGPoint(x: min(max(centre.x, r.minX), r.maxX), y: min(max(centre.y, r.minY), r.maxY))
                return hypot(near.x - centre.x, near.y - centre.y) > R
            }
            // Under the picture where the ring leaves room at the sides; on a shorter phone, over the film rail.
            let under = frame.maxY + 4
            let row = clear(CGRect(x: left, y: under, width: side, height: side)) && clear(CGRect(x: right, y: under, width: side, height: side))
                ? under : film.minY - 12 - side
            tools = Slot.allCases.map { slot in
                switch slot {
                case .settings: CGRect(x: left, y: top, width: side, height: side)
                case .pro: CGRect(x: right, y: top, width: side, height: side)
                case .reset: CGRect(x: right, y: max(frame.minY, status.maxY) + 8, width: side, height: side)
                case .gallery: CGRect(x: left, y: row, width: side, height: side)
                case .lens: CGRect(x: right, y: row, width: side, height: side)
                case .flip, .swap: .zero
                }
            }
            if row < under { callout.origin.y = row - 8 - 44 }     // the row over the film rail: the callout above it
            let mTop = max(meter.minY, status.maxY + 8)
            meter = CGRect(x: left, y: mTop,     // in line with settings and the gallery
                           width: meter.width, height: max(0, min(meter.maxY, callout.minY - 8) - mTop))
            if meter.height < 120 { meter.size.height = 0 }
        }
        return CameraLayout(frame: frame, dial: shape, dialCentre: centre, dialRadius: R, dialIndex: index,
                            keys: keyRects, lens: lens(R), meter: meter, reading: reading, status: status, callout: callout, film: film, tools: tools, labelBand: bandWidth(R))
    }

    /// The lens wheel opened out under a finger: `width` × `height`, its trailing edge on the lens slot's, centred on the slot, then
    /// lifted over the picture (not past the film rail or the readout above it) until it is 4 pt clear of the ring, and narrowed
    /// from its leading edge if that is not enough. It never covers the dial.
    public func openWheel(width: CGFloat = 176, height: CGFloat = 60) -> CGRect {
        let slot = self[.lens]
        func clear(_ r: CGRect) -> Bool {
            let near = CGPoint(x: min(max(dialCentre.x, r.minX), r.maxX), y: min(max(dialCentre.y, r.minY), r.maxY))
            return hypot(near.x - dialCentre.x, near.y - dialCentre.y) >= dialRadius + 4
        }
        let ceiling = [film, reading].filter { $0.height > 0 && $0.maxY <= slot.minY }.map { $0.maxY + 4 }.max() ?? frame.minY
        var r = CGRect(x: slot.maxX - width, y: slot.midY - height / 2, width: width, height: height)
        while !clear(r), r.minY - 1 >= ceiling { r.origin.y -= 1 }
        while !clear(r), r.width - 1 >= slot.width { r.origin.x += 1; r.size.width -= 1 }
        return r
    }
}
