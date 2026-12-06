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
