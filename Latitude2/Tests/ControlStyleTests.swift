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
}
