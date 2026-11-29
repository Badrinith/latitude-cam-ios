//
//  PhotoStoreTests.swift
//  LatitudeCam
//
//  Apple Photos is the only copy of a frame, so the decisions around a save
//  are tested here without the library itself.
//

import XCTest
@testable import LatitudeCam

final class PhotoExporterTests: XCTestCase {

    /// A DNG that never reached disk used to be dropped and the save reported
    /// as a success.
    func testRAWThatCouldNotBeWrittenIsReported() {
        XCTAssertNil(PhotoExporter.rawProblem(requested: true, written: true, hasJPEG: true))
        XCTAssertNil(PhotoExporter.rawProblem(requested: false, written: false, hasJPEG: true))

        let withJPEG = PhotoExporter.rawProblem(requested: true, written: false, hasJPEG: true)
        let rawOnly = PhotoExporter.rawProblem(requested: true, written: false, hasJPEG: false)
        XCTAssertEqual(withJPEG?.contains("JPEG"), true)
        XCTAssertNotNil(rawOnly)
        XCTAssertNotEqual(withJPEG, rawOnly)
    }
}

final class ReloadGateTests: XCTestCase {

    /// Every library change used to start another full album load on top of the
    /// one already running.
    func testAReloadRequestedMidLoadRunsOnceAfterwards() {
        var gate = ReloadGate()
        XCTAssertTrue(gate.begin())
        XCTAssertFalse(gate.begin(), "a second load must not start while one is running")
        XCTAssertFalse(gate.begin())
        XCTAssertTrue(gate.finish(), "the change that arrived mid-load still has to be read")
        XCTAssertTrue(gate.begin())
        XCTAssertFalse(gate.finish(), "nothing arrived during this load")
        XCTAssertTrue(gate.begin())
    }
}
