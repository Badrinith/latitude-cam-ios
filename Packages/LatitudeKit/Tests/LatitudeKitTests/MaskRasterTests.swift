import CoreGraphics
import Metal
import XCTest
@testable import LatitudeKit

final class MaskRasterTests: XCTestCase {
    private let photo = CGSize(width: 4000, height: 3000)

    /// Renders the strokes and reads the mask back as 0...1, row-major, top row first.
    private func draw(_ strokes: [BrushStroke], on size: CGSize? = nil) throws -> (texture: MTLTexture, values: [Float]) {
        let gpu = try GPU.shared(), raster = try MaskRaster(gpu: gpu)
        let cb = try XCTUnwrap(gpu.developQueue.makeCommandBuffer())
        let t = try raster.encode(strokes, fullSize: size ?? photo, on: cb)
        cb.commit(); cb.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: t.width * t.height)
        bytes.withUnsafeMutableBytes {
            t.getBytes($0.baseAddress!, bytesPerRow: t.width, from: MTLRegionMake2D(0, 0, t.width, t.height), mipmapLevel: 0)
        }
        return (t, bytes.map { Float($0) / 255 })
    }

    private func value(_ m: (texture: MTLTexture, values: [Float]), _ x: Int, _ y: Int) -> Float { m.values[y * m.texture.width + x] }

    func testSizeFollowsTheSourceAspect() {
        XCTAssertTrue(MaskRaster.size(for: CGSize(width: 4000, height: 3000)) == (2048, 1536))
        XCTAssertTrue(MaskRaster.size(for: CGSize(width: 3000, height: 4000)) == (1536, 2048))
        XCTAssertTrue(MaskRaster.size(for: .zero) == (2048, 2048))
        XCTAssertTrue(MaskRaster.size(for: CGSize(width: CGFloat.nan, height: 1)) == (2048, 2048))
    }

    func testOneDab() throws {
        let m = try draw([BrushStroke(points: [0.5, 0.5], radius: 0.1, feather: 0, flow: 1)])
        XCTAssertEqual(m.texture.width, 2048); XCTAssertEqual(m.texture.height, 1536)
        XCTAssertEqual(m.texture.pixelFormat, .r8Unorm)
        let far = Int((0.12 * 2048).rounded()), near = Int((0.09 * 2048).rounded())
        XCTAssertEqual(value(m, 1024, 768), 1)
        XCTAssertEqual(value(m, 1024 + far, 768), 0); XCTAssertEqual(value(m, 1024 - far, 768), 0)
        XCTAssertEqual(value(m, 1024, 768 + far), 0); XCTAssertEqual(value(m, 1024, 768 - far), 0)
        XCTAssertEqual(value(m, 1024 + near, 768), 1); XCTAssertEqual(value(m, 1024, 768 - near), 1)
    }

    func testFlowAndErase() throws {
        let half = BrushStroke(points: [0.5, 0.5], radius: 0.1, feather: 0, flow: 0.5)
        XCTAssertEqual(value(try draw([half]), 1024, 768), 0.5, accuracy: 1.0 / 255)
        let erase = BrushStroke(points: [0.5, 0.5], radius: 0.1, feather: 0.5, flow: 1, erase: true)
        XCTAssertEqual(value(try draw([half, erase]), 1024, 768), 0)
    }

    func testDabsAreSpacedAndCapped() {
        let size = MaskRaster.size(for: photo)
        let line = BrushStroke(points: [0, 0.5, 1, 0.5], radius: 0.05)
        XCTAssertEqual(MaskRaster.dabs([line], size: size).count, Int((2048 / (0.25 * 0.05 * 2048)).rounded(.up)) + 1)
        XCTAssertEqual(MaskRaster.dabs([line], size: size).count, 81)
        let long = BrushStroke(points: (0..<100_000).flatMap { [Double($0) / 100_000, 0.5] }, radius: 0.002)
        XCTAssertEqual(MaskRaster.dabs([long], size: size).count, 65_536)
        XCTAssertEqual(MaskRaster.dabs([BrushStroke(points: [0.5, 0.5])], size: size).count, 1)
    }

    func testNoStrokesIsAnEmptyMask() throws {
        let m = try draw([])
        XCTAssertEqual(m.texture.width, 2048); XCTAssertEqual(m.texture.height, 1536)
        XCTAssertTrue(m.values.allSatisfy { $0 == 0 })
    }

    func testAbsurdStrokesDrawAsClamped() throws {
        let absurd = BrushStroke(points: [.infinity, 0.5, 0.5, 0.5], radius: 1e300, feather: -5, flow: .nan)
        XCTAssertEqual(MaskRaster.dabs([absurd], size: (2048, 1536)), MaskRaster.dabs([absurd.clamped()], size: (2048, 1536)))
        let drawn = try draw([absurd]).values
        XCTAssertEqual(drawn, try draw([absurd.clamped()]).values)
        XCTAssertTrue(drawn.contains(1))
        // Huge but finite points must not trap either.
        _ = try draw([BrushStroke(points: [-1e300, 0.5, 1e300, 0.5, 1e308, -1e308])])
    }
}
