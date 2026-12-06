import XCTest
import LatitudeKit
import SwiftUI
@testable import Latitude2

final class GalleryScreenTests: XCTestCase {
    func testThreeFramesAcrossOnAPhoneSixOnTheOpenDuo() {
        XCTAssertEqual(GalleryScreen.columns(width: 390), 3)
        XCTAssertEqual(GalleryScreen.columns(width: 599), 3)
        XCTAssertEqual(GalleryScreen.rollColumns(width: 390), 2)
        XCTAssertEqual(GalleryScreen.rollColumns(width: 951), 4)
        XCTAssertEqual(GalleryScreen.rollColumns(width: 390, large: true), 1)
        XCTAssertEqual(GalleryScreen.columns(width: 600), 6)
        XCTAssertEqual(GalleryScreen.columns(width: 951), 6)
    }

    func testLongEdgeIsPixelsRoundedUpTo64() {
        XCTAssertEqual(GalleryStyle.longEdge(points: 115, scale: 3), 384)    // 345 px
        XCTAssertEqual(GalleryStyle.longEdge(points: 128, scale: 2), 256)    // exact
        XCTAssertEqual(GalleryStyle.longEdge(points: 0, scale: 3), 0)        // not laid out yet
    }

    func testTheFilmQuestionNamesTheFramesAndTheStock() {
        let gold = FilmStock.stock(id: "harvest-200")
        XCTAssertEqual(RollView.filmQuestion(frames: 12, stock: gold), "Change all 12 frames to Harvest 200? Your other edits stay.")
        XCTAssertEqual(RollView.filmQuestion(frames: 1, stock: gold), "Change all 1 frame to Harvest 200? Your other edits stay.")
    }
    @MainActor func testTheUpdateNoticeCountsThePhotos() {
        XCTAssertEqual(RollView.updatingNotice(photos: 36), "Updating 36 photos in Photos.")
        XCTAssertEqual(RollView.updatingNotice(photos: 1), "Updating 1 photo in Photos.")
    }

    func testAFrameLostHighlightsFromHalfAPercentClipped() {
        var n = Negative(id: UUID(), rollID: UUID(), shotAt: .now, recipe: .neutral, layers: [.sensorRAW], processed: false, photosAssetID: nil)
        XCTAssertFalse(RollView.lostHighlights(n))          // not measured
        n.lost = 0.004
        XCTAssertFalse(RollView.lostHighlights(n))
        n.lost = 0.005
        XCTAssertTrue(RollView.lostHighlights(n))
    }

    func testAFrameOpensWithItsRollUnderIt() {
        let roll = UUID(), frame = UUID()
        XCTAssertEqual(GalleryScreen.path(to: nil), [])
        XCTAssertEqual(GalleryScreen.path(to: .frame(roll: roll, frame: frame)), [.roll(roll), .frame(roll: roll, frame: frame)])
        XCTAssertEqual(GalleryScreen.path(to: .roll(roll)), [.roll(roll)])
    }

    func testRollsCaptionCountsRollsAndSpace() {
        XCTAssertEqual(RollsList.caption(rolls: 4, bytes: 1_200_000_000), "4 ROLLS · 1.2 GB")
        XCTAssertEqual(RollsList.caption(rolls: 1, bytes: 0), "1 ROLL · ZERO KB")
    }

    @MainActor func testBadgesAndEmptyStateDraw() {
        // Section 10: the four badge kinds and the empty state lay out without trouble.
        for kind in [Badge.Kind.plain, .lit, .outline, .clip] {
            let host = UIHostingController(rootView: Badge(text: "Frame 12", kind: kind, clipDot: kind == .outline))
            XCTAssertGreaterThan(host.sizeThatFits(in: CGSize(width: 300, height: 100)).width, 40)
        }
        let empty = UIHostingController(rootView: EmptyState(symbol: "film", title: "No rolls yet", message: "Take a picture.", action: "Open camera") {})
        XCTAssertGreaterThan(empty.sizeThatFits(in: CGSize(width: 390, height: 800)).height, 100)
    }

    func testSelectionCountsOnlyFramesStillInTheRoll() {
        let a = Negative(id: UUID(), rollID: UUID(), shotAt: .now, recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        let b = Negative(id: UUID(), rollID: a.rollID, shotAt: .now, recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        XCTAssertEqual(RollView.chosen([a, b], selected: [b.id, UUID()]).map(\.number), [2])
        XCTAssertEqual(RollView.chosen([a, b], selected: [b.id, UUID()]).map(\.negative.id), [b.id])
    }
}
