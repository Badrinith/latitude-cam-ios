import CoreGraphics

enum PanelArea: String, CaseIterable { case meter, roll, focus, shut, ap, wind, rel, rew, loupe, rings }

/// A CSS-grid-style layout: named areas over a grid, with column and row weights.
struct PanelArrangement {
    let areas: [[PanelArea]]
    let columns: [CGFloat]
    let rows: [CGFloat]

    /// Weights are fractions of the space left after padding and gaps.
    func frames(in size: CGSize, padding: CGFloat = 12, gap: CGFloat = 8) -> [PanelArea: CGRect] {
        func tracks(_ w: [CGFloat], total: CGFloat) -> [(start: CGFloat, size: CGFloat)] {
            let free = total - 2 * padding - gap * CGFloat(w.count - 1)
            let sum = w.reduce(0, +)
            var at = padding
            return w.map { weight in
                defer { at += free * weight / sum + gap }
                return (at, free * weight / sum)
            }
        }
        let xs = tracks(columns, total: size.width), ys = tracks(rows, total: size.height)
        var out: [PanelArea: CGRect] = [:]
        for (r, row) in areas.enumerated() {
            for (c, area) in row.enumerated() {
                let cell = CGRect(x: xs[c].start, y: ys[r].start, width: xs[c].size, height: ys[r].size)
                out[area] = out[area].map { $0.union(cell) } ?? cell
            }
        }
        return out
    }
}

/// A circular quarter arc of knobs around the release in the bottom-right corner (not the prototype's ellipse, which overlapped on small panels).
enum ArcPlacement {
    static func frames(in size: CGSize, padding: CGFloat = 12) -> [PanelArea: CGRect] {
        let pw = size.width - 2 * padding, ph = size.height - 2 * padding
        let m = min(pw, ph)
        let rs = min(max(0.34 * m, 64), 110)
        let c = CGPoint(x: pw - rs / 2, y: ph - rs / 2)
        var ks = min(0.30 * m, 120), radius = min(c.x, c.y) - ks / 2
        for _ in 0..<2 {
            radius = min(c.x, c.y) - ks / 2
            ks = min(ks, 0.518 * radius - 8)
        }
        func at(_ deg: CGFloat, _ r: CGFloat) -> CGPoint {
            CGPoint(x: c.x + r * cos(deg * .pi / 180), y: c.y + r * sin(deg * .pi / 180))
        }
        func box(_ p: CGPoint, _ s: CGFloat) -> CGRect { CGRect(x: p.x - s / 2, y: p.y - s / 2, width: s, height: s) }
        var out: [PanelArea: CGRect] = [.rel: box(c, rs)]
        for (a, deg) in [(PanelArea.focus, CGFloat(180)), (.ap, 210), (.shut, 240), (.wind, 270)] { out[a] = box(at(deg, radius), ks) }
        let mid = (rs / 2 + radius - ks / 2) / 2, ls = min(56, radius - ks / 2 - rs / 2 - 16)
        out[.loupe] = box(at(200, mid), ls)
        out[.rew] = box(at(250, mid), ls)
        let wind = out[.wind]!, shut = out[.shut]!, ap = out[.ap]!
        let a = CGRect(x: 0, y: 0, width: wind.minX - 8, height: min(shut.minY, ap.minY) - 8)
        let b = CGRect(x: 0, y: 0, width: shut.minX - 8, height: ap.minY - 8)
        let column = CGRect(x: 0, y: 0, width: out[.focus]!.minX - 8, height: ph)   // a wide panel's whole left column
        let free = [a, b, column].max { $0.width * $0.height < $1.width * $1.height }!
        let mh = min(free.height * 0.62, 90)
        out[.meter] = CGRect(x: 0, y: 0, width: free.width, height: mh)
        out[.roll] = CGRect(x: 0, y: mh + 4, width: free.width, height: max(0, free.height - mh - 4))
        return out.mapValues { $0.offsetBy(dx: padding, dy: padding) }
    }
}
