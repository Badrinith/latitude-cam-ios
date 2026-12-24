import XCTest
import LatitudeKit
@testable import Latitude2

final class FrameViewerTests: XCTestCase {
    func testASwipeLeftGoesToTheCameraAndOneRightOnlyFromTheFirstPage() {
        XCTAssertTrue(ToCamera.starts(CGPoint(x: -900, y: 200), from: 300, first: false))
        XCTAssertFalse(ToCamera.starts(CGPoint(x: -300, y: 900), from: 300, first: true))     // the page scrolls
        XCTAssertFalse(ToCamera.starts(CGPoint(x: 900, y: 0), from: 300, first: false))       // the photo before
        XCTAssertTrue(ToCamera.starts(CGPoint(x: 900, y: 0), from: 300, first: true))
        XCTAssertFalse(ToCamera.starts(CGPoint(x: 900, y: 0), from: 5, first: true))          // the system's own, from the edge
    }
    func testASwipeUpBringsTheInfoAndOneDownPutsItAwayButNeverASidewaysOne() {
        XCTAssertTrue(UprightPan.starts(CGPoint(x: 100, y: -900), isTold: false))
        XCTAssertFalse(UprightPan.starts(CGPoint(x: 100, y: 900), isTold: false))      // down with no info out goes back a page
        XCTAssertTrue(UprightPan.starts(CGPoint(x: 100, y: 900), isTold: true))
        XCTAssertFalse(UprightPan.starts(CGPoint(x: -900, y: -300), isTold: false))    // the next photo
    }
    func testClampKeepsTheIndexInsideTheRoll() {
        XCTAssertEqual(FrameViewer.clamp(5, count: 5), 4)     // the last frame went: show the one before
        XCTAssertEqual(FrameViewer.clamp(2, count: 5), 2)     // the next frame took its place
        XCTAssertNil(FrameViewer.clamp(0, count: 0))          // none left
        XCTAssertEqual(FrameViewer.clamp(-1, count: 3), 0)
    }

    func testTheInfoCardSaysOnlyWhatIsKnown() {
        var n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        XCTAssertTrue(InfoCard.windows(nil, of: n).isEmpty); XCTAssertTrue(InfoCard.facts(nil, of: n, reading: nil, file: nil).isEmpty)
        var m = CaptureMetadata(shotAt: Date(), exposureSeconds: 0.008, iso: 100, fNumber: 1.78, lensModel: "iPhone Duo back dual wide camera 5.96mm f/1.6", model: "iPhone Duo")
        m.numbers = ["ExposureBiasValue": -0.7, "Flash": 16]      // 16: the flash did not fire
        n.place = Place(latitude: -33.8568, longitude: 151.2153, at: Date())
        XCTAssertEqual(InfoCard.windows(m, of: n).map(\.value), ["1/125", "ƒ1.8", "100", "-0.7"])
        let facts = InfoCard.facts(m, of: n, reading: nil, file: nil)
        XCTAssertEqual(facts.map(\.value), ["iPhone Duo", "33.85680° S"]); XCTAssertEqual(facts.map(\.note), ["Back dual wide camera", "151.21530° E"])
        m.exposureSeconds = 2; m.numbers["Flash"] = 1
        XCTAssertEqual(InfoCard.windows(m, of: n).first?.value, "2s"); XCTAssertEqual(InfoCard.facts(m, of: n, reading: nil, file: nil)[0].note, "Back dual wide camera, Flash fired")
        XCTAssertEqual(InfoCard.lensName("EF24-70mm f/2.8L", model: "Canon EOS R5"), "EF24-70mm f/2.8L")
    }

    func testTheFilesResolutionAndSize() throws {
        let url = try ProcessedHEIF.grey(119, in: FileManager.default.temporaryDirectory, properties: [kCGImagePropertyOrientation: 6])
        let src = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil)), p = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any])
        let w = try XCTUnwrap(p[kCGImagePropertyPixelWidth] as? Int), h = try XCTUnwrap(p[kCGImagePropertyPixelHeight] as? Int)
        let file = try XCTUnwrap(InfoCard.file(url))
        XCTAssertEqual(file.value, "\(h) × \(w)")       // on its side in the file, upright to look at
        XCTAssertTrue(file.note.hasSuffix(" HEIC"), file.note)
        XCTAssertNil(InfoCard.file(URL(filePath: "/nowhere.heic")))
    }

    func testTheFramesDetails() {
        XCTAssertEqual(FrameViewer.position(12, of: 24), "12 of 24")
        var film = Recipe.neutral.film
        film.stockID = "harvest-200"; film.strength = 0.8
        XCTAssertEqual(FrameViewer.filmBadge(film), "Harvest 200, 80%")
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
        XCTAssertEqual(FrameViewer.deleteMessage(), "This frame is not in Photos. Deleting it removes it for good.")
        XCTAssertEqual(FrameViewer.deleteMessage(imported: true), "Film-Prograph's copy is removed. The original stays in your Photos library.")
        XCTAssertEqual(FrameViewer.deleteMessage(photosOff: true, imported: true), "Photos access is off, so the copy there stays. The negative here is removed for good.")
    }
}
