import XCTest
import ImageIO
import LatitudeKit
@testable import Latitude2

@MainActor final class StillCameraTests: XCTestCase {
    func testTheSyntheticCameraShootsAProcessedHEIF() async throws {
        let feed = SyntheticFeed(); feed.start(); defer { feed.stop() }
        try await Task.sleep(for: .milliseconds(300))
        let still = try await feed.capture(.sensor12)
        XCTAssertEqual(still.layer, .processed)
        let src = try XCTUnwrap(CGImageSourceCreateWithURL(still.file as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetCount(src), 1)
        XCTAssertEqual(still.metadata.iso ?? 0, feed.readback.iso, accuracy: 0.5)
        XCTAssertEqual(feed.stillAbilities, StillAbilities(sensorRAW: false, proRAW: false))
    }
    func testTwoCapturesAtOnceBothFinishOneAfterTheOther() async throws {
        let feed = SyntheticFeed(); feed.start(); defer { feed.stop() }
        try await Task.sleep(for: .milliseconds(300))
        async let a = feed.capture(.sensor12); async let b = feed.capture(.sensor12)
        let (x, y) = try await (a, b)
        XCTAssertNotEqual(x.file, y.file)
    }
    func testAFailedCaptureThrowsOnceAndTheNextSucceeds() async throws {
        let feed = SyntheticFeed(); feed.start(); defer { feed.stop() }
        try await Task.sleep(for: .milliseconds(300))
        feed.failNextCapture = .interrupted("A call is using the camera.")
        do { _ = try await feed.capture(.sensor12); XCTFail() } catch { XCTAssertEqual(error as? StillError, .interrupted("A call is using the camera.")) }
        let still = try await feed.capture(.sensor12)
        XCTAssertEqual(still.layer, .processed)
    }
    func testACaptureBeforeTheCameraRunsIsNotReady() async {
        let feed = SyntheticFeed()
        do { _ = try await feed.capture(.sensor12); XCTFail() } catch { XCTAssertEqual(error as? StillError, .notReady) }
    }
}
