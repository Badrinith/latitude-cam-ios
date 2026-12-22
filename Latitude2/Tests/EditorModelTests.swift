import XCTest
import LatitudeKit
@testable import Latitude2

@MainActor final class EditorModelTests: XCTestCase {
    private func make(_ recipe: Recipe = .neutral, on shared: Darkroom? = nil) throws -> (EditorModel, Darkroom) {
        let d = try shared ?? Darkroom(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), library: MemoryPhotoLibrary())
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: recipe, layers: [.processed], processed: true, photosAssetID: nil)
        return (EditorModel(negative: n, darkroom: d), d)
    }

    func testADragIsOneUndoStep() throws {
        let (m, _) = try make()
        let before = m.recipe
        m.beginGesture()
        for i in 1...30 { m.change { $0.exposure = Double(i) / 20 } }
        m.endGesture()
        let after = m.recipe
        XCTAssertNotEqual(before, after)
        m.undo(); XCTAssertEqual(m.recipe, before); XCTAssertFalse(m.canUndo)
        m.redo(); XCTAssertEqual(m.recipe, after)
    }

    func testANewChangeClearsRedo() throws {
        let (m, _) = try make()
        m.change { $0.exposure = 1 }; m.undo(); XCTAssertTrue(m.canRedo)
        m.change { $0.contrast = 0.5 }; XCTAssertFalse(m.canRedo)
    }

    func testHistoryKeepsSixtySteps() throws {
        let (m, _) = try make()
        for i in 1...61 { m.change { $0.exposure = Double(i) / 100 } }
        var n = 0
        while m.canUndo { m.undo(); n += 1 }
        XCTAssertEqual(n, EditorModel.historyLimit)
        XCTAssertEqual(m.recipe.exposure, 0.01, accuracy: 1e-9)    // the first tap fell off
    }

    func testAGestureThatChangesNothingAddsNoStep() throws {
        let (m, _) = try make()
        m.beginGesture(); m.change { $0.exposure = 0.5 }; m.change { $0.exposure = 0 }; m.endGesture()
        XCTAssertFalse(m.canUndo)
    }

    func testResetGoesToUneditedKeepingStockAndUnknown() throws {
        var r = Recipe.neutral
        r.film.stockID = "other-400"; r.unknown["dehaze"] = .number(0.3); r.film.unknown["x"] = .number(1); r.curve.unknown["y"] = .number(2); r.exposure = 1; r.contrast = 0.4
        let (m, _) = try make(r)
        m.reset()
        XCTAssertEqual(m.recipe.film.stockID, "other-400")
        XCTAssertEqual(m.recipe.unknown["dehaze"], .number(0.3))
        XCTAssertEqual(m.recipe.film.unknown["x"], .number(1)); XCTAssertEqual(m.recipe.curve.unknown["y"], .number(2))
        XCTAssertEqual(m.unedited.film.unknown["x"], .number(1))
        XCTAssertEqual(m.recipe.exposure, 0); XCTAssertEqual(m.recipe.contrast, 0)
        m.undo(); XCTAssertEqual(m.recipe, r); XCTAssertFalse(m.canUndo)
    }

    func testResetKeepsUnknownFieldsAtEveryLevel() throws {
        var r = Recipe.neutral
        r.unknown["dehaze"] = .number(0.3); r.film.unknown["x"] = .number(1); r.curve.unknown["y"] = .number(2)
        r.mixer.unknown["teal"] = .object(["hue": .number(1)]); r.grade.unknown["split"] = .bool(true)
        r.mixer[.red] = MixerShift(hue: 0.5, saturation: -1, brightness: 1, unknown: ["glow": .number(2)])
        r.mixer[.blue].unknown["sheen"] = .string("on")                    // a band with only unknown fields
        r.grade.shadows = GradeWheel(hue: 200, amount: 0.5, unknown: ["luma": .number(0.1)])
        r.grade.highlights.unknown["luma"] = .number(-0.2); r.grade.balance = 0.4
        r.temperature = 4000; r.exposure = 1; r.curve.red = [0, 0.3, 0.5, 0.75, 1]
        let (m, _) = try make(r)
        m.reset()
        var want = Recipe.neutral
        want.unknown = r.unknown; want.film.unknown = r.film.unknown; want.curve.unknown = r.curve.unknown
        want.mixer.unknown = r.mixer.unknown; want.grade.unknown = r.grade.unknown
        want.mixer[.red].unknown = ["glow": .number(2)]; want.mixer[.blue].unknown = ["sheen": .string("on")]
        want.grade.shadows.unknown = ["luma": .number(0.1)]; want.grade.highlights.unknown = ["luma": .number(-0.2)]
        XCTAssertEqual(m.recipe, want)                                   // every known value neutral, temperature as shot
        XCTAssertEqual(m.unedited, want)
        XCTAssertEqual(try Recipe(data: m.saving.encoded()), want)        // and it survives Done
    }

    func testComparingShowsUneditedAndChangesNothing() throws {
        let (m, _) = try make()
        m.change { $0.exposure = 1 }
        m.comparing = true
        XCTAssertEqual(m.shown, m.unedited); XCTAssertEqual(m.recipe.exposure, 1)
        m.comparing = false
        XCTAssertEqual(m.shown.exposure, 1)
        m.undo(); XCTAssertFalse(m.canUndo)
    }

    func testResetToolUsesNeutral() throws {
        let (m, _) = try make()
        m.change { $0.film.grain = 0.9; $0.temperature = 4000; $0.curve.red = [0, 0.1, 0.5, 0.9, 1] }
        m.resetTool(\.film.grain); XCTAssertEqual(m.recipe.film.grain, 0.18)
        m.resetTool(\.temperature); XCTAssertNil(m.recipe.temperature)
        m.resetTool(\.curve.red); XCTAssertEqual(m.recipe.curve.red, ToneCurves.identity)
    }

    func testCopyThenPasteOnAnotherFrame() throws {
        let (a, d) = try make()
        let (b, _) = try make(on: d)
        XCTAssertFalse(b.canPaste)
        a.change { $0.exposure = 1; $0.temperature = 5000 }
        a.copy()
        XCTAssertTrue(b.canPaste)
        b.paste()
        XCTAssertEqual(b.recipe.exposure, 1); XCTAssertEqual(b.recipe.temperature, 5000)
        b.undo(); XCTAssertFalse(b.canUndo); XCTAssertEqual(b.recipe, b.opened)
    }

    func testMixerAndGradeCopyPasteAndUndo() throws {
        let (a, d) = try make()
        let (b, _) = try make(on: d)
        a.change { $0.mixer[.blue].saturation = -0.4; $0.grade.shadows = GradeWheel(hue: 220, amount: 0.5); $0.grade.balance = 0.2 }
        a.copy(); b.paste()
        XCTAssertEqual(b.recipe.mixer[.blue].saturation, -0.4)
        XCTAssertEqual(b.recipe.grade.shadows.hue, 220)
        XCTAssertEqual(b.recipe.grade.balance, 0.2)
        b.undo(); XCTAssertTrue(b.recipe.mixer.isNeutral); XCTAssertTrue(b.recipe.grade.isNeutral)
        b.redo(); XCTAssertEqual(b.recipe.mixer[.blue].saturation, -0.4)
    }

    func testDetailAndOpticsCopyPasteAndUndo() throws {
        let (a, d) = try make()
        let (b, _) = try make(on: d)
        a.change { $0.detail.sharpen = 0.6; $0.detail.dehaze = -0.3; $0.optics.vignette = 0.2; $0.optics.midpoint = 0.7; $0.optics.lensCorrection = false }
        a.copy(); b.paste()
        XCTAssertEqual(b.recipe.detail.sharpen, 0.6); XCTAssertEqual(b.recipe.detail.dehaze, -0.3)
        XCTAssertEqual(b.recipe.optics.midpoint, 0.7); XCTAssertFalse(b.recipe.optics.lensCorrection)
        b.undo(); XCTAssertTrue(b.recipe.detail.isNeutral); XCTAssertTrue(b.recipe.optics.lensCorrection)
        b.redo(); XCTAssertEqual(b.recipe.detail.sharpen, 0.6); XCTAssertFalse(b.recipe.optics.lensCorrection)
    }

    func testResettingAnOpticsToolKeepsTheGroupsUnknownFields() throws {
        var r = Recipe.neutral
        r.optics.unknown["bloom"] = .number(2); r.detail.unknown["grit"] = .bool(true)
        let (m, _) = try make(r)
        m.change { $0.optics.midpoint = 0.9; $0.detail.sharpen = 0.5 }
        m.resetTool(\.optics.midpoint); m.resetTool(\.detail.sharpen)
        XCTAssertEqual(m.recipe.optics.unknown["bloom"], .number(2))
        XCTAssertEqual(m.recipe.detail.unknown["grit"], .bool(true))
        XCTAssertEqual(m.recipe.optics.midpoint, 0.5)
    }

    func testTheLensCorrectionToggleIsOneUndoStep() throws {
        let (m, _) = try make()
        m.change { $0.optics.lensCorrection = false }
        XCTAssertFalse(m.recipe.optics.lensCorrection)
        m.undo(); XCTAssertTrue(m.recipe.optics.lensCorrection); XCTAssertFalse(m.canUndo)
    }

    func testCompareKeepsTheLensCorrectionSoItNeverReopens() throws {
        var r = Recipe.neutral; r.optics.lensCorrection = false
        let (m, _) = try make(r)
        m.change { $0.exposure = 1 }
        m.comparing = true
        XCTAssertFalse(m.shown.optics.lensCorrection)
        XCTAssertEqual(m.shown.exposure, 0)
        m.comparing = false
        XCTAssertEqual(m.shown, m.recipe)
    }

    func testSavingRaisesOldVersionsButNeverLowers() throws {
        var old = Recipe.neutral; old.version = 1
        XCTAssertEqual(try make(old).0.saving.version, RecipeFormat.version)
        var future = Recipe.neutral; future.version = RecipeFormat.version + 1; future.unknown["bloom"] = .number(1)
        let s = try make(future).0.saving
        XCTAssertEqual(s.version, RecipeFormat.version + 1); XCTAssertEqual(s.unknown["bloom"], .number(1))
    }

    func testChangedFollowsUndo() throws {
        let (m, _) = try make()
        XCTAssertFalse(m.changed)
        m.change { $0.exposure = 1 }; XCTAssertTrue(m.changed)
        m.undo(); XCTAssertFalse(m.changed)
    }

    func testASecondBeginKeepsTheFirstStart() throws {
        let (m, _) = try make()
        m.beginGesture(); m.change { $0.exposure = 0.3 }; m.beginGesture(); m.change { $0.exposure = 0.6 }; m.endGesture()
        m.undo(); XCTAssertEqual(m.recipe, m.opened); XCTAssertFalse(m.canUndo)
    }

    func testUndoInTheMiddleOfAGestureLosesNoStep() throws {
        let (m, _) = try make()
        m.change { $0.exposure = 0.5 }
        m.beginGesture(); m.change { $0.exposure = 0.9 }
        m.undo()                       // closes the gesture first, then steps back over it
        XCTAssertEqual(m.recipe.exposure, 0.5, accuracy: 1e-9)
        m.endGesture()                 // nothing open now
        XCTAssertTrue(m.canRedo); XCTAssertTrue(m.canUndo)
        m.redo(); XCTAssertEqual(m.recipe.exposure, 0.9, accuracy: 1e-9)
        m.undo(); m.undo(); XCTAssertEqual(m.recipe, m.opened)
    }

    func testPickingAStockIsOneUndoStepAndKeepsUnknownFilmFields() throws {
        var r = Recipe.neutral
        r.film.unknown["halationTint"] = .number(0.4); r.film.strength = 0.3; r.film.grain = 0.9
        let (m, _) = try make(r)
        let stock = try XCTUnwrap(FilmStock.all.first { $0.family == .slide })
        m.pick(stock)
        XCTAssertEqual(m.recipe.film.stockID, stock.id)
        XCTAssertEqual(m.recipe.film.strength, 1)
        XCTAssertEqual(m.recipe.film.grain, stock.grain)
        XCTAssertEqual(m.recipe.film.unknown["halationTint"], .number(0.4))
        m.pick(stock)                                   // already chosen: no second step
        m.undo(); XCTAssertEqual(m.recipe, r); XCTAssertFalse(m.canUndo)
    }

    func testPickingKeepsFadeAndPush() throws {
        var r = Recipe.neutral
        r.film.fade = 0.3; r.film.push = -2.0 / 3
        let (m, _) = try make(r)
        m.pick(FilmStock.all[4])
        XCTAssertEqual(m.recipe.film.fade, 0.3)
        XCTAssertEqual(m.recipe.film.push, -2.0 / 3)
    }

    func testPickingSetsTheGrainSizeBackToItsStart() throws {
        var r = Recipe.neutral; r.film.grainSize = 0.9
        let (m, _) = try make(r)
        m.pick(.stock(id: "harvest-200"))
        XCTAssertEqual(m.recipe.film.grainSize, 0.4)
    }

    // MARK: Masks

    func testAddDeleteAndUndo() throws {
        let (m, _) = try make()
        let id = try XCTUnwrap(m.addMask(.colour))
        XCTAssertEqual(m.recipe.masks, [Mask(id: id, kind: .colour)])
        m.undo(); XCTAssertTrue(m.recipe.masks.isEmpty); XCTAssertFalse(m.canUndo)
        m.redo(); XCTAssertEqual(m.recipe.masks.map(\.id), [id])
        m.deleteMask(id)
        XCTAssertTrue(m.recipe.masks.isEmpty)
        m.undo()
        XCTAssertEqual(m.recipe.masks, [Mask(id: id, kind: .colour)])
    }

    func testAddStopsAtEight() throws {
        let (m, _) = try make()
        for _ in 0..<8 { XCTAssertNotNil(m.addMask(.brush)) }
        let before = m.recipe
        XCTAssertNil(m.addMask(.brush))
        XCTAssertEqual(m.recipe, before)
        XCTAssertEqual(AreaWords.addHint(count: 8), "Eight areas is the most. Remove one to add another.")
    }

    // Ruling 1: deleting ends the drag first, so the drag and the delete are two undo steps.
    func testDeletingTheChosenMaskMidDragIsSafe() throws {
        let (m, _) = try make()
        let id = try XCTUnwrap(m.addMask(.brightness))
        let key = \Recipe.[mask: id].local.exposure
        m.beginGesture()
        m.change { $0[keyPath: key] = 1 }
        m.deleteMask(id)
        m.change { $0[keyPath: key] = 2 }
        m.endGesture()
        XCTAssertTrue(m.recipe.masks.isEmpty)
        m.undo()
        XCTAssertEqual(m.recipe.masks.map(\.id), [id]); XCTAssertEqual(m.recipe[mask: id].local.exposure, 1)
        m.undo()
        XCTAssertEqual(m.recipe[mask: id].local.exposure, 0); XCTAssertEqual(m.recipe.masks.count, 1)
    }

    func testResetToolOnAMaskSliderIsZero() throws {
        let (m, _) = try make()
        let id = try XCTUnwrap(m.addMask(.colour))
        m.change { $0[mask: id].local.contrast = 0.4 }
        m.resetTool(\.[mask: id].local.contrast)
        XCTAssertEqual(m.recipe[mask: id].local.contrast, 0)
        XCTAssertEqual(m.recipe.masks.map(\.id), [id])
    }

    func testPasteCarriesToneMasksButNotBrushes() throws {
        var look = Recipe.neutral
        let bright = Mask(kind: .brightness), brush = Mask(kind: .brush)
        look.masks = [bright, brush]
        let (a, d) = try make(look)
        a.copy()
        var frame = Recipe.neutral
        let own = Mask(kind: .brush), colour = Mask(kind: .colour)
        frame.masks = [own, colour]
        frame.crop.aspect = .square
        let (b, _) = try make(frame, on: d)
        b.paste()
        XCTAssertEqual(Set(b.recipe.masks.map(\.id)), [bright.id, own.id])
        XCTAssertEqual(b.recipe.crop, frame.crop)
        let (c, _) = try make(frame, on: d)
        c.apply(NamedRecipe(name: "Look", recipe: look))
        XCTAssertEqual(Set(c.recipe.masks.map(\.id)), [bright.id, own.id])
        XCTAssertEqual(c.recipe.crop, frame.crop)
    }

    func testPasteKeepsTheFramesSpots() throws {
        var look = Recipe.neutral
        look.spots = [RetouchSpot(x: 0.1)]
        let (a, d) = try make(look)
        a.copy()
        var frame = Recipe.neutral
        frame.spots = [RetouchSpot(x: 0.2), RetouchSpot(kind: .clone, x: 0.3)]
        let (b, _) = try make(frame, on: d)
        b.paste()
        XCTAssertEqual(b.recipe.spots, frame.spots)
        let (c, _) = try make(frame, on: d)
        c.apply(NamedRecipe(name: "Look", recipe: look))
        XCTAssertEqual(c.recipe.spots, frame.spots)
    }

    func testPasteCarriesSubjectAndDepth() throws {
        var look = Recipe.neutral
        let subject = Mask(kind: .subject), depth = Mask.newDepth(), brush = Mask(kind: .brush)
        look.masks = [subject, brush, depth]
        let (a, d) = try make(look)
        a.copy()
        var frame = Recipe.neutral
        let own = Mask(kind: .brush)
        frame.masks = [own]
        let (b, _) = try make(frame, on: d)
        b.paste()
        XCTAssertEqual(b.recipe.masks.map(\.id), [own.id, subject.id, depth.id])
        let (c, _) = try make(frame, on: d)
        c.apply(NamedRecipe(name: "Look", recipe: look))
        XCTAssertEqual(c.recipe.masks.map(\.id), [own.id, subject.id, depth.id])
    }

    func testALookNeverPushesTheFramesBrushesPastTheLimit() throws {
        var look = Recipe.neutral
        look.masks = (0..<Mask.limit).map { Mask(kind: $0.isMultiple(of: 2) ? .brightness : .colour) }
        let (a, d) = try make(look)
        a.copy()
        var frame = Recipe.neutral
        frame.masks = [Mask(kind: .brush), Mask(kind: .colour), Mask(kind: .brush), Mask(kind: .brush)]
        let brushes = frame.masks.filter { $0.kind == .brush }.map(\.id)
        let expected = brushes + look.masks.prefix(Mask.limit - 3).map(\.id)
        let (b, _) = try make(frame, on: d)
        b.paste()
        XCTAssertEqual(b.recipe.masks.map(\.id), expected)
        let (c, _) = try make(frame, on: d)
        c.apply(NamedRecipe(name: "Look", recipe: look))
        XCTAssertEqual(c.recipe.masks.map(\.id), expected)
    }

    func testResetInMasksResetsTheLook() throws {
        var r = Recipe.neutral
        r.masks = [Mask(kind: .brightness), Mask(kind: .brush)]
        let (m, _) = try make(r)
        m.reset()
        XCTAssertEqual(m.recipe, m.unedited)
        XCTAssertEqual(m.recipe.masks, [])
    }

    // Ruling 6: a mask that changes something, then compare shows the unmasked base.
    func testCompareShowsNoMasks() throws {
        let (m, _) = try make()
        let id = try XCTUnwrap(m.addMask(.brightness))
        m.change { $0[mask: id].local.exposure = 1 }
        m.comparing = true
        XCTAssertTrue(m.shown.masks.isEmpty)
        XCTAssertEqual(m.shown, m.unedited)
    }

    func testOneStrokeIsOneUndoStep() throws {
        let (m, _) = try make()
        let id = try XCTUnwrap(m.addMask(.brush))
        let brush = BrushSettings()
        m.beginGesture()
        m.change { $0[mask: id].strokes.append(BrushStroke(points: [0.1, 0.1], radius: brush.radius, feather: brush.feather, flow: brush.flow)) }
        for k in 1...20 {
            let s = try XCTUnwrap(BrushMath.adding([0.1 + 0.03 * Double(k), 0.1], to: m.recipe[mask: id].strokes[0]))
            m.change { $0[mask: id].strokes[0] = s }
        }
        m.endGesture()
        XCTAssertEqual(m.recipe[mask: id].strokes.first?.points.count, 42)
        m.undo()
        XCTAssertEqual(m.recipe.masks, [Mask(id: id, kind: .brush)])
    }

    func testClearRemovesEveryStroke() throws {
        let (m, _) = try make()
        let id = try XCTUnwrap(m.addMask(.brush))
        m.change {
            $0[mask: id].strokes = [BrushStroke(points: [0.1, 0.1]), BrushStroke(points: [0.2, 0.2], erase: true)]
            $0[mask: id].invert = true; $0[mask: id].amount = 0.6; $0[mask: id].local.exposure = 1
        }
        let before = m.recipe
        m.clearStrokes(id)
        var cleared = before; cleared[mask: id].strokes = []
        XCTAssertEqual(m.recipe, cleared)
        m.undo()
        XCTAssertEqual(m.recipe, before)
    }

    /// A touch the system cancels still lifts (the pad's gesture state resets): the next touch is a new stroke and its own step.
    func testACancelledTouchEndsItsStroke() throws {
        let (m, _) = try make()
        let id = try XCTUnwrap(m.addMask(.brush))
        var pad = BrushStroking()
        pad.touch([0.1, 0.1], mask: id, brush: BrushSettings(), fullSize: CGSize(width: 1, height: 1), model: m)
        pad.touch([0.2, 0.1], mask: id, brush: BrushSettings(), fullSize: CGSize(width: 1, height: 1), model: m)
        pad.lift(m)                                                     // cancelled
        XCTAssertFalse(m.gesturing)
        let first = m.recipe
        pad.touch([0.5, 0.5], mask: id, brush: BrushSettings(), fullSize: CGSize(width: 1, height: 1), model: m)
        pad.touch([0.6, 0.5], mask: id, brush: BrushSettings(), fullSize: CGSize(width: 1, height: 1), model: m)
        pad.lift(m)
        XCTAssertEqual(m.recipe[mask: id].strokes.map(\.points), [[0.1, 0.1, 0.2, 0.1], [0.5, 0.5, 0.6, 0.5]])
        m.undo()
        XCTAssertEqual(m.recipe, first)
        m.undo()
        XCTAssertEqual(m.recipe.masks, [Mask(id: id, kind: .brush)])
    }

    /// The pad lifts on both `onEnded` and its gesture state's reset: the second lift changes nothing, not even a later drag.
    func testLiftingTwiceIsHarmless() throws {
        let (m, _) = try make()
        let id = try XCTUnwrap(m.addMask(.brush))
        var pad = BrushStroking()
        pad.touch([0.1, 0.1], mask: id, brush: BrushSettings(), fullSize: CGSize(width: 1, height: 1), model: m)
        pad.lift(m)
        let painted = m.recipe
        m.beginGesture()                                                // a slider drag begins between the two lifts
        m.change { $0.exposure = 0.5 }
        pad.lift(m)
        XCTAssertTrue(m.gesturing, "the second lift leaves the drag alone")
        m.endGesture()
        m.undo()
        XCTAssertEqual(m.recipe, painted)
        m.undo()
        XCTAssertEqual(m.recipe.masks, [Mask(id: id, kind: .brush)])
    }
}
