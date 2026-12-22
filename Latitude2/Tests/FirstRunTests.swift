import SwiftUI
import AVFoundation
import LatitudeKit
import XCTest
@testable import Latitude2

final class FirstRunTests: XCTestCase {
    /// Shown until done, whatever the camera: Settings replays it by clearing the flag.
    func testShowsUntilDone() {
        XCTAssertTrue(FirstRunScreen.shouldShow(done: false))
        XCTAssertFalse(FirstRunScreen.shouldShow(done: true))
    }

    func testPagesRunInOrderEndingOnTheCameraWhereItIsAsked() {
        typealias Page = FirstRunScreen.Page
        XCTAssertEqual(FirstRunScreen.pages(duo: true, askCamera: true), [.films, .pro, .shutter, .gallery, .lenses, .duo, .camera])
        XCTAssertEqual(FirstRunScreen.pages(duo: false, askCamera: true), [.films, .pro, .shutter, .gallery, .lenses, .camera])
        XCTAssertEqual(FirstRunScreen.pages(duo: true, askCamera: false), [.films, .pro, .shutter, .gallery, .lenses, .duo])
        XCTAssertEqual(FirstRunScreen.pages(duo: false, askCamera: false).last, .lenses)
    }

    func testCopy() {
        typealias Page = FirstRunScreen.Page
        XCTAssertEqual(Page.allCases.map(\.title), ["Load a film", "Pro: turn the rings", "Rest, then shoot", "Rolls and a darkroom",
                                                    "Lenses, RAW and JPEG", "Made for the Duo", "Allow the camera"])
        for p in Page.allCases { XCTAssertFalse(p.text.isEmpty, "\(p)") }
        XCTAssertTrue(Page.films.text.contains("film cartridge"))
        XCTAssertTrue(Page.duo.text.contains("front screen"))
        XCTAssertEqual(Page.camera.text, "Film-Prograph needs the camera to take pictures. There is no account, and your photos stay on this iPhone.")
        XCTAssertEqual(FirstRunScreen.key, "Allow camera")
        XCTAssertEqual(FirstRunScreen.start, "Start shooting")
        XCTAssertEqual(FirstRunScreen.note, "One payment. No subscription.")
        XCTAssertEqual(FirstRunScreen.lensRest, "Rest to lock")
        XCTAssertEqual(FirstRunScreen.lensPress, "Lift to shoot")
        XCTAssertEqual(LaunchScreen.caption, "A film camera for your pocket")
    }

    /// The splash shows every feature, then goes within a few seconds (a tap lifts it sooner); each feature has its line.
    func testTheSplashShowsTheFeaturesBriefly() {
        XCTAssertGreaterThanOrEqual(LaunchSplash.hold, .seconds(2))
        XCTAssertLessThanOrEqual(LaunchSplash.hold + .milliseconds(350), .seconds(6))
        XCTAssertEqual(LaunchScreen.features.count, 6)
        XCTAssertTrue(LaunchScreen.features.allSatisfy { !$0.text.isEmpty && UIImage(systemName: $0.symbol) != nil })
    }

    func testTheCardsGoRightOfTheFoldOnTheOpenDuo() {
        let fold = CGRect(x: 470, y: 0, width: 11, height: 669)
        XCTAssertEqual(FoldSplit<EmptyView>.split(fold: fold, width: 951, leading: 0), 481)
        XCTAssertEqual(FoldSplit<EmptyView>.split(fold: fold, width: 951, leading: 20), 461)    // measured from the safe area
        XCTAssertNil(FoldSplit<EmptyView>.split(fold: nil, width: 466, leading: 0))           // the folded Duo: one screen
        XCTAssertEqual(FoldSplit<EmptyView>.split(fold: nil, width: 951, leading: 0), 475.5)  // lying flat, no fold reported
    }
}
