import XCTest
import LatitudeKit
@testable import Latitude2

final class SettingsScreenTests: XCTestCase {
    func testTwoPanesWhenAFoldStandsBetweenLeftAndRightOrTheScreenIsWide() {
        XCTAssertFalse(Panes.twoPanes(fold: nil, width: 466))
        XCTAssertFalse(Panes.twoPanes(fold: nil, width: 440))      // the 18 Pro Max, upright
        XCTAssertTrue(Panes.twoPanes(fold: nil, width: 951))      // the Duo lying flat reports no fold
        XCTAssertTrue(Panes.twoPanes(fold: CGRect(x: 470, y: 0, width: 11, height: 669), width: 951))
        XCTAssertFalse(Panes.twoPanes(fold: CGRect(x: 0, y: 470, width: 669, height: 11), width: 951))   // a fold across: no left and right
    }

    /// Menus, settings and sheets go right of the fold on the open Duo, right of the middle with no fold reported, nowhere on a phone.
    func testTheRightPaneStartsPastTheFold() {
        XCTAssertEqual(Panes.rightPane(fold: CGRect(x: 470, y: 0, width: 11, height: 669), width: 951), 481)
        XCTAssertEqual(Panes.rightPane(fold: nil, width: 951), 475.5)
        XCTAssertNil(Panes.rightPane(fold: nil, width: 466))
        XCTAssertNil(Panes.rightPane(fold: nil, width: 440))
        XCTAssertNil(Panes.rightPane(fold: CGRect(x: 0, y: 470, width: 669, height: 11), width: 951))
    }

    func testCategoriesInOrderAndGroupedAsTheMockup() {
        XCTAssertEqual(SettingsCategory.allCases.map(\.title), ["Controls", "Saved layers", "Haptics and sound", "Storage", "About"])
        XCTAssertEqual(SettingsCategory.groups, [[.controls, .saved], [.haptics, .storage], [.about]])
        XCTAssertEqual(SettingsCategory.groups.flatMap { $0 }, SettingsCategory.allCases)    // every category is in a plate, once
    }

    func testEachRowSaysWhatItIsSetTo() {
        func value(_ c: SettingsCategory, hand: Hand = .right, kept: String = "RAW · 12 MP", clicks: Bool = true, bytes: Int64? = nil) -> String {
            SettingsScreen.value(c, hand: hand, kept: kept, clicks: clicks, bytes: bytes, version: "2.0 (114)")
        }
        XCTAssertEqual(value(.controls), "Dial right")
        XCTAssertEqual(value(.controls, hand: .left), "Dial left")
        XCTAssertEqual(value(.saved), "RAW · 12 MP")
        XCTAssertEqual(value(.saved, kept: "RAW + JPEG · 48 MP"), "RAW + JPEG · 48 MP")
        XCTAssertEqual(value(.haptics), "Clicks on")
        XCTAssertEqual(value(.haptics, clicks: false), "Clicks off")
        XCTAssertEqual(value(.storage), "")                         // not loaded yet
        XCTAssertEqual(value(.storage, bytes: 1_200_000_000), "1.2 GB")
        XCTAssertEqual(value(.about), "2.0 (114)")
    }

    func testSavedSummarySaysWhatIsReallyKept() {
        let pro = StillAbilities(sensorRAW: true, proRAW: true, fullMegapixels: 48)
        XCTAssertEqual(SettingsScreen.kept(.raw, .twelve, abilities: pro), "RAW · 12 MP")
        XCTAssertEqual(SettingsScreen.kept(.rawJPEG, .full, abilities: pro), "RAW + JPEG · 48 MP")
        XCTAssertEqual(SettingsScreen.kept(.jpeg, .full, abilities: pro), "JPEG · 48 MP")
        let front = StillAbilities(sensorRAW: false, proRAW: false, fullMegapixels: 12)
        XCTAssertEqual(SettingsScreen.kept(.raw, .full, abilities: front), "HEIF · 12 MP")
        XCTAssertEqual(SettingsScreen.kept(.rawJPEG, .twelve, abilities: front), "JPEG · 12 MP")
    }

    func testDeleteQuestionNamesTheRollAndItsFrames() {
        XCTAssertEqual(SettingsScreen.deleteTitle("Roll 14"), "Delete the RAWs of Roll 14?")
        XCTAssertEqual(SettingsScreen.deleteMessage(frames: 12, notInPhotos: 0), "Its 12 frames leave Latitude. The photos in Apple Photos stay.")
        XCTAssertEqual(SettingsScreen.deleteMessage(frames: 1, notInPhotos: 0), "Its 1 frame leaves Latitude. The photos in Apple Photos stay.")
    }

    func testDeleteQuestionSaysWhichFramesAreGoneForGood() {
        XCTAssertEqual(SettingsScreen.deleteMessage(frames: 12, notInPhotos: 3),
                       "Its 12 frames leave Latitude. 3 of them are not in Photos and will be gone for good. The others stay in Apple Photos.")
        XCTAssertEqual(SettingsScreen.deleteMessage(frames: 12, notInPhotos: 1),
                       "Its 12 frames leave Latitude. 1 of them is not in Photos and will be gone for good. The others stay in Apple Photos.")
        XCTAssertEqual(SettingsScreen.deleteMessage(frames: 12, notInPhotos: 12),
                       "Its 12 frames leave Latitude. None of them are in Photos, so they will be gone for good.")
        XCTAssertEqual(SettingsScreen.deleteMessage(frames: 1, notInPhotos: 1), "Its 1 frame leaves Latitude. It is not in Photos, so it will be gone for good.")
    }
}
