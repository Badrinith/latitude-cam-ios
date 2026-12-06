import XCTest
import LatitudeKit
@testable import Latitude2

final class FrameViewerTests: XCTestCase {
    func testClampKeepsTheIndexInsideTheRoll() {
        XCTAssertEqual(FrameViewer.clamp(5, count: 5), 4)     // the last frame went: show the one before
        XCTAssertEqual(FrameViewer.clamp(2, count: 5), 2)     // the next frame took its place
        XCTAssertNil(FrameViewer.clamp(0, count: 0))          // none left
        XCTAssertEqual(FrameViewer.clamp(-1, count: 3), 0)
    }

    func testTheFramesDetails() {
        XCTAssertEqual(FrameViewer.position(12, of: 24), "12 OF 24")
        var film = Recipe.neutral.film
        film.stockID = "harvest-200"; film.strength = 0.8
        XCTAssertEqual(FrameViewer.filmBadge(film), "HARVEST 200 · 80%")
        XCTAssertEqual(FrameViewer.exposureLine(seconds: 1.0 / 125, fNumber: 1.78, iso: 400, kelvin: 5612), "1/125 · ƒ1.8 · ISO 400 · 5600 K")
        XCTAssertEqual(FrameViewer.exposureLine(seconds: 2, fNumber: nil, iso: nil, kelvin: nil), "2s")
        XCTAssertEqual(FrameViewer.exposureLine(seconds: nil, fNumber: nil, iso: nil, kelvin: nil), "")
        let date = Date(timeIntervalSince1970: 1_796_323_320)     // 3 Dec 2026, 18:42 UTC
        XCTAssertEqual(FrameViewer.dateLine(date, locale: Locale(identifier: "en_GB"), timeZone: TimeZone(identifier: "UTC")!), "3 DEC 2026 · 18:42")
    }

    func testDeleteQuestionNamesTheFrameAndSaysWhenItIsGoneForGood() {
        XCTAssertEqual(FrameViewer.deleteTitle(frame: 7), "Delete Frame 07?")
        XCTAssertEqual(FrameViewer.deleteMessage(inPhotos: true), "Film-Prograph's copy of the RAW is removed. The photo in Apple Photos stays.")
        XCTAssertEqual(FrameViewer.deleteMessage(inPhotos: false), "This frame is not in Photos. Deleting it removes it for good.")
    }
}
