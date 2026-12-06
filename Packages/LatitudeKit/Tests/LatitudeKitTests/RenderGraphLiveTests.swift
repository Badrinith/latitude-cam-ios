import XCTest
import Metal
import CoreGraphics
@testable import LatitudeKit

final class RenderGraphLiveTests: XCTestCase {
    private func flat(_ v: Float, _ w: Int, _ h: Int) throws -> MTLTexture {
        let gpu = try GPU.shared(), t = try gpu.texture(width: w, height: h)
        var px = [Float16](repeating: 0, count: w * h * 4)
        for i in 0..<(w * h) { px[i*4] = Float16(v); px[i*4+1] = Float16(v); px[i*4+2] = Float16(v); px[i*4+3] = 1 }
        px.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8) }
        return t
    }
    private func run(_ g: RenderGraph, _ gpu: GPU, _ src: MTLTexture, _ recipe: Recipe, into t: MTLTexture, grain: Bool = true) throws {
        let cb = try XCTUnwrap(gpu.queue.makeCommandBuffer())
        try g.encode(src, fullSize: CGSize(width: src.width, height: src.height), recipe: recipe, into: t, on: cb, grain: grain)
        cb.commit(); cb.waitUntilCompleted()
    }
    func testEncodeMatchesRenderAtTheSameSize() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu), src = try flat(0.3, 64, 48)
        var r = Recipe.neutral; r.exposure = 0.5; r.film.grain = 1
        let a = gpu.read(try g.render(LinearImage(texture: src, fullSize: CGSize(width: 64, height: 48)), recipe: r))
        let t = try gpu.texture(width: 64, height: 48); try run(g, gpu, src, r, into: t)
        XCTAssertEqual(gpu.read(t), a)
    }
    func testEncodeReturnsBeforeTheWorkIsDone() throws {
        // It must not wait: the buffer is still uncommitted when encode returns.
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu), src = try flat(0.18, 32, 32), t = try gpu.texture(width: 32, height: 32)
        let cb = try XCTUnwrap(gpu.queue.makeCommandBuffer())
        try g.encode(src, fullSize: CGSize(width: 32, height: 32), recipe: .neutral, into: t, on: cb)
        XCTAssertEqual(cb.status, .notEnqueued)
        cb.commit(); cb.waitUntilCompleted()
        XCTAssertEqual(cb.status, .completed)
    }
    func testASmallerTargetGetsTheSamePictureScaledDown() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu), src = try flat(0.18, 128, 96)
        var r = Recipe.neutral; r.film.grain = 0
        let t = try gpu.texture(width: 64, height: 48); try run(g, gpu, src, r, into: t, grain: false)
        let px = gpu.read(t), full = gpu.read(try g.render(LinearImage(texture: src, fullSize: CGSize(width: 128, height: 96)), recipe: r, grain: false))
        XCTAssertEqual(px.count, 64 * 48 * 4)
        XCTAssertEqual(px[0], full[0], accuracy: 0.002)
        XCTAssertEqual(px[(47 * 64 + 63) * 4], full[0], accuracy: 0.002)
    }
    func testAnEightBitTargetIsWritten() throws {
        // The screen's drawable is 8-bit BGRA, not half-float.
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu), src = try flat(0.18, 32, 32)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 32, height: 32, mipmapped: false)
        d.usage = [.shaderWrite, .shaderRead]; d.storageMode = .shared
        let t = try XCTUnwrap(gpu.device.makeTexture(descriptor: d))
        var r = Recipe.neutral; r.film.grain = 0
        try run(g, gpu, src, r, into: t, grain: false)
        var out = [UInt8](repeating: 0, count: 32 * 32 * 4)
        t.getBytes(&out, bytesPerRow: 32 * 4, from: MTLRegionMake2D(0, 0, 32, 32), mipmapLevel: 0)
        XCTAssertEqual(Double(out[1]) / 255, 0.4614, accuracy: 0.01)   // green: mid grey through the sRGB curve
        XCTAssertEqual(out[0], out[2])                                  // blue equals red: channels are not swapped on a grey
        XCTAssertEqual(out[3], 255)
    }
}
