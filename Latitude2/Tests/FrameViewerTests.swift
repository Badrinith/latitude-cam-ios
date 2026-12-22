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

    func testTheInfoPanelSaysOnlyWhatIsKnown() {
        var n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        XCTAssertEqual(FrameViewer.facts(nil, of: n, scene: nil).map(\.name), ["Film"])
        var m = CaptureMetadata(shotAt: Date(), exposureSeconds: 0.008, iso: 100, fNumber: 1.8, lensModel: "back camera", model: "iPhone Duo")
        m.numbers = ["ExposureBiasValue": -0.7, "Flash": 16]      // 16: the flash did not fire
        n.place = Place(latitude: -33.8568, longitude: 151.2153, at: Date())
        let facts = FrameViewer.facts(m, of: n, scene: nil)
        XCTAssertEqual(facts.map(\.name), ["Exposure", "Compensation", "Lens", "Camera", "Film", "Location"])
        XCTAssertEqual(facts[1].value, "-0.7 EV"); XCTAssertEqual(facts.last?.value, "33.85680° S, 151.21530° E")
    }

    func testTheFilesResolutionAndSize() throws {
        let url = try ProcessedHEIF.grey(119, in: FileManager.default.temporaryDirectory, properties: [kCGImagePropertyOrientation: 6])
        let src = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil)), p = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any])
        let w = try XCTUnwrap(p[kCGImagePropertyPixelWidth] as? Int), h = try XCTUnwrap(p[kCGImagePropertyPixelHeight] as? Int)
        let facts = FrameViewer.fileFacts(url)
        XCTAssertEqual(facts.map(\.name), ["Resolution", "File size"])
        XCTAssertTrue(facts[0].value.hasPrefix("\(h) × \(w), "), facts[0].value)       // on its side in the file, upright to look at
        XCTAssertTrue(facts[1].value.hasSuffix(", HEIC"), facts[1].value)
        XCTAssertTrue(FrameViewer.fileFacts(URL(filePath: "/nowhere.heic")).isEmpty)
    }

    func testTheFramesDetails() {
        XCTAssertEqual(FrameViewer.position(12, of: 24), "12 of 24")
        var film = Recipe.neutral.film
        film.stockID = "harvest-200"; film.strength = 0.8
        XCTAssertEqual(FrameViewer.filmBadge(film), "Harvest 200, 80%")
        XCTAssertEqual(FrameViewer.exposureLine(seconds: 1.0 / 125, fNumber: 1.78, iso: 400, kelvin: 5612), "1/125  ƒ1.8  ISO 400  5600 K")
        XCTAssertEqual(FrameViewer.exposureLine(seconds: 2, fNumber: nil, iso: nil, kelvin: nil), "2s")
        XCTAssertEqual(FrameViewer.exposureLine(seconds: nil, fNumber: nil, iso: nil, kelvin: nil), "")
        let date = Date(timeIntervalSince1970: 1_796_323_320)     // 3 Dec 2026, 18:42 UTC
        XCTAssertEqual(FrameViewer.dateLine(date, locale: Locale(identifier: "en_GB"), timeZone: TimeZone(identifier: "UTC")!), "3 Dec 2026, 18:42")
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
        XCTAssertEqual(grey.text, "Scene 0 stops, Neutral 200 holds \(bracket)")
        XCTAssertEqual(grey.verdict, "Fits")
        let wide = reading([28: 0.5, 55: 0.5])                                        // −1 to +5.75 stops
        let fit = Fit(scene: try! XCTUnwrap(wide.span()), film: l)
        XCTAssertEqual(FrameViewer.band(reading: wide, film: recipe).verdict, "\(Int(fit.over.rounded())) stops over")
        XCTAssertEqual(FrameViewer.band(reading: reading([32: 1], lost: 0.02), film: recipe).verdict, "Lost 2.0%")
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
