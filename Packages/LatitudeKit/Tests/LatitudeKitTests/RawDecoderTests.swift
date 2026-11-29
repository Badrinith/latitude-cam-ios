import XCTest
import Metal
import CoreGraphics
import CoreImage
@testable import LatitudeKit

final class RawDecoderTests: XCTestCase {
    func testNonRawFileIsUnreadableNotACrash() throws {
        let dir = try temporaryDirectory(), u = dir.appendingPathComponent("fake.dng")
        try Data("this is not a raw file".utf8).write(to: u)
        XCTAssertThrowsError(try RawDecoder(gpu: .shared()).decode(u)) { XCTAssertEqual($0 as? RawError, .unreadable) }
    }
    func testTruncatedRawIsUnreadable() throws {
        let real = try fixture("sensor.dng"), dir = try temporaryDirectory(), u = dir.appendingPathComponent("cut.dng")
        try Data(contentsOf: real).prefix(4096).write(to: u)
        XCTAssertThrowsError(try RawDecoder(gpu: .shared()).decode(u)) { XCTAssertEqual($0 as? RawError, .unreadable) }
    }
    func testDecodeGivesARealPictureAtTheAskedSize() throws {
        let gpu = try GPU.shared(), img = try RawDecoder(gpu: gpu).decode(try fixture("sensor.dng"), .init(longEdge: 512))
        XCTAssertEqual(max(img.width, img.height), 512)
        let px = gpu.read(img.texture)
        XCTAssertFalse(px.contains { $0.isNaN })
        XCTAssertGreaterThan(px.max() ?? 0, 0.05)          // not a blank frame
        XCTAssertEqual(img.fullSize.width / img.fullSize.height, CGFloat(img.width) / CGFloat(img.height), accuracy: 0.01)
    }
    func testTurnedPhoneComesOutUpright() throws {
        let d = RawDecoder(gpu: try .shared())
        let upright = try d.decode(try fixture("sensor.dng"), .init(longEdge: 256))
        let turned = try d.decode(try fixture("sensor-turned.dng"), .init(longEdge: 256))
        XCTAssertGreaterThan(upright.height, upright.width)   // shot upright: taller than wide
        XCTAssertGreaterThan(turned.width, turned.height)     // shot on its side: wider than tall
    }
    func testRegionMatchesTheSamePartOfTheWholeImage() throws {
        let gpu = try GPU.shared(), d = RawDecoder(gpu: gpu), u = try fixture("sensor.dng")
        let whole = try d.decode(u)
        let tile = try d.decode(u, region: CGRect(x: 256, y: 512, width: 64, height: 64))
        let a = gpu.read(whole.texture), b = gpu.read(tile.texture)
        for y in 0..<64 { for x in 0..<64 { for c in 0..<3 {
            XCTAssertEqual(a[((512 + y) * whole.width + 256 + x) * 4 + c], b[(y * 64 + x) * 4 + c], accuracy: 0.002)
        } } }
    }
    func testProRawDecodesThroughTheSamePath() throws {
        let img = try RawDecoder(gpu: try .shared()).decode(try fixture("proraw.dng"), .init(longEdge: 512))
        XCTAssertEqual(max(img.width, img.height), 512)
    }
    /// The only fixture-free check of the decoder's last step: Core Image's top must land in the texture's first row.
    func testRenderPutsTheTopOfThePictureInTheFirstRow() throws {
        let gpu = try GPU.shared(), p3 = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!
        let red = CIImage(color: CIColor(red: 1, green: 0, blue: 0, colorSpace: p3)!).cropped(to: CGRect(x: 0, y: 2, width: 4, height: 2))
        let blue = CIImage(color: CIColor(red: 0, green: 0, blue: 1, colorSpace: p3)!).cropped(to: CGRect(x: 0, y: 0, width: 4, height: 2))
        let img = try RawDecoder(gpu: gpu).render(red.composited(over: blue), size: CGSize(width: 4, height: 4), fullSize: .zero)
        let px = gpu.read(img.texture)
        XCTAssertEqual(px[0], 1, accuracy: 0.01)                 // top row red
        XCTAssertEqual(px[2], 0, accuracy: 0.01)
        XCTAssertEqual(px[(3 * 4) * 4 + 2], 1, accuracy: 0.01)   // bottom row blue
        XCTAssertGreaterThanOrEqual(gpu.largestEdgeRequested, 4)  // went through GPU.texture
    }
}
