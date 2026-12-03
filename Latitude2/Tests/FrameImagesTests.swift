import XCTest
import CoreGraphics
import LatitudeKit
@testable import Latitude2

final class FrameImagesTests: XCTestCase {
    private var root: URL!, cache: URL!
    private var store: NegativeStore!, developer: Developer!, roll: UUID!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        cache = root.appendingPathComponent("cache")
        store = try NegativeStore(root: root.appendingPathComponent("store"))
        developer = try Developer(gpu: try GPU.shared(), store: store)
        roll = UUID()
    }
    private func add(_ file: URL) async throws -> UUID {
        let n = Negative(id: UUID(), rollID: roll, shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: file]); return n.id
    }
    private func grey(_ v: UInt8) throws -> URL { try ProcessedHEIF.grey(v, w: 640, h: 480, in: FileManager.default.temporaryDirectory) }
    private func images() -> FrameImages { FrameImages(developer: developer, store: store, cacheFolder: cache) }

    func testDevelopsToDisplayP3AtTheLongEdgeAndKeepsTheBrightness() async throws {
        let id = try await add(try grey(119)), fi = images()
        let got = await fi.image(id, longEdge: 256); let img = try XCTUnwrap(got)
        XCTAssertEqual(max(img.width, img.height), 256)
        XCTAssertEqual(img.colorSpace?.name as String?, CGColorSpace.displayP3 as String)
        var px = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.displayP3)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.draw(img, in: CGRect(x: -img.width / 2, y: -img.height / 2, width: img.width, height: img.height))
        for c in 0..<3 { XCTAssertEqual(Double(px[c]), 119, accuracy: 6, "channel \(c)") }   // a gamma error would make this foggy or dark
    }
    func testSecondCallIsCachedAndANewInstanceReadsTheDisk() async throws {
        let id = try await add(try grey(80)), fi = images()
        let first = await fi.image(id, longEdge: 128); XCTAssertNotNil(first); _ = await fi.image(id, longEdge: 128)
        let runs = await fi.developsRun; XCTAssertEqual(runs, 1)
        let fresh = images(); let again = await fresh.image(id, longEdge: 128)
        XCTAssertNotNil(again); let freshRuns = await fresh.developsRun; XCTAssertEqual(freshRuns, 0)
    }
    func testUnknownAndGarbageGiveNilAndTheNextGoodOneLoads() async throws {
        let junk = FileManager.default.temporaryDirectory.appendingPathComponent("junk-\(UUID()).heic")
        try Data("not an image".utf8).write(to: junk)
        let bad = try await add(junk), good = try await add(try grey(90)), fi = images()
        let a = await fi.image(UUID(), longEdge: 128), b = await fi.image(bad, longEdge: 128), c = await fi.image(good, longEdge: 128)
        XCTAssertNil(a); XCTAssertNil(b); XCTAssertNotNil(c)
    }
    func testForgetRemovesTheDiskFile() async throws {
        let id = try await add(try grey(60)), fi = images()
        _ = await fi.image(id, longEdge: 128)
        XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath: cache.path).isEmpty)
        await fi.forget(id)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: cache.path).isEmpty)
    }
    func testMemoryHoldsAtMostSixtyImages() async throws {
        let id = try await add(try grey(100)), fi = images()
        for edge in 16..<(16 + 70) { _ = await fi.image(id, longEdge: edge) }
        let held = await fi.memoryCount; XCTAssertEqual(held, FrameImages.memoryLimit)
    }
}
