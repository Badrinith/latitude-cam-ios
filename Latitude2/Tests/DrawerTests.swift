import LatitudeKit
import XCTest
@testable import Latitude2

final class DrawerTests: XCTestCase {
    /// It goes home when pulled past a third or flicked, stays for a nudge, and barely gives the other way.
    func testAPulledDrawerClosesOrComesBack() {
        XCTAssertTrue(Drawer<Never>.closes(140, predicted: 140)); XCTAssertTrue(Drawer<Never>.closes(30, predicted: 400))
        XCTAssertFalse(Drawer<Never>.closes(40, predicted: 90)); XCTAssertFalse(Drawer<Never>.closes(-60, predicted: 400))
        XCTAssertEqual(Drawer<Never>.give(50), 50); XCTAssertEqual(Drawer<Never>.give(-50), -6)
    }

    /// Focus comes from its key's side (left of the shutter), white balance from the right, exposure from over the Pro rings.
    @MainActor func testEachSetOfRingsLivesOnItsKeysSide() {
        let deck = DeckLayout(width: 440, lenses: 5, hasOptions: true)
        XCTAssertLessThan(deck.focus.midX, deck.shutter.midX); XCTAssertEqual(BarrelDeck.home(.focus), [-1, 0])
        XCTAssertGreaterThan(deck.white.midX, deck.shutter.midX); XCTAssertEqual(BarrelDeck.home(.whiteBalance), [1, 0]); XCTAssertEqual(BarrelDeck.home(.tint), [1, 0])
        XCTAssertEqual(BarrelDeck.home(.exposure), [0, -1])
        for k in [ControlKey.aperture, .shutter, .iso] { XCTAssertEqual(BarrelDeck.home(k), [0, 0]) }
    }
}
