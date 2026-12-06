//
//  MechanismHapticsTests.swift
//  LatitudeCam
//

import XCTest
import CoreHaptics
@testable import LatitudeCam

final class MechanismHapticsTests: XCTestCase {

    func testEveryEventHasAPattern() {
        for event in MechanismEvent.allCases {
            XCTAssertNoThrow(try MechanismHaptics.pattern(for: event, level: 1), "\(event)")
        }
    }
}
