import XCTest
import ImageIO
import LatitudeKit
@testable import Latitude2

@MainActor final class StillCameraTests: XCTestCase {
    func testTheSyntheticCameraShootsAProcessedHEIF() async throws {
        let feed = SyntheticFeed(); feed.start(); defer { feed.stop() }
        try await Task.sleep(for: .milliseconds(300))
        let still = try await feed.capture(.twelve, .heif)
        XCTAssertEqual(Array(still.files.keys), [.processed])
        let src = try XCTUnwrap(CGImageSourceCreateWithURL(try XCTUnwrap(still.files[.processed]) as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetCount(src), 1)
        XCTAssertEqual(still.metadata.iso ?? 0, feed.readback.iso, accuracy: 0.5)
        XCTAssertFalse(feed.stillAbilities.sensorRAW || feed.stillAbilities.proRAW)
    }
    func testTwoCapturesAtOnceBothFinishOneAfterTheOther() async throws {
        let feed = SyntheticFeed(); feed.start(); defer { feed.stop() }
        try await Task.sleep(for: .milliseconds(300))
        async let a = feed.capture(.twelve, .heif); async let b = feed.capture(.twelve, .heif)
        let (x, y) = try await (a, b)
        XCTAssertNotEqual(x.files[.processed], y.files[.processed])
    }
    func testAFailedCaptureThrowsOnceAndTheNextSucceeds() async throws {
        let feed = SyntheticFeed(); feed.start(); defer { feed.stop() }
        try await Task.sleep(for: .milliseconds(300))
        feed.failNextCapture = .interrupted("A call is using the camera.")
        do { _ = try await feed.capture(.twelve, .heif); XCTFail() } catch { XCTAssertEqual(error as? StillError, .interrupted("A call is using the camera.")) }
        let still = try await feed.capture(.twelve, .heif)
        XCTAssertEqual(Array(still.files.keys), [.processed])
    }
    func testACaptureBeforeTheCameraRunsIsNotReady() async {
        let feed = SyntheticFeed()
        do { _ = try await feed.capture(.twelve, .heif); XCTFail() } catch { XCTAssertEqual(error as? StillError, .notReady) }
    }
}
