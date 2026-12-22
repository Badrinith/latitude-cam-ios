import XCTest
import LatitudeKit
@testable import Latitude2

final class EditorScreenTests: XCTestCase {
    func testToolsOfEachGroup() {
        XCTAssertEqual(Tool.tools(.film).map(\.label), ["Strength", "Push", "Grain", "Grain size", "Roughness", "Fade"])
        XCTAssertEqual(Tool.tools(.light).map(\.label), ["Exposure", "Contrast", "Brightness", "Highlights", "Shadows", "Whites", "Blacks"])
        XCTAssertEqual(Tool.tools(.colour).map(\.label), ["Tint", "Vibrance", "Saturation", "Black and white"])
        XCTAssertTrue(Tool.tools(.curve).isEmpty)
    }

    func testReadouts() {
        let light = Tool.tools(.light), film = Tool.tools(.film)
        let exposure = light[0], contrast = light[1]
        XCTAssertEqual(Tool.readout(0.35, exposure), "+0.35")
        XCTAssertEqual(Tool.readout(-1.2, exposure), "−1.20")
        XCTAssertEqual(Tool.readout(0, exposure), "0.00")
        XCTAssertEqual(Tool.readout(0.12, contrast), "+12")
        XCTAssertEqual(Tool.readout(-0.4, contrast), "−40")
        XCTAssertEqual(Tool.readout(0, contrast), "0")
        XCTAssertEqual(Tool.readout(1, film[0]), "100%")
        XCTAssertEqual(Tool.readout(0.18, film[2]), "18")
        XCTAssertEqual(Tool.readout(0.18, film[3]), "18")
        XCTAssertEqual(Tool.readout(kelvin: 3150), "3150 K")
    }

    func testFadeReadsInPercentAndPushInThirds() {
        let film = Tool.tools(.film), fade = film[5], push = film[1]
        XCTAssertEqual(Tool.readout(0.25, fade), "25%")
        XCTAssertEqual(push.range, -2...2)
        let thirds = (-6...6).map { Tool.readout(Tool.snap(Double($0) / 3, push), push) }
        XCTAssertEqual(thirds, ["−2", "−1⅔", "−1⅓", "−1", "−⅔", "−⅓", "0", "+⅓", "+⅔", "+1", "+1⅓", "+1⅔", "+2"])
    }

    func testTemperatureSliderIsLinearInMiredsFrom2000To12000() {
        XCTAssertEqual(Tool.kelvin(slider: 0), 2000)
        XCTAssertEqual(Tool.kelvin(slider: 1), 12000)
        XCTAssertEqual(Tool.kelvin(slider: 0.5), 3450)
        XCTAssertEqual(Tool.slider(kelvin: 2000), 0)
        XCTAssertEqual(Tool.slider(kelvin: 12000), 1, accuracy: 1e-9)
    }

    func testSnapLandsOnTheStepsDecimals() {
        let exposure = Tool.tools(.light)[0], contrast = Tool.tools(.light)[1]
        XCTAssertEqual(Tool.snap(0.3512, exposure), 0.35)
        XCTAssertEqual("\(Tool.snap(0.3512, exposure))", "0.35")
        XCTAssertEqual("\(Tool.snap(0.0712, contrast))", "0.07")
        XCTAssertEqual(Tool.snap(9, exposure), 3)
        XCTAssertEqual(Tool.snap(-9, contrast), -1)
    }

    func testAsShotKelvinReadsRoundedTo50() {
        XCTAssertEqual(Tool.readout(kelvin: 6504), "6500 K")
        XCTAssertEqual(Tool.readout(kelvin: 6530), "6550 K")
    }

    func testEveryRangeHoldsTheNeutralValue() {
        for g in EditorGroup.allCases {
            for t in Tool.tools(g) {
                XCTAssertTrue(t.range.contains(Recipe.neutral[keyPath: t.key]), t.label)
            }
        }
        for b in MixerBand.allCases {
            for t in Tool.mixer(b) {
                XCTAssertTrue(t.range.contains(Recipe.neutral[keyPath: t.key]), "\(b) \(t.label)")
            }
        }
    }

