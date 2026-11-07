//
//  ExposureResolverTests.swift
//  LatitudeCam
//
//  The resolver decides which exposure the camera may be asked for, and
//  validates it against the capability before AVFoundation sees it.
//

import XCTest
import CoreMedia
@testable import LatitudeCam

private struct FakeAperture: ApertureCapability {
    let variable: Bool
    var isVariable: Bool { variable }
    var recommendedStops: [Float] { variable ? [1.48, 1.8, 2.8, 4.0] : [] }

    func supports(aperture: Float?, duration: CMTime?, iso: Float) -> Bool {
        guard (50...3200).contains(iso) else { return false }
        if !variable { return aperture == nil }
        if let a = aperture, let d = duration, a == 1.48, CMTimeGetSeconds(d) == 1 { return false }
        return true
    }
}

final class ExposureResolverTests: XCTestCase {
    private let real = FakeAperture(variable: true)
    private let fixed = FakeAperture(variable: false)

    func testLadderStartsWithAuto() {
        XCTAssertEqual(ShutterStop.ladder.count, 12)
        XCTAssertEqual(ShutterStop.ladder.first, .auto)
        XCTAssertEqual(ShutterStop.speed(denominator: 250).label, "1/250")
        XCTAssertEqual(ShutterStop.speed(denominator: 1).label, "1s")
    }

    func testVariableCapabilityGivesARealWheel() {
        XCTAssertEqual(ExposureResolver.wheel(for: real), .real(stops: [1.48, 1.8, 2.8, 4.0]))
    }

    func testFixedCapabilityGivesTheSimulatedWheel() {
        let w = ExposureResolver.wheel(for: fixed)
        XCTAssertEqual(w, .simulated(stops: ApertureWheel.simulatedStops))
        XCTAssertTrue(w.isSimulated)
    }

    func testAperturePriorityRequest() {
        let r = ExposureResolver.request(shutter: .auto, apertureIndex: 2, iso: 400, capability: real)
        XCTAssertEqual(r, ExposureRequest(lensAperture: 2.8, duration: nil, iso: 400))
    }

    func testSimulatedApertureNeverReachesTheDevice() {
        for i in 0..<ApertureWheel.simulatedStops.count {
            let r = ExposureResolver.request(shutter: .auto, apertureIndex: i, iso: 400, capability: fixed)
            XCTAssertNotNil(r)
            XCTAssertNil(r?.lensAperture)
        }
    }

    func testRejectedCombinationResolvesToNil() {
        XCTAssertNil(ExposureResolver.request(shutter: .speed(denominator: 1), apertureIndex: 0, iso: 400, capability: real))
    }

    func testOutOfRangeApertureIndexResolvesToNil() {
        XCTAssertNil(ExposureResolver.request(shutter: .auto, apertureIndex: -1, iso: 400, capability: real))
        XCTAssertNil(ExposureResolver.request(shutter: .auto, apertureIndex: 4, iso: 400, capability: real))
        XCTAssertNil(ExposureResolver.request(shutter: .auto, apertureIndex: 7, iso: 400, capability: fixed))
    }

    func testWheelSkipsRejectedStops() {
        XCTAssertEqual(ExposureResolver.landableApertureIndices(shutter: .speed(denominator: 1), iso: 400, capability: real), [1, 2, 3])
    }

    func testISOOutsideTheSensorIsRejectedNotClamped() {
        XCTAssertNil(ExposureResolver.request(shutter: .auto, apertureIndex: 2, iso: 6400, capability: real))
    }
}
