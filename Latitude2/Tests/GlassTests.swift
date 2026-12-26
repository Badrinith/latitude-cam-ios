import LatitudeKit
import Metal
import XCTest
@testable import Latitude2

final class GlassTests: XCTestCase {
    func testItOpensUnderTheFingerAndClosesOnTheFilmItIsLetGoOver() {
        var m = GlassMotion(at: 2)
        XCTAssertTrue(m.isStill); XCTAssertEqual(m.parted, 0)
        for i in 1...30 { m.step(1 / 60, to: 2 + Double(i) / 50, held: true) }
        XCTAssertEqual(m.at, 2.6, accuracy: 0.001); XCTAssertGreaterThan(m.open, 0.8)
        XCTAssertEqual(m.films(of: 24).first, 2); XCTAssertEqual(m.films(of: 24).in, 0.6, accuracy: 0.001)
        var frames = 0
        while !m.isStill, frames < 200 { m.step(1 / 60, to: 3, held: false); frames += 1 }
        XCTAssertLessThan(frames, 120, "closed within two seconds"); XCTAssertEqual(m.at, 3); XCTAssertEqual(m.films(of: 24).first, 3)
        // A photograph opens it a little, and it is over by itself; a push past the last film stays on it.
        m.shoot(); m.step(0.17 - 1 / 60, to: 3, held: false); for _ in 0..<9 { m.step(1 / 60, to: 3, held: false) }
        XCTAssertGreaterThan(m.parted, 0.2)
        for _ in 0..<30 { m.step(1 / 60, to: 3, held: false) }
        XCTAssertTrue(m.isStill)
        XCTAssertEqual(GlassMotion(at: 23.4).films(of: 24).first, 23); XCTAssertEqual(GlassMotion(at: -0.3).films(of: 24).first, 0)
    }

    func testTheHighlightsComeInFirstAndAllAreThereAtTheEnd() {
        for k in 0..<3 { XCTAssertEqual(GlassMotion.slid(0, pane: k), 0); XCTAssertEqual(GlassMotion.slid(1, pane: k), 1) }
        XCTAssertGreaterThan(GlassMotion.slid(0.4, pane: 2), GlassMotion.slid(0.4, pane: 1)); XCTAssertGreaterThan(GlassMotion.slid(0.4, pane: 1), GlassMotion.slid(0.4, pane: 0))
    }

    /// Closed, the three panes put together are the picture itself, so nothing jumps as they open and close.
    @MainActor func testClosedItIsThePictureItself() throws {
        let gpu = try XCTUnwrap(CanisterLayer.gpu), pipes = try XCTUnwrap(GlassView.pipes), w = 64, h = 96
        func texture(_ use: MTLTextureUsage) throws -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
            d.usage = use; d.storageMode = .shared
            return try XCTUnwrap(gpu.device.makeTexture(descriptor: d))
        }
        let film = try texture(.shaderRead), name = try texture(.shaderRead), out = try texture(.renderTarget)
        var bytes = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h { for x in 0..<w { let i = (y * w + x) * 4; bytes[i] = UInt8(x * 4); bytes[i + 1] = UInt8(y * 2); bytes[i + 2] = UInt8((x + y) % 256) } }
        film.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: bytes, bytesPerRow: w * 4)
        let commands = try XCTUnwrap(gpu.queue.makeCommandBuffer()), all = CGRect(x: 0, y: 0, width: w, height: h)
        GlassView.encode(GlassMotion(at: 1), picture: all, stage: all, edge: 20, scale: 1, films: [film, film], names: [(name, 0), (name, 0)], isLinear: false, with: pipes.plain, into: out, on: commands)
        commands.commit(); commands.waitUntilCompleted()
        var seen = [UInt8](repeating: 0, count: bytes.count)
        out.getBytes(&seen, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        for y in 8..<h - 8 { for x in 8..<w - 8 { for c in 0..<4 { let i = (y * w + x) * 4 + c; XCTAssertEqual(Int(seen[i]), Int(bytes[i]), accuracy: 2, "\(x) \(y) \(c)") } } }
    }
}
