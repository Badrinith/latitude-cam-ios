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

    func testTheBandBadgeSaysHowTheSceneSatInTheFilm() {
        let recipe = Recipe.neutral, l = recipe.latitude, bracket = Int((l.upperBound - l.lowerBound).rounded())
        XCTAssertNil(FrameViewer.band(reading: nil, film: recipe).verdict)       // not read yet: the film and its strength
        XCTAssertEqual(FrameViewer.band(reading: nil, film: recipe).text, FrameViewer.filmBadge(recipe.film))
        func reading(_ bins: [Int: Float], lost: Double = 0) -> MeterReading {
            var b = [Float](repeating: 0, count: 56)
            for (i, v) in bins { b[i] = v }
            return MeterReading(bins: b, lost: lost, centre: nil)
        }
        let grey = FrameViewer.band(reading: reading([32: 1]), film: recipe)       // all at mid grey
        XCTAssertEqual(grey.text, "SCENE 0 ST IN NEUTRAL 200 [\(bracket)]")
        XCTAssertEqual(grey.verdict, "FITS")
        let wide = reading([28: 0.5, 55: 0.5])                                        // −1 to +5.75 stops
        let fit = Fit(scene: try! XCTUnwrap(wide.span()), film: l)
        XCTAssertEqual(FrameViewer.band(reading: wide, film: recipe).verdict, "\(max(1, Int(fit.over.rounded()))) ST OVER")
        XCTAssertEqual(FrameViewer.band(reading: reading([32: 1], lost: 0.02), film: recipe).verdict, "LOST 2.0%")
    }

    func testDeleteQuestionNamesTheFrameAndSaysWhenItIsGoneForGood() {
        XCTAssertEqual(FrameViewer.deleteTitle(frame: 7), "Delete Frame 07?")
        XCTAssertEqual(FrameViewer.deleteMessage(inPhotos: true), "Film-Prograph's copy of the RAW is removed. The photo in Apple Photos stays.")
        XCTAssertEqual(FrameViewer.deleteMessage(inPhotos: false), "This frame is not in Photos. Deleting it removes it for good.")
    }

    func testDeleteMessageForImportedFrames() {
        XCTAssertEqual(FrameViewer.deleteMessage(inPhotos: false, imported: true),
                       "Film-Prograph's copy is removed. The original stays in your Photos library.")
        XCTAssertEqual(FrameViewer.deleteMessage(inPhotos: true, imported: true),
                       "Film-Prograph's copy is removed. The photo in Apple Photos stays.")      // an imported JPEG or HEIC has no RAW
        XCTAssertEqual(FrameViewer.deleteMessage(inPhotos: false, imported: false), FrameViewer.deleteMessage(inPhotos: false))
    }
}
