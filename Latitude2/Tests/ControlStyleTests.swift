import XCTest
import LatitudeKit
@testable import Latitude2

final class ControlStyleTests: XCTestCase {
    func testTurnIsTheSignedAngleAboutTheCentreWrapped() {
        let c = CGPoint(x: 200, y: 800)
        XCTAssertEqual(ControlStyle.turn(from: CGPoint(x: 200, y: 600), to: CGPoint(x: 400, y: 800), about: c), 90, accuracy: 1e-6)
        XCTAssertEqual(ControlStyle.turn(from: CGPoint(x: 400, y: 800), to: CGPoint(x: 200, y: 600), about: c), -90, accuracy: 1e-6)
        XCTAssertEqual(ControlStyle.turn(from: CGPoint(x: 1, y: 801), to: CGPoint(x: 1, y: 799), about: c), 0.576, accuracy: 0.01)   // across the ±180 seam: small, not 359
        XCTAssertEqual(ControlStyle.turn(from: c, to: c, about: c), 0)
    }
    func testADragNearTheHubTurnsLessAndAFlickIsCapped() {
        let L = CameraLayout.resolve(size: CGSize(width: 402, height: 874), safe: Insets(top: 62, bottom: 34))
        let c = L.dialCentre, inner = L.labelBandInner
        func at(_ r: CGFloat, _ degrees: Double) -> CGPoint {
            CGPoint(x: c.x + r * cos(degrees * .pi / 180), y: c.y + r * sin(degrees * .pi / 180))
        }
        XCTAssertEqual(ControlStyle.dragTurn(from: at(inner + 20, -100), to: at(inner + 20, -90), layout: L), 10, accuracy: 1e-6)   // on the ring: as is
        XCTAssertEqual(ControlStyle.dragTurn(from: at(inner / 2, -100), to: at(inner / 2, -90), layout: L), 5, accuracy: 1e-6)      // halfway in: half
        XCTAssertEqual(ControlStyle.dragTurn(from: at(10, -100), to: c, layout: L), 0, accuracy: 1e-9)                              // at the hub: none
        XCTAssertEqual(ControlStyle.releaseVelocity(9000, degreesPerStop: 6), 1500)
        XCTAssertEqual(ControlStyle.releaseVelocity(-9000, degreesPerStop: 12), -3000)
        XCTAssertEqual(ControlStyle.releaseVelocity(800, degreesPerStop: 4.5), 800)
        XCTAssertEqual(ControlStyle.releaseVelocity(.nan, degreesPerStop: 6), 0)
    }
    func testOnlyTheRingTakesTheDrag() {
        let L = CameraLayout.resolve(size: CGSize(width: 402, height: 874), safe: Insets(top: 62, bottom: 34))
        let c = L.dialCentre, R = L.dialRadius
        XCTAssertTrue(ControlStyle.isOnRing(CGPoint(x: c.x, y: c.y - R + 20), layout: L))
        XCTAssertFalse(ControlStyle.isOnRing(CGPoint(x: L.keys[2].midX, y: L.keys[2].midY), layout: L))
        XCTAssertFalse(ControlStyle.isOnRing(CGPoint(x: L.lens.midX, y: L.lens.midY), layout: L))
        XCTAssertFalse(ControlStyle.isOnRing(CGPoint(x: c.x, y: c.y - R - 40), layout: L))
        XCTAssertFalse(ControlStyle.isOnRing(L.frame.origin, layout: L))
    }
    func testMarks() {
        XCTAssertEqual(ControlStyle.markText(.auto), "AUTO"); XCTAssertEqual(ControlStyle.markText(.held), "HELD")
        XCTAssertEqual(ControlStyle.markText(.fixed), "FIXED"); XCTAssertNil(ControlStyle.markText(.none))
    }
    func testSpokenValues() {
        let table: [(String, Bool, String)] = [
            ("1/60", false, "one 60th of a second"), ("1/1", false, "one 1st of a second"), ("1/2", false, "one 2nd of a second"),
            ("1/3", false, "one 3rd of a second"), ("1/111", false, "one 111th of a second"), ("1/8000", false, "one 8000th of a second"),
            ("2s", false, "2 seconds"), ("1s", false, "1 second"), ("5200K", false, "5200 kelvin"), ("ƒ1.8", false, "f 1.8"),
            ("400", true, "ISO 400"), ("400", false, "400"), ("AF", false, "autofocus"), ("A", false, "automatic"),
            ("NEAR", false, "near"), ("45%", false, "45%"), ("—", false, "not known yet"),
        ]
        for (shown, iso, said) in table { XCTAssertEqual(ControlStyle.spoken(shown, iso: iso), said, shown) }
    }
    /// The amber index is drawn, and on screen, on the eleven layout screens and both hands. (The picture now covers the screen.)
    func testTheIndexIsOnScreen() {
        let screens: [(CGSize, Insets, CGRect?, [CGRect])] = [
            (.init(width: 375, height: 667), .init(top: 20), nil, []),
            (.init(width: 393, height: 852), .init(top: 59, bottom: 34), nil, []),
            (.init(width: 402, height: 874), .init(top: 62, bottom: 34), nil, []),
            (.init(width: 440, height: 956), .init(top: 62, bottom: 34), nil, []),
            (.init(width: 457, height: 951), .init(bottom: 34, right: 84), nil,
             [CGRect(x: 390.67, y: 29.33, width: 37, height: 37), CGRect(x: 373, y: 0, width: 84, height: 195.67)]),
            (.init(width: 951, height: 669), .init(bottom: 34, right: 84), CGRect(x: 455.5, y: 0, width: 40, height: 669),
             [CGRect(x: 867, y: 0, width: 84, height: 124)]),
            (.init(width: 874, height: 402), .init(left: 62, bottom: 21, right: 62), nil, []),
            (.init(width: 667, height: 375), .init(), nil, []),
            (.init(width: 844, height: 390), .init(left: 47, bottom: 21, right: 47), nil, []),
            (.init(width: 852, height: 393), .init(left: 59, bottom: 21, right: 59), nil, []),
            (.init(width: 932, height: 430), .init(left: 59, bottom: 21, right: 59), nil, []),
        ]
        for (size, safe, fold, cutouts) in screens { for hand in [Hand.right, .left] {
            let L = CameraLayout.resolve(size: size, safe: safe, fold: fold, cutouts: cutouts, hand: hand)
            let mark = ControlStyle.indexMark(L).boundingRect
            XCTAssertFalse(mark.isEmpty, "\(size) \(hand)")
            XCTAssertTrue(CGRect(origin: .zero, size: size).contains(mark), "\(size) \(hand): \(mark) off screen")
        } }
    }

    /// One film every 26 pt of swipe, part of a step does nothing, and the list goes round at both ends.
    func testTheCartridgeSwipesOneFilmPerStrideRoundTheList() {
        let all = FilmStock.all, first = all[0], last = all[all.count - 1]
        XCTAssertEqual(FilmCartridge.film(from: first, by: 25).id, first.id)
        XCTAssertEqual(FilmCartridge.film(from: first, by: 26).id, all[1].id)
        XCTAssertEqual(FilmCartridge.film(from: first, by: 60).id, all[2].id)
        XCTAssertEqual(FilmCartridge.film(from: first, by: -26).id, last.id)
        XCTAssertEqual(FilmCartridge.film(from: last, by: 26).id, first.id)
    }
}