    func testMixerToolsFollowTheBand() {
        let tools = Tool.mixer(.blue)
        XCTAssertEqual(tools.map(\.label), ["Hue", "Saturation", "Brightness"])
        var r = Recipe.neutral
        r[keyPath: tools[1].key] = 0.5
        XCTAssertEqual(r.mixer[.blue].saturation, 0.5)
        XCTAssertEqual(r.mixer[.red].saturation, 0)
        XCTAssertEqual(Tool.readout(0.12, tools[0]), "+12")
        XCTAssertTrue(Tool.tools(.mixer).isEmpty)
    }

    func testDetailTools() {
        let tools = Tool.tools(.detail)
        XCTAssertEqual(tools.map(\.label), ["Sharpen", "Texture", "Clarity", "Dehaze", "Noise", "Colour noise", "Lens blur", "Focus"])
        var r = Recipe.neutral
        r[keyPath: tools[3].key] = 0.4
        XCTAssertEqual(r.detail.dehaze, 0.4)
    }

    func testOpticsTools() {
        XCTAssertEqual(Tool.tools(.optics).map(\.label), ["Distortion", "Vignette", "Vignette size", "Fringe"])
        XCTAssertEqual(Tool.readout(Recipe.neutral.optics.midpoint, Tool.tools(.optics)[2]), "50")
    }

    @MainActor func testMidpointResetsToHalf() throws {
        let d = try Darkroom(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), library: MemoryPhotoLibrary())
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        let m = EditorModel(negative: n, darkroom: d)
        m.change { $0.optics.midpoint = 0.9 }
        m.resetTool(\.optics.midpoint)
        XCTAssertEqual(m.recipe.optics.midpoint, 0.5)
    }

    func testHugeValuesReadOutAtTheEndsOfTheRange() {
        for g in [EditorGroup.detail, .optics] {
            for t in Tool.tools(g) {
                let hi = Tool.readout(1e19, t), lo = Tool.readout(-1e19, t)
                XCTAssertEqual(hi, Tool.readout(t.range.upperBound, t), t.label)
                XCTAssertEqual(lo, Tool.readout(t.range.lowerBound, t), t.label)
            }
        }
        XCTAssertEqual(Tool.readout(1e19, Tool.tools(.detail)[0]), "100")
        XCTAssertEqual(Tool.readout(-1e19, Tool.tools(.detail)[1]), "\u{2212}100")
    }

    func testGradeHasBalance() {
        XCTAssertEqual(Tool.tools(.grade).map(\.label), ["Balance"])
    }

    @MainActor func testARecipeRowSaysItsFilmStrengthAndWhatElseItChanges() {
        var r = Recipe.neutral
        r.film = FilmSetting.picking(FilmStock.stock(id: "harvest-200")); r.film.strength = 0.8; r.film.push = 1
        XCTAssertEqual(RecipesSheet.summary(r), "Harvest 200, 80%, push +1")
        r.exposure = -0.3
        XCTAssertTrue(RecipesSheet.summary(r).contains("\u{2212}0.30 EV"))
    }
    @MainActor func testTheStockCardsRedrawForFadeAndPushButNotForTheFilmsOwnSettings() {
        var r = Recipe.neutral; r.exposure = 0.4
        let key = EditorScreen.thumbnailLook(r)
        var other = r; other.film = .picking(.stock(id: "grit-400")); other.film.strength = 0.3; other.film.grainSize = 0.9
        XCTAssertEqual(EditorScreen.thumbnailLook(other), key)
        var faded = r; faded.film.fade = 0.3
        XCTAssertNotEqual(EditorScreen.thumbnailLook(faded), key)
        var pushed = r; pushed.film.push = 1
        XCTAssertNotEqual(EditorScreen.thumbnailLook(pushed), key)
    }
}

