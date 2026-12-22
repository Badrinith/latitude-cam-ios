import XCTest
@testable import Latitude2

final class MarkTests: XCTestCase {
    /// Every mark draws, stays inside its square, fills a good part of it and stands near its middle, so a row of them lines up.
    func testEveryMarkFillsItsSquare() {
        for m in Mark.allCases {
            let b = m.outline(24).boundingRect
            XCTAssertTrue(CGRect(x: 0, y: 0, width: 24, height: 24).contains(b), "\(m) \(b)")
            XCTAssertGreaterThan(max(b.width, b.height), 15, "\(m)")
            XCTAssertEqual(b.midX, 12, accuracy: 1.6, "\(m)"); XCTAssertEqual(b.midY, 12, accuracy: 1.6, "\(m)")
        }
    }
    func testNoTwoMarksAreTheSame() { XCTAssertEqual(Set(Mark.allCases.map { $0.outline(24).description }).count, Mark.allCases.count) }
}
