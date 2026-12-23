import XCTest
import Metal
import CoreGraphics
@testable import LatitudeKit

final class FrameLineariserTests: XCTestCase {
    private func bgra(_ b: UInt8, _ g: UInt8, _ r: UInt8, _ w: Int = 16, _ h: Int = 16) throws -> MTLTexture {
        let gpu = try GPU.shared(), d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.shaderRead]; d.storageMode = .shared
        let t = try XCTUnwrap(gpu.device.makeTexture(descriptor: d))
        var px = [UInt8](); px.reserveCapacity(w * h * 4); for _ in 0..<(w * h) { px += [b, g, r, 255] }
        t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: px, bytesPerRow: w * 4)
        return t
    }
    private func lin(_ src: MTLTexture, _ c: FrameColour) throws -> [Float] {
        let gpu = try GPU.shared(), out = try gpu.texture(width: src.width, height: src.height)
        let cb = try XCTUnwrap(gpu.queue.makeCommandBuffer())
        try FrameLineariser(gpu: gpu).encode(src, colour: c, into: out, on: cb)
        cb.commit(); cb.waitUntilCompleted()
        return gpu.read(out)
    }
    func testBlackIsZeroAndMidGreyIsPointOneEight() throws {
        XCTAssertEqual(try lin(try bgra(0, 0, 0), .sRGB)[0], 0, accuracy: 0.001)
        let g = try lin(try bgra(119, 119, 119), .sRGB)
        XCTAssertEqual(g[0], 0.18, accuracy: 0.01); XCTAssertEqual(g[1], 0.18, accuracy: 0.01); XCTAssertEqual(g[2], 0.18, accuracy: 0.01)
    }
    /// The live picture was foggy: a second tone curve flattened frames the camera had already developed.
    func testANeutralDevelopShowsTheCameraFrameAsItCame() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu)
        var neutral = Recipe.neutral; neutral.film.grain = 0
        let colours: [SIMD3<UInt8>] = [8, 40, 119, 200, 250].map { SIMD3(repeating: $0) }
            + [SIMD3(250, 190, 120), SIMD3(255, 224, 180), SIMD3(120, 190, 250), SIMD3(230, 30, 20), SIMD3(20, 60, 230), SIMD3(255, 255, 0), SIMD3(70, 45, 35)]
        for v in colours {
            let src = try bgra(v.z, v.y, v.x), linear = try gpu.texture(width: src.width, height: src.height)
            let cb = try XCTUnwrap(gpu.queue.makeCommandBuffer())
            try FrameLineariser(gpu: gpu).encode(src, colour: .displayP3, into: linear, on: cb)
            cb.commit(); cb.waitUntilCompleted()
            let shown = gpu.read(try graph.render(LinearImage(texture: linear, fullSize: CGSize(width: 16, height: 16)), recipe: neutral))
            for i in 0..<3 { XCTAssertEqual(shown[i], Float(v[i]) / 255, accuracy: 0.006, "frame colour \(v) channel \(i)") }
        }
    }
    func testItRisesWithTheInput() throws {
        var last: Float = -1
        for v in stride(from: 0, through: 255, by: 15) {
            let x = try lin(try bgra(UInt8(v), UInt8(v), UInt8(v)), .sRGB)[1]
            XCTAssertGreaterThan(x, last); last = x
        }
    }
    func testSRGBRedLandsInsideP3AndP3RedStaysPure() throws {
        let s = try lin(try bgra(0, 0, 255), .sRGB)
        // P3 display values 0.82, 0.03, 0.02, taken back through the inverse of the develop pass's display curve.
        XCTAssertEqual(s[0], 0.90, accuracy: 0.03); XCTAssertEqual(s[1], 0.054, accuracy: 0.02); XCTAssertEqual(s[2], 0.034, accuracy: 0.02)
        let p = try lin(try bgra(0, 0, 255), .displayP3)
        XCTAssertGreaterThan(p[0], 0.9); XCTAssertEqual(p[1], 0, accuracy: 0.01); XCTAssertEqual(p[2], 0, accuracy: 0.01)
    }
    func testADifferentSizeTargetIsFilled() throws {
        let gpu = try GPU.shared(), src = try bgra(119, 119, 119, 64, 48), out = try gpu.texture(width: 32, height: 24)
        let cb = try XCTUnwrap(gpu.queue.makeCommandBuffer())
        try FrameLineariser(gpu: gpu).encode(src, colour: .sRGB, into: out, on: cb)
        cb.commit(); cb.waitUntilCompleted()
        let px = gpu.read(out)
        XCTAssertEqual(px[0], 0.18, accuracy: 0.01); XCTAssertEqual(px[(23 * 32 + 31) * 4], 0.18, accuracy: 0.01)
    }

    /// Codes from Apple's published curve: 0.488 is mid grey, and highlights keep their light far past white. Then a full-range colour.
    func testAppleLogIsTheScenesOwnLight() throws {
        let gpu = try GPU.shared()
        func plane(_ v: [UInt16], _ format: MTLPixelFormat) throws -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: 8, height: 8, mipmapped: false); d.usage = .shaderRead; d.storageMode = .shared
            let t = try XCTUnwrap(gpu.device.makeTexture(descriptor: d)), px = (0..<64).flatMap { _ in v.map { $0 << 6 } }
            t.replace(region: MTLRegionMake2D(0, 0, 8, 8), mipmapLevel: 0, withBytes: px, bytesPerRow: 8 * 2 * v.count)
            return t
        }
        func light(_ y: UInt16, _ cb: UInt16 = 512, _ cr: UInt16 = 512, _ colour: FrameColour = .appleLog) throws -> [Float] {
            let out = try gpu.texture(width: 8, height: 8), work = try XCTUnwrap(gpu.queue.makeCommandBuffer())
            try FrameLineariser(gpu: gpu).encodeLog(luma: plane([y], .r16Unorm), chroma: plane([cb, cr], .rg16Unorm), colour: colour, into: out, on: work)
            work.commit(); work.waitUntilCompleted()
            return Array(gpu.read(out).prefix(3))
        }
        for colour in [FrameColour.appleLog, .appleLog2] {
            for (code, want, near) in [(196, 0.0, 0.002), (491, 0.18, 0.004), (721, 1.57, 0.03), (940, 12.0, 0.2)] as [(UInt16, Float, Float)] {
                for c in try light(code, 512, 512, colour) { XCTAssertEqual(c, want, accuracy: near, "code \(code)") }
            }
        }
        // Y' 0.488, Cb 0.05, Cr -0.04: Rec. 2020 light 0.108, 0.203, 0.396 before it is brought to P3.
        let c = try light(491, 557, 476)
        XCTAssertLessThan(c[0], c[1]); XCTAssertLessThan(c[1], c[2])
        XCTAssertEqual(c[0], 0.0629, accuracy: 0.002); XCTAssertEqual(c[1], 0.2068, accuracy: 0.002); XCTAssertEqual(c[2], 0.3986, accuracy: 0.004)
    }
}
