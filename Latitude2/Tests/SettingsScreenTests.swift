import XCTest
@testable import Latitude2

final class SettingsScreenTests: XCTestCase {
    func testTwoPanesWhenAFoldStandsBetweenLeftAndRightOrTheScreenIsWide() {
        XCTAssertFalse(SettingsScreen.twoPanes(fold: nil, width: 466))
        XCTAssertTrue(SettingsScreen.twoPanes(fold: nil, width: 951))      // the Duo lying flat reports no fold
        XCTAssertTrue(SettingsScreen.twoPanes(fold: CGRect(x: 470, y: 0, width: 11, height: 669), width: 951))
        XCTAssertFalse(SettingsScreen.twoPanes(fold: CGRect(x: 0, y: 470, width: 669, height: 11), width: 951))   // a fold across: no left and right
    }

    func testCategoriesInOrder() {
        XCTAssertEqual(SettingsCategory.allCases.map(\.title), ["Controls", "Saved with every frame", "Storage", "About"])
        XCTAssertEqual(SettingsCategory.allCases.map(\.subtitle),
                       ["HOW THE CAMERA FEELS IN YOUR HAND", "WHAT EACH SHOT KEEPS", "SPACE ON THIS PHONE", "LATITUDE 2"])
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
