import XCTest
import LatitudeKit
@testable import Latitude2

final class ControlStyleTests: XCTestCase {
    func testAFlickIsCapped() {
        XCTAssertEqual(ControlStyle.releaseVelocity(9000, degreesPerStop: 6), 1500)
        XCTAssertEqual(ControlStyle.releaseVelocity(-9000, degreesPerStop: 12), -3000)
        XCTAssertEqual(ControlStyle.releaseVelocity(800, degreesPerStop: 4.5), 800)
        XCTAssertEqual(ControlStyle.releaseVelocity(.nan, degreesPerStop: 6), 0)
    }
    func testSpokenValues() {
        let table: [(String, Bool, String)] = [
            ("1/60", false, "one 60th of a second"), ("1/1", false, "one 1st of a second"), ("1/2", false, "one 2nd of a second"),
            ("1/3", false, "one 3rd of a second"), ("1/111", false, "one 111th of a second"), ("1/8000", false, "one 8000th of a second"),
            ("2s", false, "2 seconds"), ("1s", false, "1 second"), ("5200K", false, "5200 kelvin"), ("ƒ1.8", false, "f 1.8"),
            ("400", true, "ISO 400"), ("400", false, "400"), ("AF", false, "autofocus"), ("A", false, "automatic"),
            ("Near", false, "near"), ("45%", false, "45%"), ("—", false, "not known yet"),
        ]
        for (shown, iso, said) in table { XCTAssertEqual(ControlStyle.spoken(shown, iso: iso), said, shown) }
    }

}
