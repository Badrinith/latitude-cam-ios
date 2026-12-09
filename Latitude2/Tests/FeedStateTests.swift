import AVFoundation
import XCTest
@testable import Latitude2

final class FeedStateTests: XCTestCase {
    func testTheUsualStart() {
        XCTAssertEqual(FeedState.next(.starting, .authorised), .starting)
        XCTAssertEqual(FeedState.next(.starting, .started), .running)
    }
    func testRefusalAndNoCameraAreFinalUntilAskedAgain() {
        XCTAssertEqual(FeedState.next(.starting, .refusedByUser), .refused)
        XCTAssertEqual(FeedState.next(.refused, .started), .refused)
        XCTAssertEqual(FeedState.next(.starting, .noDevice), .noCamera)
        XCTAssertEqual(FeedState.next(.refused, .authorised), .starting)     // the user allowed it in Settings and came back
    }
    func testAnInterruptionPausesAndItsEndResumes() {
        XCTAssertEqual(FeedState.next(.running, .interrupted("A call is using the camera")), .paused(reason: "A call is using the camera"))
        XCTAssertEqual(FeedState.next(.paused(reason: "x"), .interruptionEnded), .running)
        XCTAssertEqual(FeedState.next(.paused(reason: "x"), .started), .running)
    }
    func testARuntimeErrorPausesThenARestartRunsAndASecondErrorFails() {
        XCTAssertEqual(FeedState.next(.running, .runtimeError("Media services were reset")), .paused(reason: "The camera stopped. Restarting."))
        XCTAssertEqual(FeedState.next(.paused(reason: "The camera stopped. Restarting."), .restarted), .running)
        XCTAssertEqual(FeedState.next(.paused(reason: "The camera stopped. Restarting."), .runtimeError("again")), .failed("The camera could not be restarted."))
    }
    func testStoppedGoesBackToStarting() { XCTAssertEqual(FeedState.next(.running, .stopped), .starting) }
    func testASetUpFailureFails() {
        XCTAssertEqual(FeedState.next(.starting, .setupFailed), .failed("The camera could not be set up."))
    }
    func testFailedRecoversOnlyByStartingOrStopping() {
        XCTAssertEqual(FeedState.next(.failed("x"), .started), .running)
        XCTAssertEqual(FeedState.next(.failed("x"), .stopped), .starting)
        XCTAssertEqual(FeedState.next(.failed("x"), .interrupted("y")), .failed("x"))
    }
    func testNoCameraIgnoresAStart() { XCTAssertEqual(FeedState.next(.noCamera, .started), .noCamera) }
}


/// The camera's gains, read just after a switch to the front camera, can lie outside 1...max; converting those threw and ended the app.
final class WhiteBalanceGainsTests: XCTestCase {
    func testGainsAreClampedIntoTheDevicesRangeAndNotANumberBecomesOne() {
        let g = AVCaptureDevice.WhiteBalanceGains(redGain: 0, greenGain: .nan, blueGain: 9).clamped(max: 4)
        XCTAssertEqual(g.redGain, 1); XCTAssertEqual(g.greenGain, 1); XCTAssertEqual(g.blueGain, 4)
        let ok = AVCaptureDevice.WhiteBalanceGains(redGain: 1.8, greenGain: 1, blueGain: 2.2).clamped(max: 4)
        XCTAssertEqual(ok.redGain, 1.8); XCTAssertEqual(ok.blueGain, 2.2)
    }
}
