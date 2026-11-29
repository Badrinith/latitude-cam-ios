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
    public let frame: CGRect            // the viewfinder: 3:4 upright, 4:3 on a wide screen
    public let dial: DialShape
    public let dialCentre: CGPoint
    public let dialRadius: CGFloat
    public let dialIndex: CGFloat       // radians, the direction of the index mark from the centre (y grows downward)
    public let keys: [CGRect]           // five: shutter, ISO, aperture, focus, white balance
    public let lens: CGRect
    public let meter: CGRect
    public let reading: CGRect
    public let status: CGRect
    public let swap: CGRect?            // only with a quarter dial
    public var labelBandInner: CGFloat { dialRadius - 43 }

    public static func resolve(size: CGSize, safe: Insets, fold: CGRect? = nil, cutouts: [CGRect] = [], hand: Hand = .right) -> CameraLayout {
        let w = max(0, size.width), h = max(0, size.height)
        let wide = w > h, small = !wide && h < 700
        let dialLeft = wide && hand == .left
        // With a home bar (any bottom inset) nothing tappable sits in the bottom 34 pt.
        let bottom = h - (safe.bottom > 0 ? max(34, safe.bottom) : 0)
        let safeRect = CGRect(x: safe.left, y: safe.top, width: w - safe.left - safe.right, height: bottom - safe.top)
        let obstacles = cutouts + (fold.map { [$0] } ?? [])

        // The dial, from the mockup table.
        let R: CGFloat, centre: CGPoint, index: CGFloat, tableKeyRadius: CGFloat, step: CGFloat
        let tableKeyWidth: CGFloat, lensOffset: CGFloat, lensRadius: CGFloat
        if wide {
            R = max(0, min(300, 0.62 * h))
            centre = CGPoint(x: dialLeft ? safe.left + 6 : w - safe.right - 6, y: h - 34)
            index = dialLeft ? -.pi / 4 : -3 * .pi / 4
            (tableKeyRadius, step, tableKeyWidth, lensOffset, lensRadius) = (0.68 * R, 18.5, 52, 0.31 * R, 32)
        } else if small {
            R = 180
            centre = CGPoint(x: w / 2, y: h - 8)
            index = -.pi / 2
            (tableKeyRadius, step, tableKeyWidth, lensOffset, lensRadius) = (100, 34, 48, 40, 24)
        } else {
            R = max(0, min(196, w / 2 - 5))
            centre = CGPoint(x: w / 2, y: h - 34)
            index = -.pi / 2
            (tableKeyRadius, step, tableKeyWidth, lensOffset, lensRadius) = (R - 82, 35, 52, 46, 32)
        }
        func along(_ angle: CGFloat, _ distance: CGFloat) -> CGPoint {
            CGPoint(x: centre.x + distance * cos(angle), y: centre.y + distance * sin(angle))
        }
        let lensCentre = along(index, lensOffset)
        let lens = CGRect(x: lensCentre.x - lensRadius, y: lensCentre.y - lensRadius, width: 2 * lensRadius, height: 2 * lensRadius)

        // Keys on a circle about the dial centre, symmetric about the index. If the table's circle puts them on the lens
        // socket, on each other or outside the safe area, push them out toward the label band, then narrow them (not under 44).
        func place(_ radius: CGFloat, _ key: CGSize) -> [CGRect] {
            (0..<5).map { i in
                let p = along(index + CGFloat(i - 2) * step * .pi / 180, radius)
                return CGRect(x: p.x - key.width / 2, y: p.y - key.height / 2, width: key.width, height: key.height)
            }
        }
        func fits(_ k: [CGRect]) -> Bool {
            let socket = lens.insetBy(dx: -7, dy: -7)
            return k.allSatisfy { r in safeRect.contains(r) && !r.intersects(socket) && !obstacles.contains { r.intersects($0) } }
                && k.indices.allSatisfy { i in k[(i + 1)...].allSatisfy { !k[i].intersects($0) } }
        }
        func band(_ key: CGSize) -> CGFloat { R - 43 - hypot(key.width / 2, key.height / 2) }
        let tableKey = CGSize(width: tableKeyWidth, height: 44)
        var keys = place(min(tableKeyRadius, band(tableKey)), tableKey)
        search: for width in stride(from: tableKeyWidth, through: 44, by: -2) {
            let key = CGSize(width: width, height: 44)
            var radius = min(tableKeyRadius, band(key))
            while radius <= band(key) {
                let k = place(radius, key)
                if fits(k) { keys = k; break search }
                radius += 0.5
            }
        }

        // The frame: the largest true-shaped rectangle in its area, stepping around any cut-out.
        let aspect: CGFloat = wide ? 4 / 3 : 3 / 4
        func fit(_ r: CGRect) -> CGRect {
            let fw = max(0, min(r.width, r.height * aspect))
            return CGRect(x: r.midX - fw / 2, y: r.minY, width: fw, height: fw / aspect)
        }
        var area: CGRect
        if wide {
            area = CGRect(x: 0, y: 0, width: w, height: h)
        } else if small {
            area = CGRect(x: 0, y: 20, width: w, height: h - 20)
        } else {
            // Clear of the dial on a phone: start at 104, or higher if the full-width frame would reach the dial.
            let dialTop = centre.y - R, top = max(0, min(104, dialTop - w / aspect))
            area = CGRect(x: 0, y: top, width: w, height: dialTop - top)
        }
        for c in cutouts where area.intersects(c) {
            let sides = [
                CGRect(x: area.minX, y: area.minY, width: c.minX - area.minX, height: area.height),
                CGRect(x: c.maxX, y: area.minY, width: area.maxX - c.maxX, height: area.height),
                CGRect(x: area.minX, y: area.minY, width: area.width, height: c.minY - area.minY),
                CGRect(x: area.minX, y: c.maxY, width: area.width, height: area.maxY - c.maxY),
            ]
            area = sides.max { fit($0).width < fit($1).width }!
        }

        // Status, reading and meter: on a wide screen they go to the side away from the dial, which also keeps them off the fold.
        func awaySide(_ inset: CGFloat, _ width: CGFloat) -> CGFloat {
            dialLeft ? w - safe.right - inset - width : safe.left + inset
        }
        let statusTop = max(wide ? 12 : small ? 24 : 54, safe.top)
        let status = CGRect(x: wide ? awaySide(14, 120) : safeRect.midX - 60, y: statusTop, width: 120, height: 44)
        let reading = CGRect(x: awaySide(14, 120), y: max(wide ? 70 : small ? 74 : 116, status.maxY + 8), width: 120, height: 64)
        let meter = CGRect(x: awaySide(10, 30), y: max(wide ? 190 : small ? 150 : 206, reading.maxY + 8),
                           width: 30, height: max(0, wide ? h - 260 : small ? 150 : 240))
        let swap = wide ? CGRect(x: dialLeft ? safe.left + 12 : w - safe.right - 56, y: safe.top + 12, width: 44, height: 44) : nil

        return CameraLayout(frame: fit(area), dial: wide ? .quarter : .half, dialCentre: centre, dialRadius: R, dialIndex: index,
                            keys: keys, lens: lens, meter: meter, reading: reading, status: status, swap: swap)
    }
}
