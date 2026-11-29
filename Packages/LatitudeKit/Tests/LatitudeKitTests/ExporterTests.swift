import XCTest
import ImageIO
import CoreGraphics
import Metal
@testable import LatitudeKit

final class ExporterTests: XCTestCase {
    private func setUp(_ name: String = "sensor.dng", _ layer: Layer = .sensorRAW) async throws -> (Exporter, Developer, UUID, GPU) {
        let gpu = try GPU.shared(), store = try NegativeStore(root: try temporaryDirectory())
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [layer], processed: false, photosAssetID: nil)
        try await store.add(n, files: [layer: try fixture(name)])
        let dev = try Developer(gpu: gpu, store: store)
        return (Exporter(developer: dev, gpu: gpu), dev, n.id, gpu)
    }
    func testExportIsFullSizeP3AndTenBit() async throws {
        let (ex, dev, id, _) = try await setUp(), out = try temporaryDirectory().appendingPathComponent("a.heic")
        let size = try await ex.export(id, to: out)
        let full = try await dev.fullSize(id)
        XCTAssertEqual(size, full)
        let src = try XCTUnwrap(CGImageSourceCreateWithURL(out as CFURL, nil)), img = try XCTUnwrap(CGImageSourceCreateImageAtIndex(src, 0, nil))
        XCTAssertEqual(CGSize(width: img.width, height: img.height), full)
        XCTAssertEqual(img.colorSpace?.name, CGColorSpace.displayP3)
        XCTAssertGreaterThanOrEqual(img.bitsPerComponent, 10)
    }
    func testTilesMeetWithNoSeam() async throws {
        // A column either side of the first tile boundary must differ no more than neighbours elsewhere do.
        let (ex, _, id, _) = try await setUp(), out = try temporaryDirectory().appendingPathComponent("a.jpg")
        var r = Recipe.neutral; r.film.grain = 1
        try await ex.export(id, recipe: r, format: .jpeg, to: out)
        let img = try XCTUnwrap(CGImageSourceCreateImageAtIndex(try XCTUnwrap(CGImageSourceCreateWithURL(out as CFURL, nil)), 0, nil))
        let data = try XCTUnwrap(img.dataProvider?.data as Data?), bpr = img.bytesPerRow, bpp = img.bitsPerPixel / 8
        func step(_ x: Int) -> Double { var s = 0.0; for y in stride(from: 0, to: img.height, by: 7) {
            s += abs(Double(data[y * bpr + x * bpp]) - Double(data[y * bpr + (x - 1) * bpp])) }; return s }
        let seam = step(Exporter.tileEdge), usual = (step(Exporter.tileEdge - 40) + step(Exporter.tileEdge + 40)) / 2
        XCTAssertLessThan(seam, usual * 1.5 + 50)
    }
    func testProgressCountsEveryTileOnce() async throws {
        let (ex, dev, id, _) = try await setUp(), out = try temporaryDirectory().appendingPathComponent("a.jpg")
        let full = try await dev.fullSize(id), e = CGFloat(Exporter.tileEdge)
        let expected = Int((full.width / e).rounded(.up)) * Int((full.height / e).rounded(.up))
        let seen = Counter()
        try await ex.export(id, format: .jpeg, to: out) { done, total in seen.add(done, total) }
        XCTAssertEqual(seen.calls, expected); XCTAssertEqual(seen.lastTotal, expected); XCTAssertEqual(seen.lastDone, expected)
    }
    func testProRaw48MegapixelsExportsWithoutAFullSizeFloatTexture() async throws {
        let (ex, _, id, gpu) = try await setUp("proraw.dng", .proRAW), out = try temporaryDirectory().appendingPathComponent("big.heic")
        gpu.resetLargestEdge()
        let size = try await ex.export(id, source: .proRAW, to: out)
        XCTAssertGreaterThan(size.width * size.height, 40_000_000)
        XCTAssertLessThanOrEqual(gpu.largestEdgeRequested, Exporter.tileEdge)   // no working texture was ever bigger than one tile
    }
}
final class Counter: @unchecked Sendable {   // test-only; guarded by the lock
    private let lock = NSLock(); private(set) var calls = 0, lastDone = 0, lastTotal = 0
    func add(_ d: Int, _ t: Int) { lock.lock(); calls += 1; lastDone = d; lastTotal = t; lock.unlock() }
}
