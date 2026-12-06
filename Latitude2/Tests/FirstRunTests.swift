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
        XCTAssertEqual(Page.allCases.map(\.title), ["Load a film", "Pro: turn the ring", "Rest, then press the lens", "Rolls and a darkroom",
                                                    "Lenses, RAW and JPEG", "Made for the Duo", "Allow the camera"])
        for p in Page.allCases { XCTAssertFalse(p.text.isEmpty, "\(p)") }
        XCTAssertTrue(Page.films.text.contains("Swipe across the picture"))
        XCTAssertTrue(Page.duo.text.contains("front screen"))
        XCTAssertEqual(Page.camera.text, "Film-Prograph needs the camera to take pictures. There is no account, and your photos stay on this iPhone.")
        XCTAssertEqual(FirstRunScreen.key, "Allow camera")
        XCTAssertEqual(FirstRunScreen.start, "Start shooting")
        XCTAssertEqual(FirstRunScreen.note, "One payment. No subscription.")
        XCTAssertEqual(FirstRunScreen.lensRest, "Rest · locks")
        XCTAssertEqual(FirstRunScreen.lensPress, "Press · shoots")
        XCTAssertEqual(LaunchScreen.caption, "One renderer · every negative kept")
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

final class WalkthroughTests: XCTestCase {
    typealias Step = Walkthrough.Step

    private let phone = (size: CGSize(width: 402, height: 874), safe: Insets(top: 62, bottom: 34))
    private let folded = (size: CGSize(width: 466, height: 678), safe: Insets(top: 0, bottom: 21, right: 84))
    private let open = (size: CGSize(width: 951, height: 669), safe: Insets(top: 0, bottom: 21, right: 84))

    func testThePhoneHasEveryStepButTheSwap() {
        let L = CameraLayout.resolve(size: phone.size, safe: phone.safe)
        let stops = Walkthrough.stops(layout: L, lenses: true)
        XCTAssertEqual(stops.map(\.step), [.shutter, .film, .pro, .keys, .dial, .reset, .lens, .gallery, .settings])
        XCTAssertEqual(stops.first { $0.step == .shutter }?.spot, L.lens)
        XCTAssertEqual(stops.first { $0.step == .film }?.spot, L.film)
        XCTAssertEqual(stops.first { $0.step == .settings }?.spot, L[.settings])
        XCTAssertEqual(stops.first { $0.step == .lens }?.spot, L[.lens])
        let keys = stops.first { $0.step == .keys }!.spot
        for k in L.keys { XCTAssertTrue(keys.contains(k), "\(k) outside \(keys)") }
    }

    func testOneLensLeavesOutThePicker() {
        let L = CameraLayout.resolve(size: phone.size, safe: phone.safe)
        XCTAssertFalse(Walkthrough.stops(layout: L, lenses: false).map(\.step).contains(.lens))
    }

    func testTheOpenDuoAddsTheSwapInTheStrip() {
        let L = CameraLayout.resolve(size: open.size, safe: open.safe, hinge: .open)
        let stops = Walkthrough.stops(layout: L, lenses: true)
        XCTAssertEqual(stops.last?.step, .swap)
        XCTAssertEqual(stops.last?.spot, L.swap)
        XCTAssertGreaterThan(L[.settings].minX, open.size.width - open.safe.right)    // the tools are in the strip
    }

    func testEveryCardStaysOnScreenClearOfItsSpotAndTheFold() {
        let fold = CGRect(x: 470, y: 0, width: 11, height: 669)
        let halfFold = CGRect(x: 0, y: 470, width: 669, height: 11)
        let cases: [(CGSize, Insets, CGRect?, Hinge)] = [
            (phone.size, phone.safe, nil, .none),
            (folded.size, folded.safe, nil, .none),
            (open.size, open.safe, fold, .open),
            (CGSize(width: 669, height: 951), Insets(top: 0, bottom: 21, right: 0), halfFold, .halfOpen),
            (CGSize(width: 375, height: 667), Insets(top: 20), nil, .none),
        ]
        for (size, safe, f, hinge) in cases {
            let L = CameraLayout.resolve(size: size, safe: safe, fold: f, hinge: hinge)
            for stop in Walkthrough.stops(layout: L, lenses: true) {
                let (area, _) = Walkthrough.cardArea(spot: stop.spot, size: size, safe: safe, fold: f)
                let tag = "\(size) \(stop.step) \(area)"
                XCTAssertTrue(CGRect(origin: .zero, size: size).contains(area), tag)
                XCTAssertGreaterThan(area.height, 160, tag)
                XCTAssertGreaterThan(area.width, 280, tag)
                XCTAssertFalse(area.intersects(stop.spot), tag)
                if let f { XCTAssertFalse(area.intersects(f), tag) }
            }
        }
    }

    func testDoneIsStoredUnderItsKey() {
        let saved = Preferences.defaults; defer { Preferences.defaults = saved }
        Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)!
        XCTAssertFalse(Walkthrough.done)
        Walkthrough.done = true
        XCTAssertTrue(Preferences.defaults.bool(forKey: "latitude2.walkthroughDone"))
    }

    func testOnlyTheDialStepsNeedPro() {
        XCTAssertEqual(Step.allCases.filter(\.needsPro), [.keys, .dial, .reset])
        for s in Step.allCases { XCTAssertFalse(s.title.isEmpty); XCTAssertFalse(s.text.isEmpty) }
    }
}
