import XCTest
@testable import Latitude2

final class AppReviewTests: XCTestCase {
    private let day: TimeInterval = 86_400
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func testTheRule() {
        func ask(kept: Int = 10, days: Double = 3, asked: String? = nil, saving: Bool = false) -> Bool {
            AppReview.shouldAsk(kept: kept, since: start, now: start + days * day, askedVersion: asked, version: "2.0", saving: saving)
        }
        XCTAssertTrue(ask())
        XCTAssertFalse(ask(kept: 9))                 // not before the 10th photo
        XCTAssertFalse(ask(days: 2.9))               // not before three days
        XCTAssertFalse(ask(asked: "2.0"))            // once per version
        XCTAssertTrue(ask(asked: "1.9"))
        XCTAssertFalse(ask(saving: true))            // never while a still is being saved
    }

    func testCountingAsksOnceThenNotAgainThisVersion() {
        let saved = AppReview.defaults; defer { AppReview.defaults = saved }
        AppReview.defaults = UserDefaults(suiteName: UUID().uuidString)!
        for _ in 1...12 { XCTAssertFalse(AppReview.photoKept(saving: false, now: start, version: "2.0")) }   // the first day
        XCTAssertFalse(AppReview.photoKept(saving: true, now: start + 4 * day, version: "2.0"))
        XCTAssertTrue(AppReview.photoKept(saving: false, now: start + 4 * day, version: "2.0"))
        XCTAssertFalse(AppReview.photoKept(saving: false, now: start + 5 * day, version: "2.0"))
        XCTAssertTrue(AppReview.photoKept(saving: false, now: start + 9 * day, version: "2.1"))
    }
}
