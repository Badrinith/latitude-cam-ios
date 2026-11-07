//
//  ExposureCoreWiringTests.swift
//  LatitudeCamTests
//
//  The pure edges of the CameraManager wiring: the opt-in defaults, the match
//  needle, the white-balance gain clamp, and the readout living on its own object.
//

import XCTest
import AVFoundation
@testable import LatitudeCam

final class ExposureCoreWiringTests: XCTestCase {

    func testDefaultsLeaveTodaysPathAlone() {
        let s = RenderSettings()
        XCTAssertNil(s.exposureRequest)
        XCTAssertFalse(s.lockDaylightWhiteBalance)
    }

    func testNeedleRoundsToThirdsAndClamps() {
        XCTAssertEqual(MatchMeter.needle(targetOffset: 0.16), 0.0, accuracy: 1e-9)
        XCTAssertEqual(MatchMeter.needle(targetOffset: 0.2), 1.0 / 3.0, accuracy: 1e-9)
        XCTAssertEqual(MatchMeter.needle(targetOffset: -5), -3, accuracy: 1e-9)
        XCTAssertEqual(MatchMeter.needle(targetOffset: .nan), 0)
    }

    func testGainsClampedIntoDeviceRange() {
        let g = CameraManager.clampedGains(
            AVCaptureDevice.WhiteBalanceGains(redGain: 0.5, greenGain: 2, blueGain: 9), max: 4)
        XCTAssertEqual(g.redGain, 1)
        XCTAssertEqual(g.greenGain, 2)
        XCTAssertEqual(g.blueGain, 4)
    }

    func testReadoutIsNotCameraManagersOwnPublisher() {
        let manager = CameraManager()
        let readout: ExposureReadout = manager.readout
        XCTAssertFalse((readout as AnyObject) === (manager.frames as AnyObject))
        XCTAssertFalse((readout as AnyObject) === (manager as AnyObject))
    }
}