extension EditorScreenTests {
    /// A recipe file may hold any finite value; Int(Double) traps past Int's range, so every readout clamps first.
    @MainActor func testHugeValuesFromARecipeFileDoNotCrashTheReadouts() throws {
        let json = #"{"version":4,"film":{"stockID":"neutral-200","strength":1,"grain":0.18,"grainSize":0.4},"exposure":1e19,"#
            + #""contrast":-1e19,"temperature":1e19,"curve":{"all":[0,0.25,1e19,0.75,1],"red":[0,0.25,0.5,0.75,1],"#
            + #""green":[0,0.25,0.5,0.75,1],"blue":[0,0.25,0.5,0.75,1]},"#
            + #""mixer":{"red":{"hue":1e19,"saturation":-1e19,"brightness":1e300}},"#
            + #""grade":{"shadows":{"hue":1e19,"amount":1e19},"midtones":{"hue":-1e300,"amount":0.5},"highlights":{"hue":0,"amount":0},"balance":1e19}}"#
        let r = try Recipe(data: Data(json.utf8))
        for b in MixerBand.allCases {
            for t in Tool.mixer(b) { _ = Tool.readout(r[keyPath: t.key], t) }
        }
        for g in EditorGroup.allCases { for t in Tool.tools(g) { _ = Tool.readout(r[keyPath: t.key], t) } }
        for k in [\Recipe.effects.leak, \.effects.dust, \.effects.glow] { _ = Tool.readout(1e300, Tool(label: "", key: k, range: 0...1, step: 0.01)) }
        XCTAssertEqual(Tool.readout(r.mixer[.red].hue, Tool.mixer(.red)[0]), "+100")
        XCTAssertEqual(Tool.readout(r.grade.shadows.amount, Tool.grade(\.grade.shadows)[1]), "100")
        for t in Tool.tones.flatMap({ Tool.grade($0.key) }) { _ = Tool.readout(r[keyPath: t.key], t) }
        _ = Tool.readout(kelvin: r.temperature!)
    }
}

// MARK: Crop

extension EditorScreenTests {
    private static let full = CGSize(width: 4000, height: 3000)

