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
    func testReadoutDragMapsToThirds() {
        XCTAssertEqual(ReadoutBias.thirds(forDrag: -24), 1)
        XCTAssertEqual(ReadoutBias.thirds(forDrag: -71), 2)
        XCTAssertEqual(ReadoutBias.thirds(forDrag: 30), -1)
        XCTAssertEqual(ReadoutBias.thirds(forDrag: 10), 0)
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
    func testTheTurningChipWritesTheValueAsTheReadoutDoes() {
        XCTAssertEqual(ScreenText.chip(KeyFace(name: "ISO", value: "800", mark: .none, isLit: true)), "ISO 800")
        XCTAssertEqual(ScreenText.chip(KeyFace(name: "SHUTTER", value: "1/125", mark: .none, isLit: true)), "1/125")
        XCTAssertEqual(ScreenText.chip(KeyFace(name: "WB", value: "5600K", mark: .none, isLit: true)), "5600 K")
        XCTAssertEqual(ScreenText.kelvin("—"), "—")
    }
    func testReadingWords() {
        XCTAssertEqual(ScreenText.reading(lost: 0), "nothing lost")
        XCTAssertEqual(ScreenText.reading(lost: 0.0004), "nothing lost")
        XCTAssertEqual(ScreenText.reading(lost: 0.137), "14% lost")
        XCTAssertEqual(ScreenText.reading(lost: 1), "100% lost")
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
    func testThePillSaysFilmFrameSizeAndSaving() {
        let roll = Roll(stockID: "neutral-200", startedAt: Date())
        XCTAssertEqual(ScreenText.pill(roll: roll, frame: 7, format: .raw, developing: 0, live: true), "Neutral 200 · Frame 07 · RAW")
        XCTAssertEqual(ScreenText.pill(roll: roll, frame: 7, format: .rawJPEG, developing: 0, live: true), "Neutral 200 · Frame 07 · RAW + JPEG")
        XCTAssertEqual(ScreenText.pill(roll: roll, frame: 7, format: .heif, developing: 0, live: true), "Neutral 200 · Frame 07 · HEIF")
        XCTAssertEqual(ScreenText.pill(roll: roll, frame: 7, format: .jpeg, developing: 0, live: true), "Neutral 200 · Frame 07 · JPEG")
        XCTAssertEqual(ScreenText.pill(roll: roll, frame: 7, format: .raw, developing: 2, live: true), "Neutral 200 · Frame 07 · SAVING 2")
        XCTAssertEqual(ScreenText.pill(roll: nil, frame: 0, format: .raw, developing: 0, live: false), "Neutral 200")
        XCTAssertEqual(ScreenText.pill(roll: Roll(stockID: "neutral-200", startedAt: Date(), length: 36), frame: 7, format: .raw, developing: 0, live: true),
                       "Neutral 200 · Frame 07/36 · RAW")
        // The small phone's pill: the film and the frame.
        XCTAssertEqual(ScreenText.pillShort(roll: roll, frame: 12, live: true), "Neutral 200 · 12")
        XCTAssertEqual(ScreenText.pillShort(roll: roll, frame: 12, live: false), "Neutral 200")
    }
    func testANoticeTakesTheSecondLineInAShortWordAndKeepsTheWholeSentenceForVoiceOver() {
        let label: (Int) -> String = { String(format: "%02d", $0) }
        let cases: [(CaptureResult, String)] = [
            (.saved(frame: 7), "SAVED · 07"),
            (.savedNotInPhotos(frame: 7, why: "Photos access is off."), "PHOTOS OFF"),
            (.savedNotInPhotos(frame: 7, why: "Photos could not take the photograph."), "NOT IN PHOTOS"),
            (.savedNotInPhotos(frame: 7, why: "The photograph could not be developed."), "NOT DEVELOPED"),
            (.notSaved("Storage is full."), "STORAGE FULL"),
            (.notSaved("The photograph could not be kept."), "NOT KEPT"),
            (.notSaved("The camera could not take the photograph."), "CAMERA FAILED"),
            (.notSaved("A call is using the camera."), "CAMERA BUSY"),
            (.notSaved("The camera is not ready."), "CAMERA BUSY"),
        ]
        for (result, word) in cases {
            let notice = ControlsModel.notice(for: result, frameLabel: label)
            XCTAssertEqual(notice.word, word); XCTAssertLessThanOrEqual(notice.word.count, 14)
        }
        XCTAssertEqual(ControlsModel.notice(for: .notSaved("Storage is full."), frameLabel: label).sentence, "Not saved. Storage is full.")
        XCTAssertEqual(ScreenText.pill(roll: nil, notice: "STORAGE FULL"), "Neutral 200 · STORAGE FULL")
        XCTAssertLessThanOrEqual(ScreenText.needsProRAW.count, 14)
    }
    @MainActor func testTheCameraAsksBeforeEndingARollAndNotOnAnEmptyOne() {
        let gold = FilmStock.stock(id: "harvest-200")
        XCTAssertNil(FilmSheet.cameraQuestion(gold, frame: 0))
        XCTAssertEqual(FilmSheet.cameraQuestion(gold, frame: 3), "Start a new roll on Harvest 200? This roll keeps its film.")
        XCTAssertEqual(ScreenText.filmNotLoaded, "The film could not be loaded.")
    }

    func testTheReadoutScalesToAX3AndWrapsThere() {
        let normal = ReadingType(.large), xxl = ReadingType(.xxxLarge), ax3 = ReadingType(.accessibility3), ax5 = ReadingType(.accessibility5)
        XCTAssertEqual(normal.size, 13); XCTAssertEqual(normal.height, 30); XCTAssertEqual(normal.rows, 1)
        XCTAssertGreaterThan(xxl.size, normal.size); XCTAssertEqual(xxl.rows, 1)
        XCTAssertEqual(ax3.rows, 2); XCTAssertEqual(ax3.size, 22); XCTAssertGreaterThan(ax3.height, xxl.height)
        XCTAssertEqual(ax5.height, ax3.height)   // it stops growing at AX3
        let tall = CameraLayout.resolve(size: CGSize(width: 440, height: 956), safe: Insets(top: 62, left: 0, bottom: 34, right: 0),
                                        readingHeight: ax3.height)
        XCTAssertEqual(tall.reading.height, ax3.height)
        XCTAssertFalse(tall.reading.intersects(tall.meter))
        XCTAssertLessThanOrEqual(tall.reading.maxY, tall.frame.maxY - 8)        // still on the picture's foot
        XCTAssertLessThanOrEqual(tall.callout.maxY, tall.reading.minY)          // the toast rides above it
    }
}
