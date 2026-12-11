import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import LatitudeKit

final class ProcessedNegativeTests: XCTestCase {
    /// A flat sRGB HEIF of the given grey, `w`×`h`, written to a temporary file.
    static func greyHEIF(_ v: UInt8, w: Int = 64, h: Int = 48, in dir: URL) throws -> URL {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(colorSpace: cs, components: [CGFloat(v) / 255, CGFloat(v) / 255, CGFloat(v) / 255, 1])!)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let url = dir.appendingPathComponent("grey-\(v).heic")
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.heic.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }
    /// A processed still's tile is the same pixels as that part of the whole frame: the curve undo runs per pixel, the right way up.
    /// A gradient running both ways, so a flipped or shifted tile shows.
    func testAProcessedTileMatchesTheWholeFrame() throws {
        let w = 640, h = 480, cs = CGColorSpace(name: CGColorSpace.sRGB)!
        var bytes = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h { for x in 0..<w {
            bytes[(y * w + x) * 4] = UInt8(x * 255 / (w - 1)); bytes[(y * w + x) * 4 + 1] = UInt8(y * 255 / (h - 1)); bytes[(y * w + x) * 4 + 2] = 60
        } }
        let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let url = try temporaryDirectory().appendingPathComponent("gradient.png")   // lossless, so the gradient is exact
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let gpu = try GPU.shared(), d = RawDecoder(gpu: gpu)
        let whole = gpu.read(try d.decode(url).texture)
        let region = CGRect(x: 96, y: 64, width: 256, height: 128)
        let tile = gpu.read(try d.decode(url, region: region).texture)
        var worst: Float = 0
        for y in 0..<Int(region.height) { for x in 0..<Int(region.width) { for c in 0..<3 {
            let a = whole[((Int(region.minY) + y) * w + Int(region.minX) + x) * 4 + c], b = tile[(y * Int(region.width) + x) * 4 + c]
            worst = max(worst, abs(a - b))
        } } }
        XCTAssertLessThan(worst, 0.002)
        // The top-left of the tile is dark red and dark green, as the file's (96, 64) is: not flipped.
        XCTAssertLessThan(tile[1], whole[((h - 1) * w + 96) * 4 + 1])
    }
    func testAProcessedFileDecodesToLinearLight() throws {
        let dir = try temporaryDirectory(), url = try Self.greyHEIF(119, in: dir)
        let img = try RawDecoder(gpu: try .shared()).decode(url, .init(longEdge: 64))
        let px = try GPU.shared().read(img.texture)
        XCTAssertEqual(px[1], 0.18, accuracy: 0.02)                          // sRGB 119 is linear 0.18
        XCTAssertEqual(px[0], px[2], accuracy: 0.01)                         // neutral stays neutral
        XCTAssertEqual(img.fullSize, CGSize(width: 64, height: 48))
    }
    func testAProcessedNegativeDevelopsThroughTheStore() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory(), gpu = try GPU.shared()
        let store = try NegativeStore(root: root)
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: try Self.greyHEIF(119, in: src)])
        let dev = try Developer(gpu: gpu, store: store)
        let size = try await dev.fullSize(n.id, source: .processed); XCTAssertEqual(size, CGSize(width: 64, height: 48))
        var noGrain = Recipe.neutral; noGrain.film.grain = 0
        let mid = gpu.read(try await dev.preview(n.id, recipe: noGrain, source: .processed, longEdge: 64))
        XCTAssertGreaterThan(mid[1], 0.2); XCTAssertEqual(mid[0], mid[2], accuracy: 0.02)
    }
    /// The camera's processed frame already has its tone curve, so with the neutral recipe a grey comes back as it went in,
    /// as it does in the viewfinder; not only mid grey, which the develop curve leaves alone. Whole frame and tile alike.
    func testAProcessedNegativeKeepsItsGreysWithTheNeutralRecipe() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory(), gpu = try GPU.shared()
        let store = try NegativeStore(root: root), dev = try Developer(gpu: gpu, store: store)
        var noGrain = Recipe.neutral; noGrain.film.grain = 0
        var off: [String] = []
        for v: UInt8 in [20, 40, 245, 255] {
            let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
            try await store.add(n, files: [.processed: try Self.greyHEIF(v, in: src)])
            let whole = gpu.read(try await dev.preview(n.id, recipe: noGrain, source: .processed, longEdge: 64))[1] * 255
            let tile = gpu.read(try await dev.tile(n.id, recipe: noGrain, source: .processed, region: CGRect(x: 16, y: 16, width: 16, height: 16)))[1] * 255
            for (name, out) in [("whole", whole), ("tile", tile)] where abs(out - Float(v)) > 2 { off.append("\(name) \(v) -> \(out)") }
        }
        XCTAssertEqual(off, [])
    }
    func testOldRecordsWithoutTheProcessedLayerStillLoad() throws {
        let json = #"{"id":"6B0B9E6A-4F0B-4C64-9B39-6C8E4D1D6A10","rollID":"6B0B9E6A-4F0B-4C64-9B39-6C8E4D1D6A11","shotAt":0,"layers":["sensorRAW"]}"#
        let n = try JSONDecoder().decode(Negative.self, from: Data(json.utf8))
        XCTAssertEqual(n.layers, [.sensorRAW])
    }
}
