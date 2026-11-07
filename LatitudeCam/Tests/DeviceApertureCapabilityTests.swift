//
//  DeviceApertureCapabilityTests.swift
//  LatitudeCamTests
//
//  Only the pure pre-iOS-27 path is testable: Format can't be constructed.
//

import XCTest
import CoreMedia
@testable import LatitudeCam

final class DeviceApertureCapabilityTests: XCTestCase {
    private let iso: ClosedRange<Float> = 50...3200
    private let durations: ClosedRange<Double> = 0.0001...1.0

    func testFixedRejectsAnyAperture() {
        XCTAssertFalse(DeviceApertureCapability.supportsFixed(
            aperture: 2.8, duration: CMTime(value: 1, timescale: 125), iso: 400,
            isoRange: iso, durationRange: durations))
    }

    func testFixedAcceptsInRangeManual() {
        XCTAssertTrue(DeviceApertureCapability.supportsFixed(
            aperture: nil, duration: CMTime(value: 1, timescale: 125), iso: 400,
            isoRange: iso, durationRange: durations))
    }

    func testFixedRejectsOutOfRangeISOAndDuration() {
        XCTAssertFalse(DeviceApertureCapability.supportsFixed(
            aperture: nil, duration: CMTime(value: 1, timescale: 125), iso: 6400,
            isoRange: iso, durationRange: durations))
        XCTAssertFalse(DeviceApertureCapability.supportsFixed(
            aperture: nil, duration: CMTime(value: 2, timescale: 1), iso: 400,
            isoRange: iso, durationRange: durations))
    }

    func testFixedRejectsAutoDurationBelowiOS27() {
        XCTAssertFalse(DeviceApertureCapability.supportsFixed(
            aperture: nil, duration: nil, iso: 400,
            isoRange: iso, durationRange: durations))
    }
}
