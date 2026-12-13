import XCTest
@testable import Latitude2

@MainActor final class DesignNeedleTests: XCTestCase {
    /// While exposure is automatic the needle reads the bias (the camera's offset settles near 0 whatever it is); with shutter or ISO
    /// set it reads the meter's offset.
    func testTheNeedleReadsTheBiasUntilExposureIsSet() {
        let auto = DesignNeedle.reading(pro: false, exposureAuto: false, bias: 1, meter: 0.1, ev: "EV 0")
        XCTAssertEqual(auto.stops, 1); XCTAssertEqual(auto.label, "+1")
        let proAuto = DesignNeedle.reading(pro: true, exposureAuto: true, bias: 1, meter: 0, ev: "EV 0")
        XCTAssertEqual(proAuto.stops, 1); XCTAssertEqual(proAuto.label, "+1")
        let set = DesignNeedle.reading(pro: true, exposureAuto: false, bias: 1, meter: -2.0 / 3, ev: "EV \u{2212}⅔")
        XCTAssertEqual(set.stops, -2.0 / 3, accuracy: 0.001); XCTAssertEqual(set.label, "\u{2212}⅔")
        XCTAssertEqual(DesignNeedle.reading(pro: true, exposureAuto: false, bias: 0, meter: nil, ev: "EV —").stops, 0)
    }
}
