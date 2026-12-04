import XCTest
import LatitudeKit
@testable import Latitude2

final class GalleryScreenTests: XCTestCase {
    func testFourColumnsOnAPhoneSixOnTheOpenDuo() {
        XCTAssertEqual(GalleryScreen.columns(width: 390), 4)
        XCTAssertEqual(GalleryScreen.columns(width: 599), 4)
        XCTAssertEqual(GalleryScreen.columns(width: 600), 6)
        XCTAssertEqual(GalleryScreen.columns(width: 951), 6)
    }

    func testLongEdgeIsPixelsRoundedUpTo64() {
        XCTAssertEqual(GalleryStyle.longEdge(points: 115, scale: 3), 384)    // 345 px
        XCTAssertEqual(GalleryStyle.longEdge(points: 128, scale: 2), 256)    // exact
        XCTAssertEqual(GalleryStyle.longEdge(points: 0, scale: 3), 0)        // not laid out yet
    }

    func testTheFilmQuestionNamesTheFramesAndTheStock() {
        let gold = FilmStock.stock(id: "gold-200")
        XCTAssertEqual(RollView.filmQuestion(frames: 12, stock: gold), "Change all 12 frames to Gold 200? Your other edits stay.")
        XCTAssertEqual(RollView.filmQuestion(frames: 1, stock: gold), "Change all 1 frame to Gold 200? Your other edits stay.")
    }
    @MainActor func testTheUpdateNoticeCountsThePhotos() {
        XCTAssertEqual(RollView.updatingNotice(photos: 36), "Updating 36 photos in Photos.")
        XCTAssertEqual(RollView.updatingNotice(photos: 1), "Updating 1 photo in Photos.")
    }

    func testLostCopy() {
        XCTAssertEqual(RollView.lostCopy(frames: []), "None")
        XCTAssertEqual(RollView.lostCopy(frames: [3, 9]), "Frames 03 · 09")
    }
    func testStorageCopyForAnEmptyRoll() { XCTAssertEqual(RollView.storageCopy(bytes: 0), "Zero KB") }

    func testSelectionCountsOnlyFramesStillInTheRoll() {
        let a = Negative(id: UUID(), rollID: UUID(), shotAt: .now, recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        let b = Negative(id: UUID(), rollID: a.rollID, shotAt: .now, recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        XCTAssertEqual(RollView.chosen([a, b], selected: [b.id, UUID()]).map(\.number), [2])
        XCTAssertEqual(RollView.chosen([a, b], selected: [b.id, UUID()]).map(\.negative.id), [b.id])
    }
}