    @MainActor private func model(_ recipe: Recipe = .neutral, on d: Darkroom? = nil) throws -> (EditorModel, Darkroom) {
        let d = try d ?? Darkroom(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), library: MemoryPhotoLibrary())
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: recipe, layers: [.processed], processed: true, photosAssetID: nil)
        return (EditorModel(negative: n, darkroom: d), d)
    }

    func testCropToolsAndCopy() {
        XCTAssertEqual(CropAspect.allCases.map(\.title), ["Original", "Square", "2:3", "4:5", "9:16"])
        XCTAssertTrue(Tool.tools(.crop).allSatisfy(EditorScreen.movesCrop))
        XCTAssertFalse(Tool.tools(.optics).contains(where: EditorScreen.movesCrop), "the lens corrections share the tab, not the geometry")
        let tools = Tool.tools(.crop)
        XCTAssertEqual(tools.map(\.label), ["Straighten", "Vertical", "Horizontal"])
        XCTAssertEqual(tools.map(\.range), [-45...45, -1...1, -1...1])
        XCTAssertEqual(tools[0].step, 0.1)
        XCTAssertEqual(Tool.readout(2.5, tools[0]), "+2.5°")
        XCTAssertEqual(Tool.readout(-1e19, tools[0]), "\u{2212}45.0°")
        XCTAssertEqual(Tool.readout(0.3, tools[1]), "+30")
        XCTAssertNotNil(tools[1].hint); XCTAssertNotNil(tools[2].hint)
    }

    @MainActor func testRotateSwapsTheCanvasShape() throws {
        let (m, _) = try model()
        XCTAssertEqual(EditorScreen.pictureAspect(m.recipe.crop, fullSize: Self.full), 4.0 / 3, accuracy: 1e-9)
        m.rotate(fullSize: Self.full)
        XCTAssertEqual(m.recipe.crop.quarterTurns, 3)     // anti-clockwise, as Photos turns
        XCTAssertEqual(EditorScreen.pictureAspect(m.recipe.crop, fullSize: Self.full), 3.0 / 4, accuracy: 1e-9)
        for _ in 0..<3 { m.rotate(fullSize: Self.full) }
        XCTAssertEqual(m.recipe.crop.quarterTurns, 0)
    }

    @MainActor func testPasteKeepsThisFramesCrop() throws {
        let (source, d) = try model()
        source.pick(.square, fullSize: Self.full)
        source.change { $0.exposure = 0.5 }
        source.copy()
        let (target, _) = try model(on: d)
        target.pick(.fourFive, fullSize: Self.full)
        let crop = target.recipe.crop
        target.paste()
        XCTAssertEqual(target.recipe.exposure, 0.5)
        XCTAssertEqual(target.recipe.crop, crop)
        target.apply(NamedRecipe(name: "Look", recipe: source.recipe))
        XCTAssertEqual(target.recipe.crop, crop)
        target.change { $0.contrast = 0.2 }
        target.resetCrop()
        XCTAssertTrue(target.recipe.crop.isNeutral)
        XCTAssertEqual(target.recipe.contrast, 0.2)
        XCTAssertEqual(target.recipe.exposure, 0.5)
    }

    @MainActor func testStraightenClampsTheWindow() throws {
        let (m, _) = try model()
        m.changeCrop(fullSize: Self.full) { $0.straighten = 30 }
        XCTAssertEqual(m.recipe.crop.straighten, 30)
        XCTAssertLessThan(m.recipe.crop.rect.width, 1)
        XCTAssertEqual(m.recipe.crop.rect, CropGeometry.clampedRect(m.recipe.crop, fullSize: Self.full))
        // A 4:5 window keeps its shape in pixels through a straighten.
        let (f, _) = try model()
        f.pick(.fourFive, fullSize: Self.full)
        f.changeCrop(fullSize: Self.full) { $0.straighten = -12 }
        let box = CropGeometry(crop: f.recipe.crop, fullSize: Self.full).transformedSize, r = f.recipe.crop.rect
        XCTAssertEqual(Double(r.width * box.width / (r.height * box.height)), 1.25, accuracy: 1e-6)
    }

    @MainActor func testCropUndoIsOneStep() throws {
        let (m, _) = try model()
        m.pick(.square, fullSize: Self.full)
        let before = m.recipe
        m.beginGesture()
        var r = m.recipe.crop.rect
        for _ in 0..<5 {
            r = CropWindowMath.moved(r, by: CGSize(width: 0.02, height: 0), in: CGRect(x: 0, y: 0, width: 1, height: 1))
            m.change { $0.crop.rect = r }
        }
        m.endGesture()
        XCTAssertNotEqual(m.recipe, before)
        m.undo()
        XCTAssertEqual(m.recipe, before)
    }

    @MainActor func testTurnIsOffOnOriginalAndSquareAndJudgedInPixels() throws {
        let (m, _) = try model()
        XCTAssertFalse(EditorScreen.canTurn(m.recipe.crop))
        m.pick(.square, fullSize: Self.full)
        XCTAssertFalse(EditorScreen.canTurn(m.recipe.crop))
        m.pick(.twoThree, fullSize: Self.full)
        XCTAssertTrue(EditorScreen.canTurn(m.recipe.crop))
        XCTAssertFalse(CropWindowMath.isTall(m.recipe.crop.rect, in: CGSize(width: 4000, height: 3000)))
        m.turn(fullSize: Self.full)
        XCTAssertTrue(m.recipe.crop.turned)
        XCTAssertTrue(CropWindowMath.isTall(m.recipe.crop.rect, in: CGSize(width: 4000, height: 3000)))
        // 0.5 × 0.6 of a 4:3 picture is wide in pixels.
        XCTAssertFalse(CropWindowMath.isTall(CGRect(x: 0, y: 0, width: 0.5, height: 0.6), in: CGSize(width: 4000, height: 3000)))
    }

    /// Where normalized output position `u` samples the source.
    private func source(_ g: CropGeometry, _ u: CGPoint) -> CGPoint {
        g.source(ofOutput: CGPoint(x: u.x * g.outputSize.width, y: u.y * g.outputSize.height))
    }

    private static let samples = [CGPoint(x: 0.1, y: 0.2), CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0.9, y: 0.15), CGPoint(x: 0.3, y: 0.85), CGPoint(x: 0.97, y: 0.97)]

    @MainActor func testFlipMirrorsWhatIsOnScreen() throws {
        for k in 0..<4 {
            for (straighten, vertical, horizontal) in [(0.0, 0.0, 0.0), (7.3, 0.0, 0.0), (-12.0, 0.3, 0.4)] {
                let (m, _) = try model()
                m.pick(.fourFive, fullSize: Self.full)
                for _ in 0..<k { m.rotate(fullSize: Self.full) }
                m.changeCrop(fullSize: Self.full) { $0.straighten = straighten; $0.vertical = vertical; $0.horizontal = horizontal }
                m.change { $0.crop.rect.origin.x = min($0.crop.rect.minX + 0.03, 1 - $0.crop.rect.width) }   // off centre
                m.change { $0.crop.rect = CropGeometry.clampedRect($0.crop, fullSize: Self.full) }
                let before = CropGeometry(crop: m.recipe.crop, fullSize: Self.full)
                m.flip(fullSize: Self.full)
                let after = CropGeometry(crop: m.recipe.crop, fullSize: Self.full)
                XCTAssertEqual(after.outputSize, before.outputSize, "k \(k), \(straighten)°")
                for u in Self.samples {
                    let a = source(after, u), b = source(before, CGPoint(x: 1 - u.x, y: u.y))
                    XCTAssertEqual(a.x, b.x, accuracy: 1e-3, "k \(k), \(straighten)°, \(u)")
                    XCTAssertEqual(a.y, b.y, accuracy: 1e-3, "k \(k), \(straighten)°, \(u)")
                }
                m.flip(fullSize: Self.full)
                XCTAssertEqual(m.recipe.crop.quarterTurns, (4 - k) % 4)     // k anti-clockwise presses
                XCTAssertEqual(m.recipe.crop.straighten, straighten)
            }
        }
    }

    @MainActor func testOriginalIsThePhotosShapeWhicheverComesFirst() throws {
        let (a, _) = try model()
        a.changeCrop(fullSize: Self.full) { $0.straighten = 10 }
        a.pick(.original, fullSize: Self.full)
        let (b, _) = try model()
        b.pick(.original, fullSize: Self.full)
        b.changeCrop(fullSize: Self.full) { $0.straighten = 10 }
        let sa = CropGeometry(crop: a.recipe.crop, fullSize: Self.full).outputSize, sb = CropGeometry(crop: b.recipe.crop, fullSize: Self.full).outputSize
        XCTAssertLessThanOrEqual(abs(sa.height * sb.width / sb.height - sa.width), 1, "\(sa) against \(sb)")
        XCTAssertEqual(Double(sa.width / sa.height), 4.0 / 3, accuracy: 0.002)
    }

    /// An anti-clockwise turn carries the keystone with the picture: the whole canvas after it is the one before, turned.
    @MainActor func testRotateCarriesThePerspective() throws {
        let (m, _) = try model()
        m.changeCrop(fullSize: Self.full) { $0.vertical = 0.5; $0.horizontal = -0.3; $0.straighten = 4 }
        let before = CropGeometry(crop: m.recipe.crop, fullSize: Self.full).uncropped()
        m.rotate(fullSize: Self.full)
        XCTAssertEqual(m.recipe.crop.vertical, -0.3); XCTAssertEqual(m.recipe.crop.horizontal, -0.5)
        let after = CropGeometry(crop: m.recipe.crop, fullSize: Self.full).uncropped()
        for u in Self.samples {      // turned anti-clockwise, (x, y) of the old canvas lands at (y, 1 - x)
            let a = source(after, CGPoint(x: u.y, y: 1 - u.x)), b = source(before, u)
            XCTAssertEqual(a.x, b.x, accuracy: 1e-3, "\(u)"); XCTAssertEqual(a.y, b.y, accuracy: 1e-3, "\(u)")
        }
    }
}


