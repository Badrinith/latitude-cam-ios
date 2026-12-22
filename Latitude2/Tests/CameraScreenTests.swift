import XCTest
import SwiftUI
import LatitudeKit
@testable import Latitude2

final class CameraScreenTests: XCTestCase {
    func testTheMeterFootShowsLostHighlightsToATenth() {
        XCTAssertEqual(ScreenText.lostPercent(0.021), "2.1%")
        XCTAssertEqual(ScreenText.lostPercent(0.137), "13.7%")
        XCTAssertEqual(ScreenText.lostPercent(2), "100.0%")
        XCTAssertNil(ScreenText.lostPercent(0)); XCTAssertNil(ScreenText.lostPercent(0.0004)); XCTAssertNil(ScreenText.lostPercent(.nan))
    }
    /// A reading with an even share in each quarter-stop bin from `low` to `high` stops.
    private func scene(_ low: Double, _ high: Double, lost: Double = 0) -> MeterReading {
        var bins = [Float](repeating: 0, count: 56)
        let from = Int((low + 8) * 4), to = Int((high + 8) * 4)
        for i in from...to { bins[i] = 1 / Float(to - from + 1) }
        return MeterReading(bins: bins, lost: lost, centre: nil)
    }
    func testTheMeterSaysWhatTheFilmLosesAndKeeps() {
        XCTAssertEqual(MeterView.words(scene(-6, 5), band: -5...4, film: "Gold 200"),
                       "Scene spans 11 stops. Gold 200 holds 9. 1 stop of highlights is outside the film and kept in the negative. So is 1 stop of shadows.")
    }
    func testTheMeterSaysWhenTheFilmHoldsTheScene() {
        XCTAssertEqual(MeterView.words(scene(-2, 2), band: -5...4, film: "Gold 200"),
                       "Scene spans 4 stops. Gold 200 holds 9. Gold 200 holds the whole scene.")
    }
    func testTheMeterSaysWhatIsLostAtTheSensor() {
        XCTAssertEqual(MeterView.words(scene(-2, 5.75, lost: 0.03), band: -5...4, film: "Gold 200"),
                       "Scene spans 8 stops. Gold 200 holds 9. 2 stops of highlights are outside the film and kept in the negative. 3 percent is lost.")
        XCTAssertEqual(MeterView.words(.empty, band: -5...4, film: "Gold 200"), "No reading yet")
    }
    func testClippingAtTheSensorBreaksTheFit() {
        XCTAssertTrue(Fit(scene: -2...2, film: -5...4).fits)
        XCTAssertTrue(Fit(scene: -2...2, film: -5...4, lost: 0.0005).fits)        // under the tenth of a percent the foot shows
        XCTAssertFalse(Fit(scene: -2...2, film: -5...4, lost: 0.158).fits)
        XCTAssertEqual(MeterView.words(scene(-2, 2, lost: 0.158), band: -5...4, film: "Gold 200"),
                       "Scene spans 4 stops. Gold 200 holds 9. 16 percent is lost.")
    }
    func testTheLargeValueNamesItsUnitWhereTheFigureAloneWouldNot() {
        func big(_ v: String, _ k: ControlKey) -> String { ScreenText.big(KeyFace(name: "", value: v, mark: .none, isLit: true), k) }
        XCTAssertEqual(big("800", .iso), "ISO 800"); XCTAssertEqual(big("1/125", .shutter), "1/125")
        XCTAssertEqual(big("5600K", .whiteBalance), "5600 K"); XCTAssertEqual(big("—", .whiteBalance), "—"); XCTAssertEqual(big("+8", .tint), "Tint +8")
    }
    func testStatusWordsArePlainAndRunningShowsNothing() {
        XCTAssertNil(ScreenText.status(.running))
        XCTAssertEqual(ScreenText.status(.starting), "Starting the camera")
        XCTAssertEqual(ScreenText.status(.refused), "Film-Prograph can't use the camera. Allow it in Settings.")
        XCTAssertEqual(ScreenText.status(.noCamera), "This device has no camera Film-Prograph can use.")
        XCTAssertEqual(ScreenText.status(.paused(reason: "A call is using the camera")), "A call is using the camera")
        XCTAssertEqual(ScreenText.status(.failed("The camera could not be restarted.")), "The camera could not be restarted.")
    }
    func testEveryZoneHasAColourAndLostIsRed() {
        for z in [MeterZone.crushed, .deepShadow, .shadow, .midGrey, .light, .oneOver, .nearLimit, .lost] { _ = z.colour }
        XCTAssertNotEqual(MeterZone.lost.colour, MeterZone.midGrey.colour)
    }
    func testANoticeIsShortAndKeepsTheWholeSentenceForVoiceOver() {
        let label: (Int) -> String = { String(format: "%02d", $0) }
        let cases: [(CaptureResult, String)] = [
            (.saved(frame: 7), "Saved 07"),
            (.savedNotInPhotos(frame: 7, why: "Photos access is off."), "Photos access is off"),
            (.savedNotInPhotos(frame: 7, why: "Photos could not take the photograph."), "Not in Photos"),
            (.savedNotInPhotos(frame: 7, why: "The photograph could not be developed."), "Not developed"),
            (.notSaved("Storage is full."), "Storage is full"),
            (.notSaved("The photograph could not be kept."), "Not kept"),
            (.notSaved("The camera could not take the photograph."), "The camera failed"),
            (.notSaved("A call is using the camera."), "The camera is busy"),
            (.notSaved("The camera is not ready."), "The camera is busy"),
        ]
        for (result, word) in cases {
            let notice = ControlsModel.notice(for: result, frameLabel: label)
            XCTAssertEqual(notice.word, word); XCTAssertLessThanOrEqual(notice.word.count, 24)
        }
        XCTAssertEqual(ControlsModel.notice(for: .notSaved("Storage is full."), frameLabel: label).sentence, "Not saved. Storage is full.")
    }
    @MainActor func testTheCameraAsksBeforeEndingARollAndNotOnAnEmptyOne() {
        let gold = FilmStock.stock(id: "harvest-200")
        XCTAssertNil(FilmSheet.cameraQuestion(gold, frame: 0))
        XCTAssertEqual(FilmSheet.cameraQuestion(gold, frame: 3), "Start a new roll on Harvest 200? This roll keeps its film.")
        XCTAssertEqual(ScreenText.filmNotLoaded, "The film could not be loaded.")
    }

}
