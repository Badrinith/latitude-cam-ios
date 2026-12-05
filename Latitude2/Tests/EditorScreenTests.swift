import XCTest
import LatitudeKit
@testable import Latitude2

final class EditorScreenTests: XCTestCase {
    func testGroupsInTheMockupsOrder() {
        XCTAssertEqual(EditorGroup.allCases.map(\.title), ["Film", "Light", "Curve", "Colour", "Mixer", "Grade", "Detail", "Optics"])
    }

    func testToolsOfEachGroup() {
        XCTAssertEqual(Tool.tools(.film).map(\.label), ["Strength", "Grain", "Grain size", "Fade", "Push"])
        XCTAssertEqual(Tool.tools(.light).map(\.label), ["Exposure", "Contrast", "Highlights", "Shadows", "Whites", "Blacks"])
        XCTAssertEqual(Tool.tools(.colour).map(\.label), ["Tint", "Vibrance", "Saturation"])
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
        XCTAssertEqual(Tool.readout(0.18, film[1]), "18")
        XCTAssertEqual(Tool.readout(0.18, film[2]), "18")
        XCTAssertEqual(Tool.readout(kelvin: 3150), "3150 K")
    }

    func testFadeReadsInPercentAndPushInThirds() {
        let film = Tool.tools(.film), fade = film[3], push = film[4]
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
        XCTAssertEqual(tools.map(\.label), ["Sharpen", "Clarity", "Texture", "Dehaze", "Noise reduction", "Colour noise"])
        var r = Recipe.neutral
        r[keyPath: tools[3].key] = 0.4
        XCTAssertEqual(r.detail.dehaze, 0.4)
    }

    func testOpticsTools() {
        XCTAssertEqual(Tool.tools(.optics).map(\.label), ["Fringe removal", "Distortion", "Vignette", "Midpoint"])
        XCTAssertEqual(Tool.readout(Recipe.neutral.optics.midpoint, Tool.tools(.optics)[3]), "50")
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
    @MainActor func testTheStockCardsRedrawForFadeAndPushButNotForTheFilmsOwnSettings() {
        var r = Recipe.neutral; r.exposure = 0.4
        let key = EditorScreen.thumbnailLook(r)
        var other = r; other.film = .picking(.stock(id: "trio-400")); other.film.strength = 0.3; other.film.grainSize = 0.9
        XCTAssertEqual(EditorScreen.thumbnailLook(other), key)
        var faded = r; faded.film.fade = 0.3
        XCTAssertNotEqual(EditorScreen.thumbnailLook(faded), key)
        var pushed = r; pushed.film.push = 1
        XCTAssertNotEqual(EditorScreen.thumbnailLook(pushed), key)
    }
}

extension EditorScreenTests {
    func testSwatchValueSaysWhatTheBandIsSetTo() {
        XCTAssertEqual(EditorScreen.swatchValue(MixerShift(), selected: false), "Unchanged")
        XCTAssertEqual(EditorScreen.swatchValue(MixerShift(), selected: true), "Selected, Unchanged")
        XCTAssertEqual(EditorScreen.swatchValue(MixerShift(hue: 0.1, brightness: -0.2), selected: false), "hue 10, brightness -20")
    }

    /// A recipe file may hold any finite value; Int(Double) traps past Int's range, so every readout clamps first.
    func testHugeValuesFromARecipeFileDoNotCrashTheReadouts() throws {
        let json = #"{"version":4,"film":{"stockID":"neutral-200","strength":1,"grain":0.18,"grainSize":0.4},"exposure":1e19,"#
            + #""contrast":-1e19,"temperature":1e19,"curve":{"all":[0,0.25,1e19,0.75,1],"red":[0,0.25,0.5,0.75,1],"#
            + #""green":[0,0.25,0.5,0.75,1],"blue":[0,0.25,0.5,0.75,1]},"#
            + #""mixer":{"red":{"hue":1e19,"saturation":-1e19,"brightness":1e300}},"#
            + #""grade":{"shadows":{"hue":1e19,"amount":1e19},"midtones":{"hue":-1e300,"amount":0.5},"highlights":{"hue":0,"amount":0},"balance":1e19}}"#
        let r = try Recipe(data: Data(json.utf8))
        for b in MixerBand.allCases {
            _ = EditorScreen.swatchValue(r.mixer[b], selected: b == .red)
            for t in Tool.mixer(b) { _ = Tool.readout(r[keyPath: t.key], t) }
        }
        XCTAssertEqual(EditorScreen.swatchValue(r.mixer[.red], selected: false), "hue 100, saturation -100, brightness 100")
        for g in EditorGroup.allCases { for t in Tool.tools(g) { _ = Tool.readout(r[keyPath: t.key], t) } }
        XCTAssertEqual(Tool.readout(r.mixer[.red].hue, Tool.mixer(.red)[0]), "+100")
        _ = Tool.readout(kelvin: r.temperature!)
        XCTAssertEqual(GradeWheelView.value(hue: r.grade.shadows.hue, amount: r.grade.shadows.amount).hasSuffix("100%"), true)
        _ = GradeWheelView.value(hue: r.grade.midtones.hue, amount: r.grade.midtones.amount)
        XCTAssertEqual(GradeWheelView.value(hue: 200, amount: 0), "None")
        XCTAssertEqual(GradeWheelView.value(hue: 375, amount: 0.25), "Hue 15\u{00B0}, 25%")
    }
}
