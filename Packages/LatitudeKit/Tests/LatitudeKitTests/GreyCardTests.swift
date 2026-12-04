import XCTest
@testable import LatitudeKit

final class GreyCardTests: XCTestCase {
    private func close(_ a: SIMD3<Double>?, _ b: SIMD3<Double>, file: StaticString = #filePath, line: UInt = #line) {
        guard let a else { return XCTFail("nil", file: file, line: line) }
        for i in 0..<3 { XCTAssertEqual(a[i], b[i], accuracy: 1e-9, file: file, line: line) }
    }
    func testACastCentreGivesTheGainsThatNeutraliseIt() {
        close(GreyCard.gains(current: [2, 1, 1.5], centre: [0.2, 0.4, 0.3], maxGain: 8), [4, 1, 2])
    }
    func testANeutralCentreKeepsTheCurrentGainsNormalised() {
        close(GreyCard.gains(current: [2, 1, 1.5], centre: [0.3, 0.3, 0.3], maxGain: 8), [2, 1, 1.5])
        close(GreyCard.gains(current: [3, 2, 4], centre: [0.3, 0.3, 0.3], maxGain: 8), [1.5, 1, 2])
    }
    func testTooDarkClippedOrNotGreyIsNil() {
        XCTAssertNil(GreyCard.gains(current: [1, 1, 1], centre: [0.01, 0.01, 0.01], maxGain: 8))
        XCTAssertNil(GreyCard.gains(current: [1, 1, 1], centre: [0.96, 0.5, 0.5], maxGain: 8))
        XCTAssertNil(GreyCard.gains(current: [1, 1, 1], centre: [0.05, 0.4, 0.4], maxGain: 8))
    }
    func testAResultAboveTheMaximumGainIsNil() {
        XCTAssertNil(GreyCard.gains(current: [2, 1, 1.5], centre: [0.2, 0.4, 0.3], maxGain: 3))
    }
}
