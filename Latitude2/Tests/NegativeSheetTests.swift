import XCTest
import LatitudeKit
@testable import Latitude2

@MainActor final class NegativeSheetTests: XCTestCase {
    private func negative(_ layers: Set<Layer>) -> Negative {
        Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: layers, processed: layers.isDisjoint(with: [.sensorRAW, .proRAW]), photosAssetID: nil)
    }
    private func plate(_ title: String, _ plates: [NegativeSheet.Plate]) throws -> NegativeSheet.Plate {
        try XCTUnwrap(plates.first { $0.title.hasPrefix(title) }, title)
    }

    func testPlatesForASensorRAWFrame() throws {
        let plates = NegativeSheet.plates(for: negative([.sensorRAW]), bytes: [.sensorRAW: 25_000_000])
        XCTAssertEqual(plates.map(\.title), ["Recipe · the look, as text", "HDR gain map", "Depth",
                                             "ProRAW 48 MP · merged by Apple", "Sensor RAW 12 MP · untouched"])
        XCTAssertNil(plates[0].layer); XCTAssertTrue(plates[0].present); XCTAssertFalse(plates[0].canSwitchOff)
        let raw = plates[4]
        XCTAssertTrue(raw.present); XCTAssertFalse(raw.canSwitchOff)
        XCTAssertEqual(raw.note, "A frame keeps at least one layer."); XCTAssertEqual(raw.bytes, 25_000_000)
        XCTAssertFalse(plates[3].present); XCTAssertEqual(plates[3].note, "Not recorded for this frame.")
        for p in plates[1...2] { XCTAssertFalse(p.present); XCTAssertEqual(p.note, "Latitude doesn't record this yet.") }
    }

    func testBothRAWsCanEachBeSwitchedOff() throws {
        let plates = NegativeSheet.plates(for: negative([.sensorRAW, .proRAW]), bytes: [:])
        XCTAssertTrue(try plate("ProRAW", plates).canSwitchOff)
        XCTAssertTrue(try plate("Sensor RAW", plates).canSwitchOff)
        XCTAssertNil(try plate("Sensor RAW", plates).note)
    }

    func testAProcessedFrameShowsTheCameraPhotoPlate() throws {
        let plates = NegativeSheet.plates(for: negative([.processed]), bytes: [:])
        let photo = try plate("Camera photo · processed by Apple", plates)
        XCTAssertTrue(photo.present); XCTAssertFalse(photo.canSwitchOff)
        XCTAssertFalse(NegativeSheet.plates(for: negative([.sensorRAW]), bytes: [:]).contains { $0.layer == .processed })
    }

    func testSummaryCopy() {
        XCTAssertEqual(NegativeSheet.summary(layers: 2, bytes: 90_000_000), "2 layers · about 90 MB")
    }

    func testDeleteQuestionCopy() throws {
        let p = try plate("Sensor RAW", NegativeSheet.plates(for: negative([.sensorRAW, .proRAW]), bytes: [:]))
        XCTAssertEqual(NegativeSheet.deleteTitle(p), "Delete the Sensor RAW 12 MP · untouched?")
        XCTAssertEqual(NegativeSheet.deleteMessage, "This frame keeps its other layers. This can't be undone.")
    }

    func testShortNames() {
        XCTAssertEqual([Source.sensorRAW, .proRAW, .processed].map(NegativeSheet.name), ["Sensor RAW", "ProRAW", "Camera photo"])
    }
}
