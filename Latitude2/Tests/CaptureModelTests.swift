import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import LatitudeKit
@testable import Latitude2

/// A flat sRGB HEIF of one grey, written to a new file in `dir`: a processed negative's layer.
enum ProcessedHEIF {
    static func grey(_ v: UInt8, w: Int = 64, h: Int = 48, in dir: URL) throws -> URL {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(colorSpace: cs, components: [CGFloat(v) / 255, CGFloat(v) / 255, CGFloat(v) / 255, 1])!)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let url = dir.appendingPathComponent("grey-\(v)-\(UUID().uuidString).heic")
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.heic.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, try XCTUnwrap(ctx.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }
}

@MainActor final class CaptureModelTests: XCTestCase {
    private func make(library: MemoryPhotoLibrary = MemoryPhotoLibrary(), space: Int64 = 10_000_000_000) async throws
        -> (CaptureModel, SyntheticFeed, NegativeStore, MemoryPhotoLibrary) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = try NegativeStore(root: root), gpu = try GPU.shared()
        let feed = SyntheticFeed(); feed.start(); try await Task.sleep(for: .milliseconds(300))
        let m = CaptureModel(camera: feed, store: store, rolls: try RollBook(root: root), library: library,
                             exporter: Exporter(developer: try Developer(gpu: gpu, store: store), gpu: gpu), freeSpace: { space })
        await m.start()
        return (m, feed, store, library)
    }
    private func drain(_ m: CaptureModel) async throws {
        for _ in 0..<100 where m.developing > 0 { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(m.developing, 0)
    }
    func testOneShotIsKeptCountedAndReachesPhotos() async throws {
        let (m, feed, store, lib) = try await make(); defer { feed.stop() }
        let r = await m.fire()
        XCTAssertEqual(r, .saved(frame: 1)); XCTAssertEqual(m.frame, 1)
        let rollID = try XCTUnwrap(m.roll).id; let kept = await store.negatives(inRoll: rollID)
        XCTAssertEqual(kept.count, 1); XCTAssertTrue(kept[0].processed); XCTAssertEqual(kept[0].layers, [.processed])
        try await drain(m)
        XCTAssertEqual(lib.saved.count, 1)
        let back = try await store.negative(kept[0].id); XCTAssertEqual(back.photosAssetID, lib.saved[0].id)
    }
    func testFiveQuickShotsAreAllKeptInOrder() async throws {
        let (m, feed, store, lib) = try await make(); defer { feed.stop() }
        var results: [CaptureResult] = []
        for _ in 0..<5 { results.append(await m.fire()) }
        XCTAssertEqual(results, (1...5).map { .saved(frame: $0) })
        try await drain(m)
        XCTAssertEqual(lib.saved.count, 5)
        let rollID = try XCTUnwrap(m.roll).id; let kept = await store.negatives(inRoll: rollID).sorted { $0.shotAt < $1.shotAt }
        XCTAssertEqual(kept.map(\.photosAssetID), lib.saved.map { Optional($0.id) })
    }
    func testRefusedPhotosStillKeepsTheShot() async throws {
        let (m, feed, store, _) = try await make(library: MemoryPhotoLibrary(access: .refused)); defer { feed.stop() }
        let r = await m.fire(); XCTAssertEqual(r, .saved(frame: 1))
        try await drain(m)
        XCTAssertEqual(m.lastResult, .savedNotInPhotos(frame: 1, why: "Photos access is off."))
        let rollID = try XCTUnwrap(m.roll).id; let kept = await store.negatives(inRoll: rollID); XCTAssertEqual(kept.count, 1); XCTAssertNil(kept[0].photosAssetID)
    }
    func testAFullDiskRefusesBeforeTheCameraFires() async throws {
        let (m, feed, store, _) = try await make(space: 100_000_000); defer { feed.stop() }
        XCTAssertFalse(m.canShoot); XCTAssertEqual(m.refusal, "Storage is full.")
        let r = await m.fire(); XCTAssertEqual(r, .notSaved("Storage is full."))
        let all = await store.allNegatives(); XCTAssertTrue(all.isEmpty); XCTAssertEqual(m.frame, 0)
    }
    func testAnInterruptedShotIsNotCountedAndTheNextOneWorks() async throws {
        let (m, feed, _, _) = try await make(); defer { feed.stop() }
        feed.failNextCapture = .interrupted("A call is using the camera.")
        let first = await m.fire(); XCTAssertEqual(first, .notSaved("A call is using the camera."))
        XCTAssertEqual(m.frame, 0)
        let second = await m.fire(); XCTAssertEqual(second, .saved(frame: 1))
    }
    func testAShotKeptButNotDevelopedIsFinishedAtTheNextStart() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = try NegativeStore(root: root), gpu = try GPU.shared(), rolls = try RollBook(root: root)
        let roll = try await rolls.current(startingWith: "neutral-200", at: Date())
        let src = FileManager.default.temporaryDirectory
        let n = Negative(id: UUID(), rollID: roll.id, shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: try ProcessedHEIF.grey(119, in: src)])
        let lib = MemoryPhotoLibrary(), feed = SyntheticFeed()
        let m = CaptureModel(camera: feed, store: store, rolls: rolls, library: lib,
                             exporter: Exporter(developer: try Developer(gpu: gpu, store: store), gpu: gpu), freeSpace: { 10_000_000_000 })
        await m.start()
        try await drain(m)
        XCTAssertEqual(lib.saved.count, 1); XCTAssertEqual(m.frame, 1)
    }
}
