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

    /// The owner's phones and the Duo's three postures, with the insets each reports.
    private var layouts: [(name: String, layout: ScreenLayout)] {
        [("17 Pro", WaistLevelLayout.resolve(size: CGSize(width: 402, height: 874), safe: EdgeInsets(top: 62, leading: 0, bottom: 34, trailing: 0), division: nil, occlusions: [])),
         ("17e", WaistLevelLayout.resolve(size: CGSize(width: 390, height: 844), safe: EdgeInsets(top: 47, leading: 0, bottom: 34, trailing: 0), division: nil, occlusions: [])),
         ("SE", WaistLevelLayout.resolve(size: CGSize(width: 375, height: 667), safe: EdgeInsets(top: 20, leading: 0, bottom: 0, trailing: 0), division: nil, occlusions: [])),
         // As the Duo simulator logs it folded: no top inset, the status island on the trailing side.
         ("Duo folded", WaistLevelLayout.resolve(size: CGSize(width: 466, height: 678), safe: EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 84), division: nil,
                                                 occlusions: [CGRect(x: 399.7, y: 29.3, width: 37, height: 37), CGRect(x: 382, y: 0, width: 84, height: 174)])),
         ("Duo book", WaistLevelLayout.resolve(size: CGSize(width: 890, height: 626), safe: EdgeInsets(), division: CGRect(x: 437, y: 0, width: 16, height: 626), occlusions: [])),
         ("Duo tabletop", WaistLevelLayout.resolve(size: CGSize(width: 626, height: 890), safe: EdgeInsets(), division: CGRect(x: 0, y: 437, width: 626, height: 16), occlusions: []))]
    }

    func testEveryStyleKeeps44pt() {
        for size in layouts.map(\.layout.panel.size) + [CGSize(width: 375, height: 283)] {
            for s in CameraStyle.all { for (area, r) in StylePanel.layout(style: s, size: size).frames where area != .meter && area != .roll {
                XCTAssertGreaterThanOrEqual(min(r.width, r.height), 44, "\(s.id).\(area) \(size)") } }
        }
    }

    /// The 44 pt rule is about what a finger lands on: each lens ring is a band, not its cell.
    func testLensRingBandsKeep44pt() {
        let style = CameraStyle.named("lensRings")
        for (name, l) in layouts {
            let g = LensRingGeometry.fit(StylePanel.layout(style: style, size: l.panel.size).frames[.rings]!.size)
            // SE's panel is too short for three 44 pt rings and a release; 36 pt is the most it holds.
            XCTAssertGreaterThanOrEqual(g.band, name == "SE" ? 35.98 : 44, name)
            XCTAssertGreaterThanOrEqual(g.release, 44, name)
            XCTAssertLessThanOrEqual(g.release, 56, name)
        }
    }

    func testSettingsGearClearsEveryControl() {
        for (name, l) in layouts {
            for s in CameraStyle.all {
                let (frames, gear) = StylePanel.layout(style: s, size: l.panel.size)
                XCTAssertTrue(CGRect(origin: .zero, size: l.panel.size).contains(gear), "\(s.id) \(name)")
                for (area, f) in frames {
                    XCTAssertFalse(StylePanel.overlaps(area, f, gear), "\(s.id).\(area) on \(name)")
                    XCTAssertGreaterThan(f.width, 0, "\(s.id).\(area)")
                }
            }
        }
    }

    /// The Duo simulator can't unfold, so the open postures are drawn here: TEST_RUNNER_LAT_RENDER_BOOK=1 xcodebuild test …
    @MainActor func testRenderBookAndTabletop() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LAT_RENDER_BOOK"] == "1", "renders only on request")
        let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../design/screens/styles").standardized
        let model = CameraStylePicker.makePreviewModel(), readout = ExposureReadout()
        let postures = [("book", CGSize(width: 890, height: 626), CGRect(x: 437, y: 0, width: 16, height: 626)),
                        ("table", CGSize(width: 626, height: 890), CGRect(x: 0, y: 437, width: 626, height: 16))]
        for s in CameraStyle.all { for (name, size, fold) in postures {
            let l = WaistLevelLayout.resolve(size: size, safe: EdgeInsets(), division: fold, occlusions: [])
            let page = ZStack(alignment: .topLeading) {
                Ink.base
                Color.white.opacity(0.06).frame(width: fold.width, height: fold.height).offset(x: fold.minX, y: fold.minY)
                Color(white: 0.12).frame(width: l.glass.width, height: l.glass.height).offset(x: l.glass.minX, y: l.glass.minY)
                if let c = l.caption {
                    BookCaption(roll: model.roll).frame(width: c.width, height: c.height).offset(x: c.minX, y: c.minY)
                }
                StylePanel(style: s, model: model, readout: readout, size: l.panel.size, interactive: false, capture: { false }, onSettings: {})
                    .frame(width: l.panel.width, height: l.panel.height).offset(x: l.panel.minX, y: l.panel.minY)
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .environment(\.colorScheme, .dark)
            let r = ImageRenderer(content: page)
            r.scale = 2
            try XCTUnwrap(r.uiImage?.pngData()).write(to: out.appendingPathComponent("\(s.id)-\(name).png"))
        } }
    }

    func testPanelLayoutNeverTrapsOnADegenerateSize() {
        for s in CameraStyle.all { for size in [CGSize(width: 649, height: 0), .zero, CGSize(width: 44, height: 44), CGSize(width: 100, height: 30)] {
            let g = StylePanel.layout(style: s, size: size).gear
            XCTAssertTrue(g.minX.isFinite && g.minY.isFinite, "\(s.id) \(size)")
        } }
    }
}