// MARK: Effects

extension EditorScreenTests {
    @MainActor private func effectsModel(_ recipe: Recipe = .neutral, on d: Darkroom? = nil, shotAt: Date = Date()) throws -> (EditorModel, Darkroom) {
        let d = try d ?? Darkroom(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), library: MemoryPhotoLibrary())
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: shotAt, recipe: recipe, layers: [.processed], processed: true, photosAssetID: nil)
        return (EditorModel(negative: n, darkroom: d), d)
    }

    func testEffectsTools() {
        let tools = Tool.tools(.effects)
        XCTAssertEqual(tools.map(\.label), ["Halation", "Glow", "Light leak", "Dust"])
        XCTAssertEqual(tools.map(\.key), [\Recipe.effects.halation, \.effects.glow, \.effects.leak, \.effects.dust])
        for t in tools { XCTAssertEqual(t.range, 0...1); XCTAssertEqual(t.step, 0.01) }
        XCTAssertEqual(Tool.readout(0.35, tools[0]), "35")
        XCTAssertEqual(EditorScreen.stampHint(shotAt: Date()), "Shows the day the photo was taken.")
        XCTAssertEqual(EditorScreen.stampHint(shotAt: .distantPast), "This photo has no date.")
    }

    func testHugeEffectValuesReadOut() {
        let t = Tool.tools(.effects)[0]
        XCTAssertEqual(Tool.readout(1e300, t), "100")
        XCTAssertEqual(Tool.readout(-1e9, t), "0")
    }

    @MainActor func testPasteCarriesEffectsButNotCrop() throws {
        var r = Recipe.neutral
        r.effects = Effects(leak: 0.4, border: .black, dateStamp: true)
        let (source, d) = try effectsModel(r)
        source.copy()
        let (target, _) = try effectsModel(on: d)
        target.pick(.fourFive, fullSize: CGSize(width: 4000, height: 3000))
        let crop = target.recipe.crop
        target.paste()
        XCTAssertEqual(target.recipe.effects, r.effects)
        XCTAssertEqual(target.recipe.crop, crop)
        let (named, _) = try effectsModel(on: d)
        named.pick(.fourFive, fullSize: CGSize(width: 4000, height: 3000))
        named.apply(NamedRecipe(name: "Look", recipe: r))
        XCTAssertEqual(named.recipe.effects, r.effects)
        XCTAssertEqual(named.recipe.crop, crop)
    }

    @MainActor func testBorderAndStampAreOneUndoStep() throws {
        let (m, _) = try effectsModel()
        m.change { $0.effects.border = .white }
        m.change { $0.effects.dateStamp = true }
        m.undo()
        XCTAssertEqual(m.recipe.effects.border, .white); XCTAssertFalse(m.recipe.effects.dateStamp)
        m.undo()
        XCTAssertEqual(m.recipe.effects.border, .none)
    }

    @MainActor func testResetInEffectsResetsTheLook() throws {
        var r = Recipe.neutral
        r.effects = Effects(leak: 0.4, dust: 0.2, glow: 0.7, border: .black, dateStamp: true, unknown: ["future": .number(3)])
        r.exposure = 0.5
        let (m, _) = try effectsModel(r)
        m.reset()
        XCTAssertEqual(m.recipe, m.unedited)
        XCTAssertTrue(m.recipe.effects.isNeutral)
        XCTAssertEqual(m.recipe.effects.unknown["future"], .number(3))
    }

    // MARK: Masks

    func testMaskTools() {
        let id = UUID()
        let b = Tool.selection(id, .brightness)
        XCTAssertEqual(b.map(\.label), ["Amount", "Darkest", "Brightest", "Softness"])
        XCTAssertEqual(b[1].key, \Recipe.[mask: id].low)
        XCTAssertEqual(b[2].key, \Recipe.[mask: id].high)
        for t in b { XCTAssertEqual(t.range, 0...1); XCTAssertEqual(t.step, 0.01) }
        XCTAssertEqual(Tool.readout(1, b[0]), "100%")
        XCTAssertEqual(Tool.readout(0.6, b[1]), "60")
        let c = Tool.selection(id, .colour)
        XCTAssertEqual(c.map(\.label), ["Amount", "Colour", "Reach", "Softness"])
        XCTAssertEqual(c[1].range, 0...360); XCTAssertEqual(c[1].step, 1)
        XCTAssertEqual(Tool.readout(220, c[1]), "220°")
        XCTAssertEqual(c[2].range, 1...90); XCTAssertEqual(c[2].step, 1)
        XCTAssertEqual(Tool.readout(30, c[2]), "30°")
        XCTAssertEqual(Tool.selection(id, .brush).map(\.label), ["Amount"])

        let light = Tool.local(id, .light)
        XCTAssertEqual(light.map(\.label), ["Exposure", "Contrast", "Brightness", "Highlights", "Shadows", "Whites", "Blacks"])
        XCTAssertEqual(light[0].key, \Recipe.[mask: id].local.exposure)
        XCTAssertEqual(light[0].range, -3...3); XCTAssertEqual(light[0].step, 0.05)
        XCTAssertEqual(Tool.readout(0.35, light[0]), "+0.35")
        let colour = Tool.local(id, .colour)
        XCTAssertEqual(colour.map(\.label), ["Temperature", "Tint", "Vibrance", "Saturation"])
        for t in colour { XCTAssertEqual(t.range, -1...1) }
        let detail = Tool.local(id, .detail)
        XCTAssertEqual(detail.map(\.label), ["Sharpen", "Texture", "Clarity", "Dehaze"])
        for t in detail.suffix(3) { XCTAssertEqual(t.range, -1...1) }
        XCTAssertEqual(detail[0].range, 0...1)
        XCTAssertTrue(Tool.local(id, .curve).isEmpty)
        XCTAssertTrue(Tool.tools(.masks).isEmpty)

        let every = MaskKind.allCases.flatMap { Tool.selection(id, $0) } + LocalSection.allCases.flatMap { Tool.local(id, $0) }
        for t in every { XCTAssertTrue(t.range.contains(Recipe.neutral[keyPath: t.key]), t.label) }
    }

    @MainActor func testHugeMaskValuesReadOut() {
        let id = UUID()
        var m = Mask(id: id, kind: .colour)
        m.local.exposure = 1e300; m.hue = -1e9; m.amount = .nan
        var r = Recipe.neutral; r.masks = [m]
        let exposure = Tool.local(id, .light)[0], c = Tool.selection(id, .colour)
        XCTAssertEqual(Tool.readout(r[keyPath: exposure.key], exposure), "+3.00")
        XCTAssertEqual(Tool.readout(r[keyPath: c[1].key], c[1]), "0°")
        XCTAssertEqual(Tool.readout(r[keyPath: c[0].key], c[0]), "0%")
        for t in c + LocalSection.allCases.flatMap({ Tool.local(id, $0) }) { _ = Tool.readout(.nan, t); _ = Tool.readout(-.infinity, t) }
    }

    @MainActor func testMaskTitlesCountFromOne() {
        var r = Recipe.neutral
        r.masks = [Mask(kind: .colour), Mask(kind: .brush)]
        XCTAssertEqual(AreaWords.title(r, r.masks[0].id), "One colour")
        XCTAssertEqual(AreaWords.title(r, r.masks[1].id), "Brush")
        XCTAssertEqual(AreaWords.addHint(count: 7), "")
    }

    func testCanvasPointsMapToTheSource() throws {
        let full = CGSize(width: 4000, height: 3000)
        func at(_ x: CGFloat, _ y: CGFloat, _ picture: CGSize, _ crop: Crop) throws -> SIMD2<Double> {
            try XCTUnwrap(BrushMath.point(CGPoint(x: x, y: y), in: picture, crop: crop, fullSize: full))
        }
        let wide = CGSize(width: 400, height: 300), tall = CGSize(width: 300, height: 400)
        let centre = try at(200, 150, wide, Crop())
        XCTAssertEqual(centre.x, 0.5, accuracy: 1e-6); XCTAssertEqual(centre.y, 0.5, accuracy: 1e-6)
        let origin = try at(0, 0, wide, Crop())
        XCTAssertEqual(origin.x, 0, accuracy: 1e-6); XCTAssertEqual(origin.y, 0, accuracy: 1e-6)
        let turned = try at(300, 0, tall, Crop(quarterTurns: 1))          // the top-right of the turned picture
        XCTAssertEqual(turned.x, 0, accuracy: 1e-3); XCTAssertEqual(turned.y, 0, accuracy: 1e-3)
        let flipped = try at(0, 0, wide, Crop(flipped: true))
        XCTAssertEqual(flipped.x, 1, accuracy: 1e-6); XCTAssertEqual(flipped.y, 0, accuracy: 1e-6)
        var tilted = Crop(); tilted.straighten = 10
        let box = CropGeometry(crop: tilted, fullSize: full).uncropped().outputSize
        let corner = try at(0, 0, CGSize(width: box.width / 10, height: box.height / 10), tilted)
        XCTAssertTrue(corner.x < 0 || corner.x > 1 || corner.y < 0 || corner.y > 1, "\(corner)")   // the raster clips it
        XCTAssertNil(BrushMath.point(.zero, in: .zero, crop: Crop(), fullSize: full))
        XCTAssertNil(BrushMath.point(CGPoint(x: CGFloat.nan, y: 0), in: wide, crop: Crop(), fullSize: full))
    }

    func testStrokesAreSpacedAndCapped() {
        let s = BrushStroke(points: [0.5, 0.5], radius: 0.05)
        XCTAssertNil(BrushMath.adding([0.501, 0.5], to: s))
        XCTAssertEqual(BrushMath.adding([0.52, 0.5], to: s)?.points, [0.5, 0.5, 0.52, 0.5])
        // On a 4:3 picture a step down the short side is shorter in long-edge units: 0.015 of the height is 0.01125.
        XCTAssertNil(BrushMath.adding([0.5, 0.515], to: s, fullSize: CGSize(width: 4000, height: 3000)))
        let full = BrushStroke(points: (0..<4096).flatMap { [Double($0) / 4096, 0] }, radius: 0.05)
        XCTAssertNil(BrushMath.adding([0.5, 0.9], to: full))
    }

    func testBrushRadiusFollowsSize() {
        XCTAssertEqual(BrushSettings().radius, 0.01 + 0.24 * 0.3, accuracy: 1e-12)
        XCTAssertEqual(BrushSettings(), BrushSettings(size: 0.3, feather: 0.5, flow: 1, erase: false))
    }

    /// A black and white film at full strength offers only the Mixer's Brightness; below full strength, or on colour film, all three.
    func testTheMixerIsBrightnessOnlyOnFullStrengthBlackAndWhite() throws {
        let mono = try XCTUnwrap(FilmStock.all.first { $0.mono != nil }), colour = try XCTUnwrap(FilmStock.all.first { $0.mono == nil })
        var r = Recipe.neutral
        r.film.stockID = mono.id; r.film.strength = 1
        XCTAssertTrue(EditorScreen.mixerIsBrightnessOnly(r))
        r.film.strength = 0.6
        XCTAssertFalse(EditorScreen.mixerIsBrightnessOnly(r))
        r.film.stockID = colour.id; r.film.strength = 1
        XCTAssertFalse(EditorScreen.mixerIsBrightnessOnly(r))
        XCTAssertEqual(Tool.mixer(.red).last?.label, "Brightness")
    }
}
