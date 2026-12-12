import SwiftUI
import UIKit
import XCTest
import LatitudeKit
@testable import Latitude2

/// The Retouch group as VoiceOver reads it, and the editor's spot operations.
@MainActor final class RetouchPanelTests: XCTestCase {
    /// SwiftUI builds its accessibility tree only while an assistive client is on (see `MaskPanelTests`).
    private typealias SetAutomation = @convention(c) (Bool) -> Void
    private static var automation: (set: SetAutomation, was: Bool)?

    override class func setUp() {
        super.setUp()
        guard let lib = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW),
              let set = dlsym(lib, "_AXSSetAutomationEnabled"), let get = dlsym(lib, "_AXSAutomationEnabled") else { return }
        let setter = unsafeBitCast(set, to: SetAutomation.self)
        automation = (setter, unsafeBitCast(get, to: (@convention(c) () -> Bool).self)())
        setter(true)
    }

    override class func tearDown() {
        if let a = automation { a.set(a.was) }
        super.tearDown()
    }

    private func model() throws -> EditorModel {
        let d = try Darkroom(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), library: MemoryPhotoLibrary())
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        return EditorModel(negative: n, darkroom: d)
    }

    private struct Host: View {
        let model: EditorModel
        let luma: LumaImage?
        @State var settings = RetouchSettings()
        var body: some View {
            ScrollView {
                RetouchPanel(model: model, settings: $settings, luma: { luma }).frame(width: 400)
            }
            .frame(width: 400, height: 1200)
        }
    }

    struct Element { let label: String, value: String, hint: String, traits: UIAccessibilityTraits, frame: CGRect, object: NSObject }

    private var window: UIWindow?

    private func elements(_ model: EditorModel, luma: LumaImage? = nil, reusing: Bool = false) -> [Element] {
        let window: UIWindow
        if reusing, let w = self.window {
            window = w
        } else {
            self.window?.isHidden = true
            window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 1200))
            window.rootViewController = UIHostingController(rootView: Host(model: model, luma: luma))
            window.makeKeyAndVisible()
        }
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        var out: [Element] = [], seen = Set<ObjectIdentifier>()
        func walk(_ o: NSObject, depth: Int) {
            guard depth < 60, seen.insert(ObjectIdentifier(o)).inserted, out.count < 200 else { return }
            if o.isAccessibilityElement {
                out.append(Element(label: o.accessibilityLabel ?? "", value: o.accessibilityValue ?? "", hint: o.accessibilityHint ?? "",
                                   traits: o.accessibilityTraits, frame: o.accessibilityFrame, object: o))
                return
            }
            if let kids = o.accessibilityElements, !kids.isEmpty {
                for case let k as NSObject in kids { walk(k, depth: depth + 1) }
            } else if let v = o as? UIView {
                for s in v.subviews { walk(s, depth: depth + 1) }
            }
        }
        walk(window, depth: 0)
        self.window = window
        return out
    }

    private func settle(_ seconds: Double = 0.3) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    /// Runs the main loop until `done` holds, up to a minute (the finders are slow in a debug build).
    private func wait(_ done: () -> Bool) {
        let deadline = Date().addingTimeInterval(60)
        while !done(), Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        settle(0.1)
    }

    private func find(_ all: [Element], _ label: String) throws -> Element { try XCTUnwrap(all.first { $0.label == label }, label) }

    /// The synthetic picture of `RetouchFinderTests`: a gentle gradient with dark specks multiplied in.
    private func speckImage(_ specks: [(x: Double, y: Double, sigma: Double, depth: Double)]) -> LumaImage {
        let w = 400, h = 300
        var v = (0..<w * h).map { Float(-2.5 + 0.3 * Double($0 % w) / Double(w)) }
        for s in specks {
            let reach = Int(5 * s.sigma)
            for y in max(0, Int(s.y) - reach)...min(h - 1, Int(s.y) + reach) {
                for x in max(0, Int(s.x) - reach)...min(w - 1, Int(s.x) + reach) {
                    let d2 = pow(Double(x) - s.x, 2) + pow(Double(y) - s.y, 2)
                    v[y * w + x] += Float(log2(1 - s.depth * exp(-d2 / (2 * s.sigma * s.sigma))))
                }
            }
        }
        return LumaImage(width: w, height: h, values: v)
    }

    private var three: LumaImage { speckImage([(80.3, 60.2, 1.5, 0.10), (200.6, 70.4, 2, 0.15), (320.2, 90.7, 2.5, 0.20)]) }

    private func flat() -> LumaImage { LumaImage(width: 200, height: 150, values: [Float](repeating: -2.5, count: 200 * 150)) }

    func testThePanelReadsOutWithItsExactLabels() throws {
        let all = elements(try model())
        XCTAssertEqual(all.filter { $0.traits.contains(.button) }.map(\.label), ["Heal", "Clone", "Find dust"])
        XCTAssertTrue(try find(all, "Heal").traits.contains(.selected))
        XCTAssertFalse(try find(all, "Clone").traits.contains(.selected))
        XCTAssertFalse(try find(all, "Find dust").traits.contains(.notEnabled))
        let size = try find(all, "Brush size")
        XCTAssertEqual(size.value, "2.0%"); XCTAssertTrue(size.traits.contains(.adjustable))
        XCTAssertNotNil(all.first { $0.label == "Tap the picture to heal a spot." })
        XCTAssertNil(all.first { $0.label == "Delete spot" })
        for e in all where e.traits.contains(.button) || e.traits.contains(.adjustable) { XCTAssertGreaterThanOrEqual(e.frame.height, 44, e.label); XCTAssertGreaterThanOrEqual(e.frame.width, 44, e.label) }
    }

    func testCloneLightsAndHealGoesOut() throws {
        var all = elements(try model())
        XCTAssertTrue(try find(all, "Clone").object.accessibilityActivate()); settle()
        all = elements(try model(), reusing: true)
        XCTAssertTrue(try find(all, "Clone").traits.contains(.selected))
        XCTAssertFalse(try find(all, "Heal").traits.contains(.selected))
    }

    func testFindDustAddsThreeSpotsInOneUndoStep() throws {
        let m = try model()
        let all = elements(m, luma: three)
        XCTAssertTrue(try find(all, "Find dust").object.accessibilityActivate())
        wait { m.recipe.spots.count == 3 }
        XCTAssertEqual(m.recipe.spots.count, 3)
        XCTAssertTrue(m.recipe.spots.allSatisfy { $0.kind == .heal })
        m.undo()
        XCTAssertTrue(m.recipe.spots.isEmpty)
        XCTAssertFalse(m.canUndo)
        m.redo()
        XCTAssertEqual(m.recipe.spots.count, 3)
    }

    func testTheNotesFollowFindDust() throws {
        let m = try model()
        var all = elements(m, luma: three)
        XCTAssertTrue(try find(all, "Find dust").object.accessibilityActivate())
        wait { m.recipe.spots.count == 3 }
        all = elements(m, reusing: true)
        XCTAssertNotNil(all.first { $0.label == "Found by measuring the picture. Nothing is generated." })
        XCTAssertNil(all.first { $0.label == "Tap the picture to heal a spot." })
        m.undo()
        all = elements(m, reusing: true)
        XCTAssertNotNil(all.first { $0.label == "Tap the picture to heal a spot." })

        let none = try model()
        all = elements(none, luma: flat())
        XCTAssertTrue(try find(all, "Find dust").object.accessibilityActivate())
        wait { elements(none, reusing: true).contains { $0.label == "No dust found." } }
        all = elements(none, reusing: true)
        XCTAssertNotNil(all.first { $0.label == "No dust found." })
        XCTAssertTrue(none.recipe.spots.isEmpty)
        XCTAssertFalse(none.canUndo)
    }

    func testAPictureThatCannotBeMeasuredDoesNotSayNoDust() throws {
        let m = try model()
        var all = elements(m, luma: nil)
        XCTAssertTrue(try find(all, "Find dust").object.accessibilityActivate())
        settle()
        all = elements(m, reusing: true)
        XCTAssertNil(all.first { $0.label == "No dust found." })
        XCTAssertNotNil(all.first { $0.label == RetouchPanel.unreadable })
    }

    func testAt100SpotsFindDustIsOffAndSaysWhy() throws {
        let m = try model()
        for i in 0..<100 { XCTAssertNotNil(m.addSpot(at: SIMD2(0.1 + 0.008 * Double(i), 0.5), radius: 0.01, kind: .heal, luma: nil, aspect: 1)) }
        XCTAssertNil(m.addSpot(at: SIMD2(0.5, 0.2), radius: 0.01, kind: .heal, luma: nil, aspect: 1))
        XCTAssertEqual(m.recipe.spots.count, 100)
        XCTAssertEqual(m.addSpots([SIMD3(0.5, 0.2, 0.01)], in: flat()), 0)
        let all = elements(m)
        let find = try find(all, "Find dust")
        XCTAssertTrue(find.traits.contains(.notEnabled))
        XCTAssertEqual(find.hint, "A photo keeps at most 100 spots.")
        XCTAssertNotNil(all.first { $0.label == "A photo keeps at most 100 spots." })
        XCTAssertNil(all.first { $0.label == "Tap the picture to heal a spot." })
    }

    func testAddSpotWithoutLumaPutsTheSourceThreeRadiiAside() throws {
        let m = try model()
        let id = try XCTUnwrap(m.addSpot(at: SIMD2(0.4, 0.5), radius: 0.02, kind: .clone, luma: nil, aspect: 1))
        var s = try XCTUnwrap(m.recipe.spots.first)
        XCTAssertEqual(s.id, id); XCTAssertEqual(s.kind, .clone)
        XCTAssertEqual(s.sx, 0.46, accuracy: 1e-9); XCTAssertEqual(s.sy, 0.5)
        XCTAssertEqual(m.selectedSpotID, id)
        _ = m.addSpot(at: SIMD2(0.95, 0.5), radius: 0.02, kind: .heal, luma: nil, aspect: 1)
        s = m.recipe.spots[1]
        XCTAssertEqual(s.sx, 0.89, accuracy: 1e-9)      // to the left: 3R to the right is outside
        _ = m.addSpot(at: SIMD2(2, -1), radius: 5, kind: .heal, luma: nil, aspect: 1)
        XCTAssertEqual(m.recipe.spots[2].x, 1); XCTAssertEqual(m.recipe.spots[2].radius, 0.1)
    }

    func testDeleteAndSwitchAreOneUndoStepEach() throws {
        let m = try model()
        let id = try XCTUnwrap(m.addSpot(at: SIMD2(0.4, 0.5), radius: 0.02, kind: .heal, luma: nil, aspect: 1))
        var all = elements(m)
        XCTAssertEqual(try find(all, "Switch to clone").hint, "Changes the selected spot.")
        XCTAssertTrue(try find(all, "Switch to clone").object.accessibilityActivate()); settle()
        XCTAssertEqual(m.recipe.spots[0].kind, .clone)
        all = elements(m, reusing: true)
        XCTAssertNotNil(all.first { $0.label == "Switch to heal" })
        m.undo()
        XCTAssertEqual(m.recipe.spots[0].kind, .heal)      // the switch was its own step; the add is still there
        XCTAssertEqual(m.recipe.spots.count, 1)
        all = elements(m, reusing: true)
        let delete = try find(all, "Delete spot")
        XCTAssertTrue(delete.traits.contains(.button))
        XCTAssertGreaterThanOrEqual(delete.frame.height, 44); XCTAssertGreaterThanOrEqual(delete.frame.width, 44)
        XCTAssertTrue(delete.object.accessibilityActivate()); settle()
        XCTAssertTrue(m.recipe.spots.isEmpty); XCTAssertNil(m.selectedSpotID)
        m.undo()
        XCTAssertEqual(m.recipe.spots.count, 1)
        XCTAssertEqual(m.recipe.spots[0].id, id)
        XCTAssertNil(m.selectedSpot)                       // back, and not selected
    }

    func testTheSelectionGoesWhenItsSpotDoes() throws {
        let m = try model()
        _ = m.addSpot(at: SIMD2(0.4, 0.5), radius: 0.02, kind: .heal, luma: nil, aspect: 1)
        XCTAssertNotNil(m.selectedSpot)
        m.undo()
        XCTAssertNil(m.selectedSpot)
        m.redo()
        XCTAssertNil(m.selectedSpot)                       // the same spot is back, but not selected
        m.selectedSpotID = m.recipe.spots[0].id
        XCTAssertNotNil(m.selectedSpot)
        m.reset()
        XCTAssertNil(m.selectedSpotID)
        m.undo()                                           // undoing the reset
        XCTAssertEqual(m.recipe.spots.count, 1)
        XCTAssertNil(m.selectedSpotID)
    }

    func testBrushSizeResizesTheSelectedSpotAndResetsOnADoubleTap() throws {
        let m = try model()
        var all = elements(m)
        var size = try find(all, "Brush size")
        size.object.accessibilityIncrement(); size.object.accessibilityIncrement(); settle()
        all = elements(m, reusing: true)
        XCTAssertEqual(try find(all, "Brush size").value, "2.2%")
        XCTAssertFalse(m.canUndo)                            // no spot selected: only the brush changes

        _ = m.addSpot(at: SIMD2(0.4, 0.5), radius: 0.05, kind: .heal, luma: nil, aspect: 1)
        all = elements(m, reusing: true)
        size = try find(all, "Brush size")
        XCTAssertEqual(size.value, "5.0%")                   // the selected spot's size
        size.object.accessibilityDecrement(); settle()
        XCTAssertEqual(m.recipe.spots[0].radius, 0.049, accuracy: 1e-9)

        let reset = try XCTUnwrap(size.object.accessibilityCustomActions?.first { $0.name == "Reset" })
        _ = reset.actionHandler?(reset); settle()
        XCTAssertEqual(m.recipe.spots[0].radius, 0.02, accuracy: 1e-9)
        all = elements(m, reusing: true)
        XCTAssertEqual(try find(all, "Brush size").value, "2.0%")
        m.undo(); m.undo()
        XCTAssertEqual(m.recipe.spots[0].radius, 0.05, accuracy: 1e-9)      // add, then each change, one step apiece
        XCTAssertEqual(m.recipe.spots.count, 1)
    }

    func testADragOnBrushSizeIsOneUndoStep() throws {
        let m = try model()
        let id = try XCTUnwrap(m.addSpot(at: SIMD2(0.4, 0.5), radius: 0.05, kind: .heal, luma: nil, aspect: 1))
        m.beginGesture()
        for r in [0.04, 0.03, 0.02] { m.setSpot(id) { $0.radius = r } }
        m.endGesture()
        XCTAssertEqual(m.recipe.spots[0].radius, 0.02)
        m.undo()
        XCTAssertEqual(m.recipe.spots[0].radius, 0.05)
        m.setSpot(id) { $0.radius = 0.05 }
        m.setSpot(id) { $0.sx = .nan }                      // out of range or not a number never gets in
        XCTAssertEqual(m.recipe.spots[0].sx, 0.5, accuracy: 1)
        XCTAssertTrue(m.recipe.spots[0].sx.isFinite)
    }

    func testFindDustSkipsWhatASpotAlreadyCovers() throws {
        let m = try model()
        XCTAssertEqual(m.findDust(luma: three), 3)
        XCTAssertEqual(m.findDust(luma: three), 0)
        XCTAssertEqual(m.recipe.spots.count, 3)
    }
}
