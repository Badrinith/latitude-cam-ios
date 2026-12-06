import XCTest
@testable import Latitude2

final class ExportSheetTests: XCTestCase {
    func testButtonCopy() {
        XCTAssertEqual(ExportSheet.buttonTitle(photos: 1, state: .ready), "Export 1 photo")
        XCTAssertEqual(ExportSheet.buttonTitle(photos: 3, state: .ready), "Export 3 photos")
        XCTAssertEqual(ExportSheet.buttonTitle(photos: 3, state: .exporting(done: 2, of: 3)), "Exporting 2 of 3…")
    }
    func testOutOfRangeCopy() {
        XCTAssertEqual(ExportSheet.outOfRangeText(.ready), "Shown after export")
        XCTAssertEqual(ExportSheet.outOfRangeText(.finished(outOfRange: 0)), "None")
        XCTAssertEqual(ExportSheet.outOfRangeText(.finished(outOfRange: 0.023)), "2.3% fitted")
        XCTAssertEqual(ExportSheet.outOfRangeText(.finished(outOfRange: 0.0001)), "Under 0.1% fitted")
    }
    func testSizeCopy() {
        XCTAssertEqual(ExportSheet.sizeText(longEdge: 2048, megapixels: 12), "2048 px")
        XCTAssertEqual(ExportSheet.sizeText(longEdge: nil, megapixels: 12), "Full · 12 MP")
        XCTAssertEqual(ExportSheet.sizeText(longEdge: nil, megapixels: nil), "Full")
    }
    func testCaptionAndOutOfRangeBar() {
        XCTAssertEqual(ExportSheet.caption(roll: "Roll 04", numbers: [12]), "1 FRAME · ROLL 04 / 12")
        XCTAssertEqual(ExportSheet.caption(roll: "Roll 04", numbers: [1, 2, 3]), "3 FRAMES · ROLL 04")
        XCTAssertEqual(ExportSheet.outOfRangeFill(.ready), 0)
        XCTAssertEqual(ExportSheet.outOfRangeFill(.finished(outOfRange: 0.008)), 0.08, accuracy: 1e-9)
        XCTAssertEqual(ExportSheet.outOfRangeFill(.finished(outOfRange: 0.5)), 1)
    }
    func testSkippedCopy() {
        XCTAssertEqual(ExportSheet.skippedText([3, 5]), "Frames 03, 05 couldn't be developed and were left out.")
    }
}
