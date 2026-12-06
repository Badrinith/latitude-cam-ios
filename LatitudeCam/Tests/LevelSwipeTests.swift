import XCTest
import SwiftUI
@testable import LatitudeCam

/// The rules for swiping levels 1 and 2 away.
///
/// These exist because the gesture itself has twice reached the device
/// unexercised — the simulator's input tool has been down — and "swipe to hide"
/// is the kind of thing that silently does nothing when a threshold or a sign
/// is wrong. The plumbing still needs a hand on glass; the decision does not.
final class LevelSwipeTests: XCTestCase {

    private func decide(_ w: CGFloat, _ h: CGFloat, open: Bool) -> Bool? {
        LevelSwipe.decide(translation: CGSize(width: w, height: h), open: open)
    }

    func testDownHidesWhenOpen() {
        XCTAssertEqual(decide(0, 60, open: true), false)
    }

    func testUpShowsWhenHidden() {
        XCTAssertEqual(decide(0, -60, open: false), true)
    }

    /// A second swipe the same way does nothing rather than undoing the first.
    func testDownAgainWhenAlreadyHiddenDoesNothing() {
        XCTAssertNil(decide(0, 60, open: false))
    }

    func testUpAgainWhenAlreadyShowingDoesNothing() {
        XCTAssertNil(decide(0, -60, open: true))
    }

    /// Under the threshold is a touch, not a swipe.
    func testShortDragIsIgnored() {
        XCTAssertNil(decide(0, 20, open: true))
        XCTAssertNil(decide(0, -20, open: false))
    }

    /// The film selector directly below takes horizontal drags. Without the
    /// dominance test a swipe along the film closed the levels on its way past
    /// — the same fault that was fixed in the strip menu earlier.
    func testMostlyHorizontalDragIsIgnored() {
        XCTAssertNil(decide(140, 40, open: true))
        XCTAssertNil(decide(-140, 40, open: true))
    }

    /// Steeper than 45 degrees still counts, so the gesture does not demand a
    /// perfectly straight pull.
    func testDiagonalButMostlyVerticalStillCounts() {
        XCTAssertEqual(decide(40, 90, open: true), false)
    }

    /// Exactly on the threshold does not fire; one point past it does.
    func testThresholdIsExclusive() {
        XCTAssertNil(decide(0, LevelSwipe.threshold, open: true))
        XCTAssertEqual(decide(0, LevelSwipe.threshold + 1, open: true), false)
    }
}
