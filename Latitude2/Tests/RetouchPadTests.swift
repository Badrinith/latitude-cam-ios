import SwiftUI
import UIKit
import XCTest
import LatitudeKit
@testable import Latitude2

/// The Retouch pad: where a touch lands on the picture, what a tap and a drag do to the spots, and how VoiceOver reads them.
@MainActor final class RetouchPadTests: XCTestCase {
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

    private let full = CGSize(width: 6000, height: 4000)
    private let picture = CGSize(width: 300, height: 400)     // the canvas of a picture turned a quarter
    private let crop = Crop(quarterTurns: 1, flipped: true, straighten: 7)

    private func model() throws -> EditorModel {
        let d = try Darkroom(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), library: MemoryPhotoLibrary())
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        let m = EditorModel(negative: n, darkroom: d)
        m.change { $0.crop = self.crop }
        return m
    }

    private func context() -> RetouchPadContext { RetouchPadContext(picture: picture, fullSize: full, settings: RetouchSettings(), luma: nil) }

    /// A whole touch: down at `from`, along `via`, up at the last.
    private func touch(_ pad: inout RetouchTouching, _ m: EditorModel, from: CGPoint, via: [CGPoint] = []) {
        let c = context()
        pad.touch(from, from: from, c, model: m)
        for p in via { pad.touch(p, from: from, c, model: m) }
        pad.lift(c, model: m)
    }

    private func canvas(_ s: RetouchSpot, _ part: RetouchMath.Part) -> CGPoint {
        RetouchMath.canvasPoint(part == .source ? SIMD2(s.sx, s.sy) : SIMD2(s.x, s.y), in: picture, crop: crop, fullSize: full)!
    }

    func testCanvasPointInvertsBrushPoint() {
        var rng = SystemRandomNumberGenerator()
        for _ in 0..<20 {
            let q = CGPoint(x: .random(in: 30...270, using: &rng), y: .random(in: 40...360, using: &rng))
            let p = BrushMath.point(q, in: picture, crop: crop, fullSize: full)!
            let back = RetouchMath.canvasPoint(p, in: picture, crop: crop, fullSize: full)!
            XCTAssertEqual(back.x, q.x, accuracy: 1); XCTAssertEqual(back.y, q.y, accuracy: 1)
        }
    }

    func testTapAddsASpotUnderTheFinger() throws {
        let m = try model()
        var pad = RetouchTouching()
        let tap = CGPoint(x: 140, y: 210)
        touch(&pad, m, from: tap)
        let s = try XCTUnwrap(m.recipe.spots.first)
        XCTAssertEqual(m.recipe.spots.count, 1)
        let back = canvas(s, .destination)
        XCTAssertEqual(back.x, tap.x, accuracy: 1); XCTAssertEqual(back.y, tap.y, accuracy: 1)
        XCTAssertEqual(m.selectedSpotID, s.id)
        XCTAssertEqual(s.radius, 0.02)
        XCTAssertFalse(m.gesturing)
    }

    func testATapOnASpotSelectsItAndAddsNothing() throws {
        let m = try model()
        var pad = RetouchTouching()
        touch(&pad, m, from: CGPoint(x: 140, y: 210))
        let first = m.recipe.spots[0].id
        touch(&pad, m, from: CGPoint(x: 60, y: 60))
        XCTAssertEqual(m.recipe.spots.count, 2)
        XCTAssertNotEqual(m.selectedSpotID, first)
        touch(&pad, m, from: canvas(m.recipe.spots[0], .destination).applying(.init(translationX: 5, y: 4)))
        XCTAssertEqual(m.recipe.spots.count, 2)
        XCTAssertEqual(m.selectedSpotID, first)
    }

    func testDragMovesOneCircle() throws {
        let m = try model()
        var pad = RetouchTouching()
        touch(&pad, m, from: CGPoint(x: 140, y: 210))
        let before = m.recipe, s = before.spots[0], src = canvas(s, .source)
        touch(&pad, m, from: src, via: [src.applying(.init(translationX: 10, y: 0)), src.applying(.init(translationX: 25, y: 12)), src.applying(.init(translationX: 30, y: 20))])
        let after = m.recipe.spots[0]
        XCTAssertEqual([after.x, after.y, after.radius], [s.x, s.y, s.radius])
        XCTAssertTrue(after.sx != s.sx && after.sy != s.sy)
        let end = canvas(after, .source)
        XCTAssertEqual(end.x, src.x + 30, accuracy: 1); XCTAssertEqual(end.y, src.y + 20, accuracy: 1)
        XCTAssertEqual(m.selectedSpotID, s.id)
        m.undo()
        XCTAssertEqual(m.recipe, before, "one drag is one undo step")
        XCTAssertEqual(m.recipe.spots[0].id, s.id)
    }

    func testADragOnEmptyPictureDoesNothing() throws {
        let m = try model()
        var pad = RetouchTouching()
        touch(&pad, m, from: CGPoint(x: 60, y: 60), via: [CGPoint(x: 90, y: 90), CGPoint(x: 120, y: 120)])
        XCTAssertTrue(m.recipe.spots.isEmpty)
        XCTAssertFalse(m.gesturing)
    }

    func testDraggedSourceClamps() throws {
        let m = try model()
        var pad = RetouchTouching()
        touch(&pad, m, from: CGPoint(x: 140, y: 210))
        let src = canvas(m.recipe.spots[0], .source)
        touch(&pad, m, from: src, via: [CGPoint(x: -500, y: 900), CGPoint(x: -900, y: 2000)])
        let s = m.recipe.spots[0]
        XCTAssertTrue((0...1).contains(s.sx) && (0...1).contains(s.sy), "\(s.sx) \(s.sy)")
        XCTAssertTrue(s.sx == 0 || s.sx == 1 || s.sy == 0 || s.sy == 1)
    }

    func testACancelledDragEndsItsGesture() throws {
        let m = try model()
        var pad = RetouchTouching()
        touch(&pad, m, from: CGPoint(x: 140, y: 210))
        let src = canvas(m.recipe.spots[0], .source), c = context()
        pad.touch(src, from: src, c, model: m)
        pad.touch(src.applying(.init(translationX: 20, y: 0)), from: src, c, model: m)
        XCTAssertTrue(m.gesturing)
        pad.cancel(model: m)
        XCTAssertFalse(m.gesturing)
        pad.cancel(model: m)
    }

    func testHitPrefersTheNearestAndLaterSpot() {
        let at = { (x: Double) in RetouchMath.canvasPoint(SIMD2(x, 0.5), in: self.picture, crop: Crop(), fullSize: self.full)! }
        func spot(_ x: Double, sx: Double = 0.9) -> RetouchSpot { RetouchSpot(x: x, y: 0.5, sx: sx, sy: 0.1, radius: 0.002) }
        let a = spot(0.50), b = spot(0.51), tied = spot(0.50)
        func hit(_ p: CGPoint, _ spots: [RetouchSpot]) -> (id: UUID, part: RetouchMath.Part)? {
            RetouchMath.hit(p, spots: spots, in: picture, crop: Crop(), fullSize: full)
        }
        XCTAssertEqual(hit(at(0.508), [a, b])?.id, b.id)                    // b is nearer
        XCTAssertEqual(hit(at(0.502), [a, b])?.id, a.id)
        XCTAssertEqual(hit(at(0.50), [a, tied])?.id, tied.id)               // equally near: the later one
        XCTAssertNil(hit(CGPoint(x: at(0.5).x + 60, y: at(0.5).y), [a]))   // past 22 pt
        XCTAssertNotNil(hit(CGPoint(x: at(0.5).x + 21, y: at(0.5).y), [a]))
        let srcPoint = RetouchMath.canvasPoint(SIMD2(a.sx, a.sy), in: picture, crop: Crop(), fullSize: full)!
        XCTAssertEqual(hit(srcPoint, [a])?.part, .source)
        XCTAssertEqual(hit(at(0.5), [a])?.part, .destination)
    }

    // MARK: VoiceOver

    private struct Host: View {
        let model: EditorModel
        var kind: SpotKind = .heal
        var body: some View { RetouchPad(model: model, settings: .constant(RetouchSettings(kind: kind)), fullSize: CGSize(width: 6000, height: 4000), luma: nil).frame(width: 300, height: 400) }
    }

    private struct Element { let label: String, hint: String, traits: UIAccessibilityTraits, frame: CGRect, object: NSObject }

    private var window: UIWindow?

    private func elements(_ model: EditorModel, kind: SpotKind = .heal) -> [Element] {
        window?.isHidden = true
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 400))
        window.rootViewController = UIHostingController(rootView: Host(model: model, kind: kind))
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        var out: [Element] = [], seen = Set<ObjectIdentifier>()
        func walk(_ o: NSObject, depth: Int) {
            guard depth < 60, seen.insert(ObjectIdentifier(o)).inserted, out.count < 200 else { return }
            if o.isAccessibilityElement {
                out.append(Element(label: o.accessibilityLabel ?? "", hint: o.accessibilityHint ?? "", traits: o.accessibilityTraits, frame: o.accessibilityFrame, object: o))
                return
            }
            if let kids = o.accessibilityElements, !kids.isEmpty { for case let k as NSObject in kids { walk(k, depth: depth + 1) } }
            else if let v = o as? UIView { for s in v.subviews { walk(s, depth: depth + 1) } }
        }
        walk(window, depth: 0)
        self.window = window
        return out
    }

    func testThePadAndEachSpotReadOut() throws {
        let m = try model()
        m.addSpot(at: SIMD2(0.3, 0.5), radius: 0.02, kind: .heal, luma: nil, aspect: 1.5)
        m.addSpot(at: SIMD2(0.7, 0.5), radius: 0.02, kind: .clone, luma: nil, aspect: 1.5)
        var all = elements(m)
        let pad = try XCTUnwrap(all.first { $0.label == "Picture" })
        XCTAssertEqual(pad.hint, "Double tap to heal a spot in the middle of the picture.")
        // The pad's default action adds one spot at the centre, selected, as one undo step.
        let before = m.recipe
        _ = pad.object.accessibilityActivate()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        XCTAssertEqual(m.recipe.spots.count, 3)
        let added = try XCTUnwrap(m.recipe.spots.last)
        XCTAssertEqual(m.selectedSpotID, added.id)
        let mid = try XCTUnwrap(RetouchMath.canvasPoint(SIMD2(added.x, added.y), in: picture, crop: crop, fullSize: full))
        XCTAssertEqual(mid.x, picture.width / 2, accuracy: 1); XCTAssertEqual(mid.y, picture.height / 2, accuracy: 1)
        m.undo()
        XCTAssertEqual(m.recipe, before)
        m.selectedSpotID = m.recipe.spots[1].id
        all = elements(m)
        XCTAssertEqual(all.filter { $0.label.hasSuffix("of 2") }.count, 2)
        let heal = try XCTUnwrap(all.first { $0.label == "Heal spot 1 of 2" })
        let clone = try XCTUnwrap(all.first { $0.label == "Clone spot 2 of 2" })
        XCTAssertTrue(clone.traits.contains(.selected)); XCTAssertFalse(heal.traits.contains(.selected))
        for e in [heal, clone] { XCTAssertGreaterThanOrEqual(e.frame.width, 44, e.label); XCTAssertGreaterThanOrEqual(e.frame.height, 44, e.label) }
        func names(_ e: Element) -> [String] { (e.object.accessibilityCustomActions ?? []).map(\.name) }
        let moves = ["Move up", "Move down", "Move left", "Move right", "Move source up", "Move source down", "Move source left", "Move source right"]
        XCTAssertEqual(names(heal), ["Select", "Delete", "Switch to clone"] + moves)
        XCTAssertEqual(names(clone), ["Select", "Delete", "Switch to heal"] + moves)
        let id = m.recipe.spots[0].id
        _ = try XCTUnwrap(heal.object.accessibilityCustomActions?.first { $0.name == "Select" }).actionHandler?(UIAccessibilityCustomAction(name: "", actionHandler: { _ in true }))
        XCTAssertEqual(m.selectedSpotID, id)
        _ = heal.object.accessibilityCustomActions?.first { $0.name == "Switch to clone" }?.actionHandler?(UIAccessibilityCustomAction(name: "", actionHandler: { _ in true }))
        XCTAssertEqual(m.recipe.spots[0].kind, .clone)
        _ = heal.object.accessibilityCustomActions?.first { $0.name == "Delete" }?.actionHandler?(UIAccessibilityCustomAction(name: "", actionHandler: { _ in true }))
        XCTAssertEqual(m.recipe.spots.count, 1)
    }

    func testMoveActionsMoveOneRadiusOnScreenAsOneUndoStep() throws {
        let m = try model()
        m.addSpot(at: SIMD2(0.5, 0.5), radius: 0.02, kind: .heal, luma: nil, aspect: 1.5)
        let spot = m.recipe.spots[0]
        m.selectedSpotID = spot.id
        let e = try XCTUnwrap(elements(m).first { $0.label == "Heal spot 1 of 1" })
        func run(_ n: String) { _ = e.object.accessibilityCustomActions?.first { $0.name == n }?.actionHandler?(UIAccessibilityCustomAction(name: "", actionHandler: { _ in true })) }
        let r = RetouchMath.radius(of: spot, in: picture, crop: crop, fullSize: full)
        let was = canvas(spot, .destination), src = canvas(spot, .source)
        let before = m.recipe
        run("Move right")
        var now = try XCTUnwrap(m.recipe.spots.first)
        XCTAssertEqual(canvas(now, .destination).x - was.x, r, accuracy: 1)
        XCTAssertEqual(canvas(now, .destination).y, was.y, accuracy: 1)
        XCTAssertEqual(canvas(now, .source).x, src.x, accuracy: 0.01)
        XCTAssertEqual(m.selectedSpotID, spot.id)
        m.undo()
        XCTAssertEqual(m.recipe, before)
        run("Move source up")
        now = try XCTUnwrap(m.recipe.spots.first)
        XCTAssertEqual(src.y - canvas(now, .source).y, r, accuracy: 1)
        XCTAssertEqual(canvas(now, .destination).x, was.x, accuracy: 0.01)
    }

    func testAMoveAtTheEdgeClamps() throws {
        let m = try model()
        m.addSpot(at: SIMD2(0.999, 0.999), radius: 0.02, kind: .heal, luma: nil, aspect: 1.5)
        let e = try XCTUnwrap(elements(m).first { $0.label == "Heal spot 1 of 1" })
        for n in ["Move up", "Move down", "Move left", "Move right", "Move source up", "Move source down", "Move source left", "Move source right"] {
            _ = e.object.accessibilityCustomActions?.first { $0.name == n }?.actionHandler?(UIAccessibilityCustomAction(name: "", actionHandler: { _ in true }))
            let s = m.recipe.spots[0]
            for v in [s.x, s.y, s.sx, s.sy] { XCTAssertTrue((0.0...1).contains(v), n) }
        }
    }

    func testThePadHintFollowsTheKind() throws {
        let m = try model()
        XCTAssertEqual(try XCTUnwrap(elements(m, kind: .clone).first { $0.label == "Picture" }).hint, "Double tap to clone a spot in the middle of the picture.")
        XCTAssertEqual(try XCTUnwrap(elements(m, kind: .heal).first { $0.label == "Picture" }).hint, "Double tap to heal a spot in the middle of the picture.")
    }
}
