import XCTest
import SwiftUI
@testable import LatitudeCam

final class CameraStyleTests: XCTestCase {
    private var sePanel: CGSize {
        WaistLevelLayout.resolve(size: CGSize(width: 375, height: 667),
                                 safe: EdgeInsets(top: 20, leading: 0, bottom: 0, trailing: 0),
                                 division: nil, occlusions: []).panel.size
    }

    func testUnknownIdFallsBack() {
        XCTAssertEqual(CameraStyle.named("nope").id, .thumbArc)
        XCTAssertEqual(CameraStyle.named("").id, .thumbArc)
        XCTAssertEqual(CameraStyle.named("drums").id, .drums)
    }

    func testTenStylesInOrder() { XCTAssertEqual(CameraStyle.all.map(\.id), CameraStyleID.allCases) }

    func testEveryArrangementHasEachAreaOnce() {
        for s in CameraStyle.all where !s.arc {
            for a in [s.tall!, s.wide!] {
                let names = Set(a.areas.flatMap { $0 })
                let need: Set<PanelArea> = s.rings
                    ? [.meter, .roll, .rings, .wind, .rew, .loupe]
                    : [.meter, .roll, .focus, .shut, .ap, .wind, .rel, .rew, .loupe]
                XCTAssertEqual(names, need, "\(s.id)")
                // Each area's cells must fill their bounding box, so it is one rectangle.
                for n in names {
                    let cells = a.areas.enumerated().flatMap { r, row in row.enumerated().compactMap { c, x in x == n ? (r, c) : nil } }
                    let rs = Set(cells.map(\.0)), cs = Set(cells.map(\.1))
                    XCTAssertEqual(cells.count, rs.count * cs.count, "\(s.id).\(n)")
                    XCTAssertEqual(rs.max()! - rs.min()! + 1, rs.count, "\(s.id).\(n)")
                    XCTAssertEqual(cs.max()! - cs.min()! + 1, cs.count, "\(s.id).\(n)")
                }
                XCTAssertEqual(a.columns.count, a.areas[0].count, "\(s.id)")
                XCTAssertEqual(a.rows.count, a.areas.count, "\(s.id)")
            }
        }
    }

    func testFramesStayInsideAndDontOverlap() {
        let sizes = [CGSize(width: 375, height: 283), sePanel, CGSize(width: 402, height: 380), CGSize(width: 418, height: 582), CGSize(width: 606, height: 411)]
        for s in CameraStyle.all { for size in sizes {
            let f = s.frames(in: size)
            let bounds = CGRect(origin: .zero, size: size).insetBy(dx: -0.5, dy: -0.5)
            f.values.forEach { XCTAssertTrue(bounds.contains($0), "\(s.id) \(size)") }
            let items = Array(f)
            for i in items.indices { for j in items.indices where j > i {
                XCTAssertFalse(collide(s, items[i], items[j]), "\(s.id) \(size) \(items[i].key)/\(items[j].key)")
            } }
        } }
    }

    // Arc controls are round: compare inscribed circles; meter/roll and grid cells compare as rects.
    private func collide(_ s: CameraStyle, _ p: (key: PanelArea, value: CGRect), _ q: (key: PanelArea, value: CGRect)) -> Bool {
        let square: Set<PanelArea> = [.meter, .roll]
        let rp = min(p.value.width, p.value.height) / 2, rq = min(q.value.width, q.value.height) / 2
        func centre(_ r: CGRect) -> CGPoint { CGPoint(x: r.midX, y: r.midY) }
        guard s.arc, !(square.contains(p.key) && square.contains(q.key)) else {
            let x = p.value.intersection(q.value)
            return !x.isNull && x.width > 0.5 && x.height > 0.5
        }
        func gap(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
        if !square.contains(p.key) && !square.contains(q.key) { return gap(centre(p.value), centre(q.value)) < rp + rq - 0.5 }
        let (round, rect, r) = square.contains(p.key) ? (q.value, p.value, rq) : (p.value, q.value, rp)
        let cc = centre(round)
        let nearest = CGPoint(x: min(max(cc.x, rect.minX), rect.maxX), y: min(max(cc.y, rect.minY), rect.maxY))
        return gap(cc, nearest) < r - 0.5
    }

    func testGridFramesHonourPaddingGapAndWeights() {
        let a = PanelArrangement(areas: [[.meter, .meter], [.focus, .shut]], columns: [1, 3], rows: [1, 1])
        let f = a.frames(in: CGSize(width: 140, height: 100))
        XCTAssertEqual(f[.meter]!, CGRect(x: 12, y: 12, width: 116, height: 34))
        XCTAssertEqual(f[.focus]!, CGRect(x: 12, y: 54, width: 27, height: 34))
        XCTAssertEqual(f[.shut]!, CGRect(x: 47, y: 54, width: 81, height: 34))
    }

    func testEveryStyleKeeps44ptOnSE() {
        for size in [sePanel, CGSize(width: 375, height: 283)] {
            for s in CameraStyle.all { for (area, r) in s.frames(in: size) where area != .meter && area != .roll {
                XCTAssertGreaterThanOrEqual(min(r.width, r.height), 44, "\(s.id).\(area) \(size)") } }
        }
    }

    func testSettingsGearClearsEveryControl() {
        let fold = CGRect(x: 441, y: 0, width: 8, height: 626)
        let layouts = [
            WaistLevelLayout.resolve(size: CGSize(width: 402, height: 874), safe: EdgeInsets(top: 62, leading: 0, bottom: 34, trailing: 0), division: nil, occlusions: []),
            WaistLevelLayout.resolve(size: CGSize(width: 375, height: 667), safe: EdgeInsets(top: 20, leading: 0, bottom: 0, trailing: 0), division: nil, occlusions: []),
            WaistLevelLayout.resolve(size: CGSize(width: 890, height: 626), safe: EdgeInsets(), division: fold, occlusions: []),
        ]
        for l in layouts {
            for s in CameraStyle.all {
                let (frames, gear) = StylePanel.layout(style: s, size: l.panel.size)
                XCTAssertTrue(CGRect(origin: .zero, size: l.panel.size).contains(gear), "\(s.id)")
                for (area, f) in frames {
                    XCTAssertFalse(f.intersects(gear), "\(s.id).\(area) at \(l.panel.size)")
                    XCTAssertGreaterThan(f.width, 0, "\(s.id).\(area)")
                }
            }
        }
    }
}
