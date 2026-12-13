import CoreHaptics
import LatitudeKit
import XCTest
@testable import Latitude2

final class ControlHapticsTests: XCTestCase {
    /// Every feel builds, and each is a click with a body under it, strong enough to feel through a case.
    func testEveryFeelIsAFirmClickWithABody() throws {
        let feels: [ControlFeel] = [.tick, .fullStop, .autoStop, .wall, .keyClick, .lockBump, .shutterSnap, .refused]
        for feel in feels {
            let dict = try ControlHaptics.pattern(for: feel).exportDictionary()
            let events = (dict[.pattern] as? [[CHHapticPattern.Key: Any]] ?? []).compactMap { $0[.event] as? [CHHapticPattern.Key: Any] }
            let types = events.compactMap { $0[.eventType] as? String }
            XCTAssertTrue(types.contains(CHHapticEvent.EventType.hapticTransient.rawValue), "\(feel) has no click")
            XCTAssertTrue(types.contains(CHHapticEvent.EventType.hapticContinuous.rawValue), "\(feel) has no body")
            let peak = events.flatMap { ($0[.eventParameters] as? [[CHHapticPattern.Key: Any]]) ?? [] }
                .filter { $0[.parameterID] as? String == CHHapticEvent.ParameterID.hapticIntensity.rawValue }
                .compactMap { ($0[.parameterValue] as? NSNumber)?.floatValue }.max() ?? 0
            XCTAssertGreaterThanOrEqual(peak, 0.75, "\(feel) is too soft")
        }
    }
}
