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

    /// A hand trembling at the edge of level is one click, not a buzz; swinging through level is none.
    func testTheLevelClicksOnceNotAtEveryTremble() {
        func clicks(_ lean: (Double) -> Double?) -> Int {
            var level = LevelClick(), n = 0
            for i in 0..<400 { let t = Double(i) / 20; if level.clicks(lean(t), at: t) { n += 1 } }
            return n
        }
        XCTAssertEqual(clicks { 0.6 + 0.4 * sin(55 * $0) }, 1)                          // held at the edge, trembling
        XCTAssertEqual(clicks { _ in 0.1 }, 1)
        XCTAssertEqual(clicks { 5 * sin(11 * $0) }, 0)                                   // walking
        XCTAssertEqual(clicks { $0 < 5 || $0 > 10 ? 0.1 : 8 }, 2)                        // leaned away and straightened again
        XCTAssertEqual(clicks { $0 < 5 || $0 > 10 ? 0.1 : nil }, 2)                      // laid flat between
    }

    /// A quick drag crosses 80 shutter stops a second: it is felt as a ratchet, never closer than the motor can tell apart. A slow one is felt stop by stop.
    func testAFastRunOfStopsIsARatchetNotABuzz() {
        func felt(every gap: Double, _ n: Int = 80) -> [Double] {
            var run = Detents()
            return (0..<n).map { Double($0) * gap + 100 }.filter { run.strength(at: $0) != nil }
        }
        let fast = felt(every: 1.0 / 80)
        XCTAssertGreaterThan(fast.count, 8); XCTAssertLessThan(fast.count, 16)
        XCTAssertTrue(zip(fast, fast.dropFirst()).allSatisfy { $1 - $0 >= 0.069 })
        XCTAssertEqual(felt(every: 0.1).count, 80)
        var one = Detents(); XCTAssertEqual(one.strength(at: 100), 1)
    }
}
