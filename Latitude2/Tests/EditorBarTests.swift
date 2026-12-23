import LatitudeKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import XCTest
@testable import Latitude2

/// What the bar's groups hold, and what their dials and words do to the edit.
@MainActor final class EditorBarTests: XCTestCase {
    /// SwiftUI builds its accessibility tree only while an assistive client is on, so turn on automation (as KIF does)
    /// rather than depend on VoiceOver or the Accessibility Inspector happening to be running.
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

    private func screen(_ recipe: Recipe = .neutral, _ tab: EditorTab? = nil, _ folder: EditorScreen.Folder? = nil, chosen: UUID? = nil, shotAt: Date = Date()) throws -> EditorScreen {
        let d = try Darkroom(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), library: MemoryPhotoLibrary())
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: shotAt, recipe: recipe, layers: [.processed], processed: true, photosAssetID: nil)
        return EditorScreen(negative: n, darkroom: d, images: FrameImages(developer: d.developer, store: d.store, cacheFolder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)), tab: tab, folder: folder, chosen: chosen, onClose: {})
    }
    private func item(_ s: EditorScreen, _ label: String) throws -> BarItem { try XCTUnwrap(s.items.first { $0.label == label }, label) }
    private func part(_ s: EditorScreen, _ label: String, _ part: String) throws -> BarPart { try XCTUnwrap(item(s, label).parts.first { $0.label == part }, part) }

    /// The owner's rule: simpler, and not one tool lost. Every tool in the tables turns some dial, and no strip names two things alike.
    func testEveryToolIsOnTheBar() throws {
        var labels: Set<String> = []
        for (tab, folders) in [(EditorTab.film, [nil, .effects, .looks]), (.light, [nil]), (.colour, [nil, .colours, .grading]), (.detail, [nil]), (.frame, [nil]), (.repair, [nil]), (.area, [nil])] as [(EditorTab, [EditorScreen.Folder?])] {
            for f in folders {
                let all = try screen(.neutral, tab, f).items
                XCTAssertFalse(all.isEmpty); XCTAssertEqual(Set(all.map(\.id)).count, all.count, "\(tab)")
                for i in all {
                    labels.insert(i.label); labels.formUnion(i.parts.map(\.label))
                    XCTAssertFalse(i.label.isEmpty)
                    XCTAssertEqual(Set(i.parts.map(\.label)).count, i.parts.count, i.label)
                }
            }
        }
        for g in EditorGroup.allCases { for t in Tool.tools(g) where t.key != \Recipe.detail.focus { XCTAssertTrue(labels.contains(t.label), t.label) } }
        for l in FilmStock.all.map(\.name) + MixerBand.allCases.map(\.title) + Tool.tones.map(\.name) + ["Curve", "Red", "Temperature", "Auto", "Pick white", "Level it", "Shape", "Rotate", "Flip", "Lens fix",
            "Border", "Date stamp", "Heal", "Clone", "Find dust", "Copy this edit", "Paste the edit", "All looks", "Start over", "Whole photo"] { XCTAssertTrue(labels.contains(l), l) }
        for k in MaskKind.allCases { XCTAssertTrue(labels.contains("Add: \(AreaWords.name(k).lowercased())"), "\(k)") }
        XCTAssertTrue(try screen().items.isEmpty)
        XCTAssertEqual(Set(EditorTab.allCases.map(\.symbol)).count, EditorTab.allCases.count)
    }

    /// An untouched photo has no red on it, whatever film it is on; an edit lights its own group alone; and every dial's reset is home.
    func testOnlyEditsAreMarked() throws {
        for f in FilmStock.all {
            var r = Recipe.neutral; r.film = .picking(f)
            let s = try screen(r, .film)
            XCTAssertEqual(s.changedTabs, [], f.name); XCTAssertFalse(s.items.contains(where: \.changed), f.name)
        }
        for (tab, edit) in [(.film, { $0.effects.glow = 0.4 }), (.light, { $0.curve.red[2] = 0.6 }), (.colour, { $0.mixer[.blue].hue = 0.3 }), (.detail, { $0.detail.clarity = 0.2 }),
                            (.frame, { $0.effects.border = .white })] as [(EditorTab, (inout Recipe) -> Void)] {
            var r = Recipe.neutral; edit(&r)
            XCTAssertEqual(try screen(r).changedTabs, [tab])
        }
        var r = Recipe.neutral; r.optics.midpoint = 0.9; r.film.grain = 0.9; r.exposure = 1
        for (tab, folder, label, key) in [(.frame, nil, "Vignette size", \.optics.midpoint), (.film, .effects, "Grain", \.film.grain), (.light, nil, "Exposure", \.exposure)] as [(EditorTab, EditorScreen.Folder?, String, KeyPath<Recipe, Double>)] {
            let s = try screen(r, tab, folder), d = try XCTUnwrap(item(s, label).parts[0].dial)
            XCTAssertTrue(d.changed); d.reset()
            let after = try item(s, label)
            XCTAssertFalse(after.changed, label); XCTAssertEqual(after.parts[0].dial?.position ?? -1, d.origin, accuracy: 1e-9)
            s.model.undo(); XCTAssertEqual(s.model.recipe[keyPath: key], r[keyPath: key], "one undo step")
        }
    }

    /// A list dial turns through its settings while it is held, from the one it is on now.
    func testAListTurnsThroughItsSettings() throws {
        let s = try screen(.neutral, .frame), d = try XCTUnwrap(item(s, "Border").parts[0].dial)
        d.begin(); d.move(1); d.move(0); d.move(1); d.end()
        XCTAssertEqual(s.model.recipe.effects.border, FilmBorder.allCases.last)
        s.model.undo(); XCTAssertEqual(s.model.recipe.effects.border, .none); XCTAssertFalse(s.model.canUndo)
    }

    /// Black and white leaves the mixer only its brightness; a grading hue turned from nothing shows at once, in one undo step.
    func testColourPages() throws {
        var r = Recipe.neutral; r.mono = 1
        XCTAssertEqual(try item(screen(r, .colour, .colours), "Blue").parts.map(\.label), ["Brightness"])
        XCTAssertEqual(try item(screen(.neutral, .colour, .colours), "Blue").parts.map(\.label), ["Hue", "Saturation", "Brightness"])
        let s = try screen(.neutral, .colour, .grading), d = try XCTUnwrap(part(s, "Shadows", "Hue").dial)
        d.begin(); d.move(0.5); d.end()
        XCTAssertEqual(s.model.recipe.grade.shadows.hue, 180); XCTAssertEqual(s.model.recipe.grade.shadows.amount, 0.4)
        s.model.undo(); XCTAssertTrue(s.model.recipe.grade.isNeutral); XCTAssertFalse(s.model.canUndo)
    }

    /// The bar, the strip and the words as VoiceOver and a finger meet them: named, at least 44 pt, and nothing of a closed group left behind.
    func testTheBarIsNamedAndLargeEnough() throws {
        let s = try screen(.neutral, .colour, .grading), item = try item(s, "Shadows")
        for tab in [nil, EditorTab.colour, .area] {
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 300))
            window.rootViewController = UIHostingController(rootView: VStack(spacing: 0) {
                if tab != nil {
                    ToolWords(item: item, part: 0) { _ in }.frame(height: 44)
                    ToolStrip(items: s.items, selected: "Shadows", choose: { _ in }, rolling: { _ in }).frame(height: 56)
                }
                LiquidBar(tabs: EditorTab.docked, tab: tab, inside: tab == .colour, item: tab == nil ? nil : item, part: tab == nil ? nil : item.parts[0], spin: DialSpin(), side: BarSide(mark: .area, name: "Area", hint: "", act: {}), rise: CGSize(width: 0, height: -100), go: { _ in }).frame(height: EditorLayout.barHeight)
            }.frame(width: 335))
            window.makeKeyAndVisible(); window.layoutIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(2.5))      // the keys spring in: measured at rest
            var found: [(label: String, frame: CGRect)] = [], seen = Set<ObjectIdentifier>()
            func walk(_ o: NSObject) {
                guard seen.insert(ObjectIdentifier(o)).inserted, seen.count < 500 else { return }
                if o.isAccessibilityElement { return found.append((o.accessibilityLabel ?? "", o.accessibilityFrame)) }
                if let kids = o.accessibilityElements, !kids.isEmpty { for case let k as NSObject in kids { walk(k) } } else if let v = o as? UIView { v.subviews.forEach(walk) }
            }
            walk(window); window.isHidden = true
            let labels = found.map(\.label)
            for t in EditorTab.docked { XCTAssertEqual(labels.contains(t.title), tab == nil, t.title) }
            if tab != nil { XCTAssertTrue(labels.contains("Back")); for l in ["Hue", "Strength", "Brightness", "Shadows", "Balance"] { XCTAssertTrue(labels.contains(l), l) } }
            for e in found { XCTAssertFalse(e.label.isEmpty); XCTAssertGreaterThanOrEqual(e.frame.height, 43.9, e.label); XCTAssertGreaterThanOrEqual(e.frame.width, 43.5, e.label) }
        }
    }

    // MARK: Areas

    func testAnAreasWordsReadOutAndWork() throws {
        var r = Recipe.neutral
        var m = Mask(kind: .colour); m.invert = true
        r.masks = [m]
        var s = try screen(r, .area, chosen: m.id)
        XCTAssertEqual(s.current(s.items)?.id, m.id.uuidString)
        XCTAssertEqual(try item(s, "One colour").parts.map(\.label), ["Amount", "Colour", "Reach", "Softness", "Inside out", "Show", "Remove"])
        XCTAssertEqual(try part(s, "One colour", "Colour").dial?.readout, "220°"); XCTAssertEqual(try part(s, "One colour", "Amount").dial?.readout, "100%")
        XCTAssertTrue(try part(s, "One colour", "Inside out").on); XCTAssertTrue(try part(s, "One colour", "Show").on)
        try part(s, "One colour", "Inside out").run?(); XCTAssertFalse(s.model.recipe.masks[0].invert)
        XCTAssertEqual(try part(s, "One colour", "Remove").hint, "Undo brings it back.")
        try part(s, "One colour", "Remove").run?(); XCTAssertTrue(s.model.recipe.masks.isEmpty)
        s.model.undo(); XCTAssertEqual(s.model.recipe.masks.count, 1)

        m = Mask(kind: .brush); m.strokes = Array(repeating: BrushStroke(points: [0.5, 0.5]), count: 3); r.masks = [m]
        s = try screen(r, .area, chosen: m.id)
        XCTAssertEqual(try item(s, "Brush").parts.map(\.label), ["Amount", "Size", "Softness", "Flow", "Erase", "Clear", "Inside out", "Show", "Remove"])
        XCTAssertEqual(try ["Size", "Softness", "Flow"].map { try part(s, "Brush", $0).dial?.readout }, ["30", "50", "100"])
        XCTAssertFalse(try part(s, "Brush", "Erase").on); XCTAssertTrue(try part(s, "Brush", "Clear").enabled)
        try part(s, "Brush", "Clear").run?()
        XCTAssertTrue(s.model.recipe.masks[0].strokes.isEmpty); XCTAssertFalse(try part(s, "Brush", "Clear").enabled)
    }

    /// Light, Colour and Detail change only the area while one is chosen, and the photo's own values stay.
    func testAnAreaHasItsOwnTools() throws {
        var r = Recipe.neutral; let m = Mask.newDepth(id: UUID()); r.masks = [m]
        for (tab, count) in [(EditorTab.light, 8), (.colour, 4), (.detail, 4)] { XCTAssertEqual(try screen(r, tab, chosen: m.id).items.count, count, "\(tab)") }
        let s = try screen(r, .light, chosen: m.id), d = try XCTUnwrap(item(s, "Exposure").parts[0].dial)
        d.begin(); d.move(1); d.end()
        XCTAssertEqual(s.model.recipe.masks[0].local.exposure, 3); XCTAssertEqual(s.model.recipe.exposure, 0)
    }

    func testAtEightNothingMoreCanBeAddedAndItSaysWhy() throws {
        var r = Recipe.neutral; r.masks = (0..<8).map { _ in Mask(kind: .brightness) }
        let adds = try screen(r, .area).items.filter { $0.id.hasPrefix("New") }
        XCTAssertEqual(adds.count, 7)
        for a in adds where a.id != "New depth" { XCTAssertFalse(a.enabled); XCTAssertEqual(a.hint, AreaWords.addHint(count: 8)) }
        XCTAssertEqual(AreaWords.addHint(count: 7), "")
    }

    func testDepthToolsAreOffWithTheReasonWhenTheFrameHasNoDepth() throws {
        let depth = try item(screen(.neutral, .area), "Add: depth"), blur = try item(screen(.neutral, .detail), "Lens blur")
        XCTAssertFalse(depth.enabled); XCTAssertEqual(depth.hint, AreaWords.noDepth)
        XCTAssertFalse(blur.enabled); XCTAssertEqual(blur.hint, AreaWords.noDepth)
        XCTAssertTrue(try item(screen(.neutral, .area), "Add: subject").enabled)
    }

    func testANewDepthAreaStartsOnTheNearHalfAndResetsThere() throws {
        var r = Recipe.neutral; var m = Mask.newDepth(id: UUID())
        XCTAssertEqual([m.low, m.high, m.feather], [0.5, 1, 0.3])
        m.low = 0.2; m.high = 0.7; m.feather = 0.8; r.masks = [m]
        let s = try screen(r, .area, chosen: m.id)
        for p in ["Far edge", "Near edge", "Softness"] { try part(s, "Depth", p).dial?.reset() }
        let now = s.model.recipe.masks[0]
        XCTAssertEqual([now.low, now.high, now.feather], [0.5, 1, 0.3])
    }

    func testTheSubjectSearchHasALineToAnnounce() {
        XCTAssertEqual(AreaWords.subjectLine(.finding), "Finding the subject…"); XCTAssertEqual(AreaWords.subjectLine(.none), "No subject found.")
        XCTAssertNil(AreaWords.subjectLine(.ready)); XCTAssertNil(AreaWords.subjectLine(.notAsked))
    }

    func testAShapesHandlesMoveIt() {
        var oval = Mask(kind: .radial), line = Mask(kind: .linear)
        oval.shape = SIMD4(0.5, 0.5, 0.2, 0.1); line.shape = SIMD4(0.2, 0.2, 0.8, 0.6)
        XCTAssertEqual(ShapeMath.moved(oval, .first, to: SIMD2(0.9, 0.7), by: .zero), SIMD4(0.5, 0.5, 0.4, 0.1))
        XCTAssertEqual(ShapeMath.moved(oval, .across, to: SIMD2(0.5, 0.5), by: .zero).w, 0.02)                     // never nothing
        XCTAssertEqual(ShapeMath.moved(line, .second, to: SIMD2(1, 1), by: .zero), SIMD4(0.2, 0.2, 1, 1))
        XCTAssertEqual(ShapeMath.moved(line, .whole, to: .zero, by: SIMD2(0.5, 0.25)), SIMD4(0.7, 0.45, 1.3, 0.85))
        XCTAssertEqual(ShapeMath.handles(line).last?.1.x ?? 0, 0.5, accuracy: 1e-9)
    }

    // MARK: Repair

    func testRepairReadsOutAndTheSpotFollowsItsDials() throws {
        let s = try screen(.neutral, .repair)
        XCTAssertEqual(s.items.map(\.label), ["Find dust", "Heal", "Clone"]); XCTAssertEqual(s.current(s.items)?.id, "Heal")
        XCTAssertEqual(try part(s, "Heal", "Size").dial?.readout, "2.0%"); XCTAssertEqual(try part(s, "Heal", "Opacity").dial?.readout, "100%")
        XCTAssertEqual(try item(s, "Heal").parts.count, 2)
        _ = s.model.addSpot(at: SIMD2(0.4, 0.5), radius: 0.05, kind: .heal, luma: nil, aspect: 1)
        let d = try XCTUnwrap(part(s, "Heal", "Size").dial)
        XCTAssertEqual(d.readout, "5.0%")
        d.begin(); d.move(1); d.move(0.5); d.end()
        XCTAssertEqual(s.model.recipe.spots[0].radius, 0.052, accuracy: 1e-9)
        s.model.undo(); XCTAssertEqual(s.model.recipe.spots[0].radius, 0.05, accuracy: 1e-9)
        s.model.selectedSpotID = s.model.recipe.spots[0].id
        try part(s, "Heal", "Size").dial?.reset(); XCTAssertEqual(s.model.recipe.spots[0].radius, 0.02, accuracy: 1e-9)
        try part(s, "Heal", "Switch to clone").run?(); XCTAssertEqual(s.model.recipe.spots[0].kind, .clone)
        s.model.undo(); XCTAssertEqual(s.model.recipe.spots[0].kind, .heal); XCTAssertEqual(s.model.recipe.spots.count, 1)
        s.model.selectedSpotID = s.model.recipe.spots[0].id
        try part(s, "Heal", "Remove spot").run?(); XCTAssertTrue(s.model.recipe.spots.isEmpty); XCTAssertNil(s.model.selectedSpotID)
        s.model.undo(); XCTAssertEqual(s.model.recipe.spots.count, 1); XCTAssertNil(s.model.selectedSpot)
    }

    private let flat = LumaImage(width: 200, height: 150, values: [Float](repeating: -2.5, count: 200 * 150))

    /// A gentle gradient with three dark specks multiplied in.
    private var three: LumaImage {
        let w = 400, h = 300
        var v = (0..<w * h).map { Float(-2.5 + 0.3 * Double($0 % w) / Double(w)) }
        for (sx, sy, sigma, depth) in [(80.3, 60.2, 1.5, 0.10), (200.6, 70.4, 2, 0.15), (320.2, 90.7, 2.5, 0.20)] {
            for y in Int(sy) - 14...Int(sy) + 14 { for x in Int(sx) - 14...Int(sx) + 14 {
                v[y * w + x] += Float(log2(1 - depth * exp(-(pow(Double(x) - sx, 2) + pow(Double(y) - sy, 2)) / (2 * sigma * sigma))))
            } }
        }
        return LumaImage(width: w, height: h, values: v)
    }

    func testFoundDustIsOneUndoStepAndNotFoundTwice() throws {
        let m = try screen().model, found = RetouchFinder.dust(in: three)
        XCTAssertEqual(m.addSpots(found, in: three), 3); XCTAssertTrue(m.recipe.spots.allSatisfy { $0.kind == .heal })
        XCTAssertEqual(m.addSpots(found, in: three), 0); XCTAssertEqual(m.addSpots(RetouchFinder.dust(in: flat), in: flat), 0)
        m.undo(); XCTAssertTrue(m.recipe.spots.isEmpty); XCTAssertFalse(m.canUndo)
        m.redo(); XCTAssertEqual(m.recipe.spots.count, 3)
    }

    func testAt100SpotsFindDustIsOffAndSaysWhy() throws {
        let s = try screen(.neutral, .repair), m = s.model
        for i in 0..<100 { XCTAssertNotNil(m.addSpot(at: SIMD2(0.1 + 0.008 * Double(i), 0.5), radius: 0.01, kind: .heal, luma: nil, aspect: 1)) }
        XCTAssertNil(m.addSpot(at: SIMD2(0.5, 0.2), radius: 0.01, kind: .heal, luma: nil, aspect: 1))
        XCTAssertEqual(m.addSpots([SIMD3(0.5, 0.2, 0.01)], in: flat), 0); XCTAssertEqual(m.recipe.spots.count, 100)
        XCTAssertFalse(try item(s, "Find dust").enabled)
        for l in ["Find dust", "Heal", "Clone"] { XCTAssertEqual(try item(s, l).hint, EditorScreen.spotsFull) }
    }

    func testAddSpotWithoutLumaPutsTheSourceThreeRadiiAside() throws {
        let m = try screen().model
        let id = try XCTUnwrap(m.addSpot(at: SIMD2(0.4, 0.5), radius: 0.02, kind: .clone, luma: nil, aspect: 1))
        var s = try XCTUnwrap(m.recipe.spots.first)
        XCTAssertEqual(s.kind, .clone); XCTAssertEqual(s.sx, 0.46, accuracy: 1e-9); XCTAssertEqual(s.sy, 0.5); XCTAssertEqual(m.selectedSpotID, id)
        _ = m.addSpot(at: SIMD2(0.95, 0.5), radius: 0.02, kind: .heal, luma: nil, aspect: 1)
        s = m.recipe.spots[1]
        XCTAssertEqual(s.sx, 0.89, accuracy: 1e-9)      // to the left: 3R to the right is outside
        _ = m.addSpot(at: SIMD2(2, -1), radius: 5, kind: .heal, luma: nil, aspect: 1)
        XCTAssertEqual(m.recipe.spots[2].x, 1); XCTAssertEqual(m.recipe.spots[2].radius, 0.1)
        m.setSpot(id) { $0.sx = .nan }                  // not a number never gets in
        XCTAssertTrue(m.recipe.spots[0].sx.isFinite)
    }

    func testTheSelectionGoesWhenItsSpotDoes() throws {
        let m = try screen().model
        _ = m.addSpot(at: SIMD2(0.4, 0.5), radius: 0.02, kind: .heal, luma: nil, aspect: 1)
        XCTAssertNotNil(m.selectedSpot); m.undo(); XCTAssertNil(m.selectedSpot); m.redo(); XCTAssertNil(m.selectedSpot)
        m.selectedSpotID = m.recipe.spots[0].id; m.reset(); XCTAssertNil(m.selectedSpotID)
        m.undo(); XCTAssertEqual(m.recipe.spots.count, 1); XCTAssertNil(m.selectedSpotID)
    }

    // MARK: The dial's turning

    /// A dial over a value kept here, 500 pt from end to end.
    private final class Kept { var v = 0.5, begun = 0, ended = 0, live = true }
    private func spin(_ k: Kept, origin: Double = 0.5) -> (DialSpin, Dial) {
        let s = DialSpin(); s.feel = { _ in }
        return (s, Dial(label: "x", readout: "", position: k.v, origin: origin, begin: { k.begun += 1 }, move: { k.v = $0 }, end: { k.ended += 1 }, reset: {}, adjust: { _ in }, isLive: { k.live }))
    }

    func testATapTurnsNothingAndATurnFollowsTheFinger() {
        let k = Kept(), (s, d) = spin(k)
        s.grab(d); s.pull(3); s.release(0)
        XCTAssertEqual(k.begun, 0); XCTAssertEqual(k.v, 0.5); XCTAssertFalse(s.turning)
        s.grab(d); s.pull(-5); s.pull(-105)
        XCTAssertEqual(k.v, 0.7, accuracy: 1e-9); XCTAssertTrue(s.turning)
        s.pull(-6); XCTAssertEqual(k.v, 0.5)                                    // home holds it
        s.pull(-1005); XCTAssertEqual(k.v, 1); XCTAssertGreaterThan(s.at ?? 0, 1) // gives a little past the end
        s.release(0); XCTAssertFalse(s.turning); XCTAssertEqual([k.begun, k.ended], [1, 1])
    }

    func testACoastSlowsStopsAndIsTheSameTurn() {
        let k = Kept(), (s, d) = spin(k, origin: 0)
        s.grab(d); s.pull(-5); s.pull(-55); s.release(-400)
        let from = k.v; var frames = 0
        while s.coast(1.0 / 120) { frames += 1; if frames > 600 { return XCTFail("never stops") } }
        XCTAssertGreaterThan(k.v, from); XCTAssertLessThan(k.v, from + 0.2); XCTAssertEqual([k.begun, k.ended], [1, 1])
        s.calm = true; s.grab(d); s.pull(-5); s.pull(-55); s.release(-400)
        XCTAssertFalse(s.turning, "Reduce Motion: no coast")
    }

    func testAnUndoUnderTheFingerIsNotWrittenOver() {
        let k = Kept(), (s, d) = spin(k)
        s.grab(d); s.pull(-5); s.pull(-105); k.live = false; k.v = 0.5; s.pull(-205)
        XCTAssertEqual(k.v, 0.5); XCTAssertFalse(s.turning)
    }

    func testTheWayBetweenTwoRecipes() {
        var a = Recipe.neutral, b = Recipe.neutral
        a.exposure = 1; b.exposure = 2; b.curve.all[2] = 0.7; b.effects.border = .black
        let r = EditorModel.between(a, b, 0.5)
        XCTAssertEqual(r.exposure, 1.5, accuracy: 1e-9); XCTAssertEqual(r.curve.all[2], 0.6, accuracy: 1e-9); XCTAssertEqual(r.effects.border, .black)
        XCTAssertEqual(EditorModel.between(a, b, 1), b)
    }

    /// Its sign is the crop's: a horizon that rises to the right by 6° is levelled by turning the photo 6° clockwise, which is +.
    func testLevelTurnsTheRightWay() throws {
        func picture(_ degrees: Double) throws -> CGImage {
            let f = UIGraphicsImageRendererFormat(); f.scale = 1
            return try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: 1024, height: 768), format: f).image { c in
                UIColor(red: 0.6, green: 0.75, blue: 0.95, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: 0, width: 1024, height: 768))
                c.cgContext.translateBy(x: 512, y: 400); c.cgContext.rotate(by: -degrees * .pi / 180)
                UIColor(red: 0.05, green: 0.15, blue: 0.2, alpha: 1).setFill(); c.fill(CGRect(x: -1000, y: 0, width: 2000, height: 1000))
            }.cgImage)
        }
        for d in [6.0, -6] {
            guard let found = EditorRenderer.level(try picture(d)) else { throw XCTSkip("Vision found no horizon here") }
            XCTAssertEqual(found, d, accuracy: 1.5)
        }
    }

    // MARK: Every tool, on a picture

    /// Eight colours from pale to full, greys to white, fine stripes and speckle: something for every tool to change.
    private func chart() throws -> URL {
        let w = 480, h = 360, cs = CGColorSpace(name: CGColorSpace.sRGB)!
        var px = [UInt8](repeating: 255, count: w * h * 4), seed: UInt32 = 7
        for y in 0..<h { for x in 0..<w {
            var c = SIMD3<Double>(repeating: Double(x) / Double(w - 1))
            if y < 240 {
                let hue = Double(x * 8 / w) / 8 * 6, s = 0.25 + 0.7 * Double(y) / 240, f = { (n: Double) -> Double in let k = (n + hue).truncatingRemainder(dividingBy: 6); return 0.8 - 0.8 * s * max(0, min(k, 4 - k, 1)) }
                c = SIMD3(f(5), f(3), f(1))
            } else if y < 300 { c *= x / 3 % 2 == 0 ? 1 : 0.7 }
            seed = seed &* 1_664_525 &+ 1_013_904_223
            c += (Double(seed >> 24) / 255 - 0.5) * 0.06
            for i in 0..<3 { px[(y * w + x) * 4 + i] = UInt8(min(1, max(0, c[i])) * 255) }
        } }
        let ctx = try XCTUnwrap(CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("chart-\(UUID()).heic")
        let to = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.heic.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(to, try XCTUnwrap(ctx.makeImage()), nil); XCTAssertTrue(CGImageDestinationFinalize(to))
        return url
    }

    /// Every tool, turned to either end, changes the developed picture. Lens blur and Focus need a photo with depth, and Lens fix a RAW.
    func testEveryToolChangesThePicture() async throws {
        let store = try NegativeStore(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)), gpu = try GPU.shared()
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: try chart()])
        let r = EditorRenderer(developer: try Developer(gpu: gpu, store: store), gpu: gpu)
        await r.open(n.id, source: .processed, longEdge: 480)
        func picture(_ x: Recipe) async throws -> [Float] { r.show(x); await r.idle(); let t = try XCTUnwrap(r.offscreen); return [Float(t.width), Float(t.height)] + gpu.read(t) }
        func check(_ name: String, from base: Recipe, _ edits: [(inout Recipe) -> Void]) async throws {
            let was = try await picture(base)
            var most: Float = 0
            for e in edits {
                var x = base; e(&x)
                let now = try await picture(x)
                most = max(most, now.count != was.count ? 1 : zip(now, was).reduce(0) { max($0, abs($1.0 - $1.1)) })
            }
            XCTAssertGreaterThan(most, 0.01, "\(name) changes nothing")
        }
        func check(_ t: Tool, _ name: String, from base: Recipe) async throws {
            try await check("\(name) \(t.label)", from: base, [{ $0[keyPath: t.key] = t.range.lowerBound }, { $0[keyPath: t.key] = t.range.upperBound }])
        }
        var film = Recipe.neutral
        film.film = .picking(FilmStock.stock(id: "blush-400")); film.film.grain = 0.8; film.optics.vignette = -0.8
        film.grade.shadows.hue = 200; film.grade.shadows.amount = 0.6; film.grade.midtones.hue = 120; film.grade.midtones.amount = 0.6; film.grade.highlights.hue = 40; film.grade.highlights.amount = 0.6
        for g in EditorGroup.allCases { for t in Tool.tools(g) where t.key != \Recipe.detail.blur && t.key != \Recipe.detail.focus { try await check(t, "\(g)", from: film) } }
        for t in Tool.tones { for x in Tool.grade(t.key) { try await check(x, t.name, from: film) } }
        // A dial that shapes another setting changes nothing while that one is at nothing, and says so; no other dial says it.
        var bare = Recipe.neutral; bare.film.grain = 0
        let clean = try await picture(bare); var waits: [String] = []
        for t in EditorGroup.allCases.flatMap(Tool.tools) where Tool.needs(t, in: bare) != nil {
            waits.append(t.label); XCTAssertNil(Tool.needs(t, in: film), t.label)
            for v in [t.range.lowerBound, (t.range.lowerBound + t.range.upperBound) / 2, t.range.upperBound] {
                var x = bare; x[keyPath: t.key] = v
                let now = try await picture(x); XCTAssertTrue(now == clean, "\(t.label) does change the picture")
            }
        }
        XCTAssertEqual(waits, ["Strength", "Grain size", "Roughness", "Balance", "Vignette size"])
        for b in MixerBand.allCases { for t in Tool.mixer(b) { try await check(t, b.title, from: .neutral) } }
        for c in EditorScreen.channels { try await check("Curve \(c.name)", from: .neutral, [{ $0.curve[keyPath: c.key][2] = 0.8 }]) }
        for f in FilmStock.all where f.id != Recipe.neutral.film.stockID { try await check(f.name, from: .neutral, [{ $0.film = .picking(f); $0.film.grain = 0 }]) }
        for b in FilmBorder.allCases where b != .none { try await check("Border \(b.title)", from: .neutral, [{ $0.effects.border = b }]) }
        try await check("Temperature", from: .neutral, [{ $0.temperature = 3000 }])
        try await check("Date stamp", from: .neutral, [{ $0.effects.dateStamp = true }])
        try await check("Flip", from: .neutral, [{ $0.crop.flipped = true }])
        try await check("Rotate", from: .neutral, [{ $0.crop.quarterTurns = 1 }])
        for k in [SpotKind.heal, .clone] { try await check("\(k)", from: .neutral, [{ $0.spots = [RetouchSpot(kind: k, x: 0.3, y: 0.4, sx: 0.7, sy: 0.4, radius: 0.05)] }]) }
        // Areas: each kind picks something, each of its own dials moves what it picks, and every tool works inside one.
        for k in MaskKind.allCases where k != .subject && k != .depth {
            var m = Mask.newShape(k); m.local.exposure = 2
            if k == .linear { m.shape = SIMD4(0.5, 0.2, 0.5, 0.8) }
            if k == .brush { m.strokes = [BrushStroke(points: [0.3, 0.4, 0.6, 0.4])] }
            if k == .brightness { m.low = 0.3; m.high = 0.6 }
            var with = Recipe.neutral; with.masks = [m]
            try await check("Area \(k)", from: .neutral, [{ $0.masks = [m] }])
            for t in Tool.selection(m.id, k) { try await check(t, "Area \(k)", from: with) }
            try await check("Area \(k) inside out", from: with, [{ $0.masks[0].invert = true }])
        }
        let round = Mask.newShape(.radial); var inside = Recipe.neutral; inside.masks = [round]
        for s in LocalSection.allCases { for t in Tool.local(round.id, s) { try await check(t, "Inside an area", from: inside) } }
        for c in EditorScreen.channels { try await check("Curve \(c.name) inside an area", from: inside, [{ $0.masks[0].local.curve[keyPath: c.key][2] = 0.8 }]) }
    }

    /// Every dial on every page turns the photo's recipe, one undo takes it back, and its reset goes home.
    func testEveryDialTurnsTheRecipe() throws {
        let m = Mask.newShape(.radial); var area = Recipe.neutral; area.masks = [m]
        let pages: [(EditorTab, EditorScreen.Folder?, UUID?)] = [(.film, nil, nil), (.film, .effects, nil), (.light, nil, nil), (.colour, nil, nil), (.colour, .colours, nil), (.colour, .grading, nil), (.detail, nil, nil),
                                                                (.frame, nil, nil), (.light, nil, m.id), (.colour, nil, m.id), (.detail, nil, m.id), (.area, nil, m.id)]
        for (tab, folder, chosen) in pages {
            var start = chosen == nil ? Recipe.neutral : area
            if tab == .film { start.film = .picking(FilmStock.stock(id: "blush-400")) }
            for i in try screen(start, tab, folder, chosen: chosen).items { for (at, p) in i.parts.enumerated() where p.dial != nil {
                let s = try screen(start, tab, folder, chosen: chosen)
                func dial() throws -> Dial { try XCTUnwrap(s.items.first { $0.id == i.id }?.parts[at].dial) }
                let was = s.model.recipe, d = try dial(), name = "\(tab) \(i.label) \(p.label)"
                d.begin(); d.move(d.position > 0.5 ? 0.1 : 0.9); d.end()
                XCTAssertNotEqual(s.model.recipe, was, name)
                s.model.undo(); XCTAssertEqual(s.model.recipe, was, name)
                let step = try dial(); step.adjust(step.position > 0.5 ? -1 : 1); XCTAssertNotEqual(s.model.recipe, was, "\(name), by VoiceOver")
                try dial().reset(); XCTAssertFalse(try dial().changed, "\(name), reset")
            } }
        }
    }
}
