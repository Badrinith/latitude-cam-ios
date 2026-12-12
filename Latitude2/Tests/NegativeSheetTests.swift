import XCTest
import LatitudeKit
@testable import Latitude2

@MainActor final class NegativeSheetTests: XCTestCase {
    private func negative(_ layers: Set<Layer>) -> Negative {
        Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: layers, processed: layers.isDisjoint(with: [.sensorRAW, .proRAW]), photosAssetID: nil)
    }
    private func plate(_ title: String, _ plates: [NegativeSheet.Plate]) throws -> NegativeSheet.Plate {
        try XCTUnwrap(plates.first { $0.title == title }, title)
    }

    func testPlatesForASensorRAWFrameInTheMockupsOrder() throws {
        let plates = NegativeSheet.plates(for: negative([.sensorRAW]), bytes: [.sensorRAW: 25_000_000])
        XCTAssertEqual(plates.map(\.title), ["Sensor RAW", "ProRAW 48 MP", "Depth", "HDR gain map", "Recipe"])
        let raw = plates[0]
        XCTAssertTrue(raw.present); XCTAssertFalse(raw.canSwitchOff)
        XCTAssertEqual(raw.note, "A frame keeps at least one picture."); XCTAssertEqual(raw.bytes, 25_000_000)
        XCTAssertEqual(NegativeSheet.detail(raw), "Bayer DNG · 12 MP · 25 MB · A frame keeps at least one picture.")
        XCTAssertFalse(plates[1].present); XCTAssertEqual(NegativeSheet.detail(plates[1]), "Not recorded for this frame.")
        XCTAssertFalse(plates[2].present); XCTAssertEqual(plates[2].note, "Not recorded for this frame.")   // depth: the camera records it now
        XCTAssertFalse(plates[2].canSwitchOff)
        XCTAssertFalse(plates[3].present); XCTAssertEqual(plates[3].note, "Film-Prograph doesn't record this yet.")
        let recipe = plates[4]
        XCTAssertNil(recipe.layer); XCTAssertTrue(recipe.present); XCTAssertFalse(recipe.canSwitchOff)
        XCTAssertEqual(NegativeSheet.detail(recipe), "The look, as text")
    }

    /// A kept depth layer shows what it is and its size, and can go; the photo beside it is the frame's last picture and cannot.
    func testTheDepthPlateIsRealWhenKept() throws {
        let plates = NegativeSheet.plates(for: negative([.processed, .depth]), bytes: [.processed: 3_000_000, .depth: 12_288])
        let depth = try plate("Depth", plates)
        XCTAssertTrue(depth.present); XCTAssertTrue(depth.canSwitchOff); XCTAssertNil(depth.note)
        XCTAssertEqual(depth.kind, "Disparity · 1× lens"); XCTAssertEqual(depth.bytes, 12_288)
        XCTAssertEqual(NegativeSheet.detail(depth), "Disparity · 1× lens · 12 KB")
        XCTAssertEqual(NegativeSheet.deleteTitle(depth), "Delete the Depth?")
        let photo = try plate("Camera photo", plates)
        XCTAssertFalse(photo.canSwitchOff); XCTAssertEqual(photo.note, "A frame keeps at least one picture.")
        XCTAssertEqual(try plate("HDR gain map", plates).note, "Film-Prograph doesn't record this yet.")
    }

    func testBothRAWsCanEachBeSwitchedOff() throws {
        let plates = NegativeSheet.plates(for: negative([.sensorRAW, .proRAW]), bytes: [:])
        XCTAssertTrue(try plate("ProRAW 48 MP", plates).canSwitchOff)
        XCTAssertTrue(try plate("Sensor RAW", plates).canSwitchOff)
        XCTAssertNil(try plate("Sensor RAW", plates).note)
        XCTAssertEqual(NegativeSheet.detail(try plate("ProRAW 48 MP", plates)), "Linear DNG · merged by Apple")
    }

    func testAProcessedFrameShowsTheCameraPhotoPlate() throws {
        let plates = NegativeSheet.plates(for: negative([.processed]), bytes: [:])
        let photo = try plate("Camera photo", plates)
        XCTAssertTrue(photo.present); XCTAssertFalse(photo.canSwitchOff)
        XCTAssertFalse(NegativeSheet.plates(for: negative([.sensorRAW]), bytes: [:]).contains { $0.layer == .processed })
    }

    func testCaptionNamesTheFrameRollAndWeight() {
        XCTAssertEqual(NegativeSheet.caption(frame: 12, roll: "Roll 04", bytes: 96_000_000), "FRAME 12 · ROLL 04 · 96 MB")
        XCTAssertEqual(NegativeSheet.caption(frame: 3, roll: "Roll 04", bytes: nil), "FRAME 03 · ROLL 04")    // sizes not read yet
    }
    func testTheRowUnderDevelopAgainListsTheFilmsThatHoldTheFrame() {
        var recipe = Recipe.neutral; recipe.film = .picking(.stock(id: "canyon-50"))
        let wide = NegativeSheet.holds(-3.5...2.5, recipe: recipe)
        XCTAssertTrue(wide.hasPrefix("Holds this frame: "), wide)
        XCTAssertTrue(wide.contains("Snap 640"), wide)            // the softest film holds it
        XCTAssertFalse(wide.contains("Canyon 50"), wide)          // the frame's own slide does not
        XCTAssertEqual(NegativeSheet.holds(-9...6, recipe: recipe), "No film holds this frame's whole range.")
        XCTAssertEqual(NegativeSheet.holds(-3.5...2.5, recipe: recipe, lost: 0.05), "No film holds this frame's whole range.")
    }

    func testDeleteQuestionCopy() throws {
        let p = try plate("Sensor RAW", NegativeSheet.plates(for: negative([.sensorRAW, .proRAW]), bytes: [:]))
        XCTAssertEqual(NegativeSheet.deleteTitle(p), "Delete the Sensor RAW?")
        XCTAssertEqual(NegativeSheet.deleteMessage, "This frame keeps its other layers. This can't be undone.")
    }

    func testShortNames() {
        XCTAssertEqual([Source.sensorRAW, .proRAW, .processed].map(NegativeSheet.name), ["Sensor RAW", "ProRAW 48 MP", "Camera photo"])
    }
}
