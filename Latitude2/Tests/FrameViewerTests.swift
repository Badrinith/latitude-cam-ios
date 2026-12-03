import XCTest
@testable import Latitude2

final class FrameViewerTests: XCTestCase {
    func testClampKeepsTheIndexInsideTheRoll() {
        XCTAssertEqual(FrameViewer.clamp(5, count: 5), 4)     // the last frame went: show the one before
        XCTAssertEqual(FrameViewer.clamp(2, count: 5), 2)     // the next frame took its place
        XCTAssertNil(FrameViewer.clamp(0, count: 0))          // none left
        XCTAssertEqual(FrameViewer.clamp(-1, count: 3), 0)
    }

    func testDeleteQuestionNamesTheFrameAndSaysWhenItIsGoneForGood() {
        XCTAssertEqual(FrameViewer.deleteTitle(frame: 7), "Delete Frame 07?")
        XCTAssertEqual(FrameViewer.deleteMessage(inPhotos: true), "Latitude's copy of the RAW is removed. The photo in Apple Photos stays.")
        XCTAssertEqual(FrameViewer.deleteMessage(inPhotos: false), "This frame is not in Photos. Deleting it removes it for good.")
    }
}
