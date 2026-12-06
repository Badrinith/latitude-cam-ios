import XCTest
import SwiftUI
import LatitudeKit
@testable import Latitude2

final class CameraScreenTests: XCTestCase {
    func testTheMatchSharesTheLostLine() {
        XCTAssertEqual(ScreenText.readingLine(lost: 0.137, match: 1.234), "14% LOST · ΔE 1.2")
        XCTAssertEqual(ScreenText.readingLine(lost: 0, match: 0), "ΔE 0.0")
        XCTAssertEqual(ScreenText.readingLine(lost: 0, match: nil), "NOTHING LOST")
        XCTAssertEqual(ScreenText.readingLine(lost: 0.137, match: nil), "14% LOST")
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
        XCTAssertEqual(ScreenText.status(.refused), "Latitude can't use the camera. Allow it in Settings.")
        XCTAssertEqual(ScreenText.status(.noCamera), "This device has no camera Latitude can use.")
        XCTAssertEqual(ScreenText.status(.paused(reason: "A call is using the camera")), "A call is using the camera")
        XCTAssertEqual(ScreenText.status(.failed("The camera could not be restarted.")), "The camera could not be restarted.")
    }
    func testEveryZoneHasAColourAndLostIsRed() {
        for z in [MeterZone.crushed, .deepShadow, .shadow, .midGrey, .light, .oneOver, .nearLimit, .lost] { _ = z.colour }
        XCTAssertNotEqual(MeterZone.lost.colour, MeterZone.midGrey.colour)
    }
    func testThePillSaysFilmFrameSizeAndSaving() {
        let roll = Roll(stockID: "neutral-200", startedAt: Date())
        XCTAssertEqual(ScreenText.pill(roll: roll, frame: 7, size: .sensor12, developing: 0, live: true), "NEUTRAL 200\n07 · RAW 12")
        XCTAssertEqual(ScreenText.pill(roll: roll, frame: 7, size: .proRAW48, developing: 0, live: true), "NEUTRAL 200\n07 · RAW 48")
        XCTAssertEqual(ScreenText.pill(roll: roll, frame: 7, size: nil, developing: 0, live: true), "NEUTRAL 200\n07 · PROCESSED")
        XCTAssertEqual(ScreenText.pill(roll: roll, frame: 7, size: .proRAW48, developing: 2, live: true), "NEUTRAL 200\n07 · SAVING 2")
        XCTAssertEqual(ScreenText.pill(roll: nil, frame: 0, size: .sensor12, developing: 0, live: false), "NEUTRAL 200")
        XCTAssertEqual(ScreenText.pill(roll: Roll(stockID: "neutral-200", startedAt: Date(), length: 36), frame: 7, size: .sensor12, developing: 0, live: true),
                       "NEUTRAL 200\n07/36 · RAW 12")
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
        XCTAssertEqual(ScreenText.pill(roll: nil, notice: "STORAGE FULL"), "NEUTRAL 200\nSTORAGE FULL")
        XCTAssertLessThanOrEqual(ScreenText.needsProRAW.count, 14)
    }
    @MainActor func testTheCameraAsksBeforeEndingARollAndNotOnAnEmptyOne() {
        let gold = FilmStock.stock(id: "gold-200")
        XCTAssertNil(FilmSheet.cameraQuestion(gold, frame: 0))
        XCTAssertEqual(FilmSheet.cameraQuestion(gold, frame: 3), "Start a new roll on Gold 200? This roll keeps its film.")
        XCTAssertEqual(ScreenText.filmNotLoaded, "The film could not be loaded.")
    }

    func testTheReadingScalesToAX3AndWrapsThere() {
        let normal = ReadingType(.large), xxl = ReadingType(.xxxLarge), ax3 = ReadingType(.accessibility3), ax5 = ReadingType(.accessibility5)
        XCTAssertEqual(normal.height, 64); XCTAssertEqual(normal.rows, 1)
        XCTAssertGreaterThan(xxl.label, normal.label); XCTAssertEqual(xxl.rows, 1)
        XCTAssertEqual(ax3.rows, 2); XCTAssertGreaterThan(ax3.height, xxl.height)
        XCTAssertLessThanOrEqual(ax3.figure, 52)
        XCTAssertEqual(ax5.height, ax3.height)   // it stops growing at AX3
        let tall = CameraLayout.resolve(size: CGSize(width: 440, height: 956), safe: Insets(top: 62, left: 0, bottom: 34, right: 0),
                                        readingHeight: ax3.height)
        XCTAssertEqual(tall.reading.height, ax3.height)
        XCTAssertFalse(tall.reading.intersects(tall.meter))
    }
}
