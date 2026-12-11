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
