import AVFoundation
import CoreImage
import ImageIO
import XCTest
@testable import LatitudeKit

/// The depth layer the camera saves at the shutter (plan 7B, Task 3, call 2).
final class DepthFileTests: XCTestCase {
    /// A disparity map as the camera hands it over: `width` × `height` Float32, from a buffer of `kCVPixelFormatType_DisparityFloat32`.
    private func depth(_ width: Int, _ height: Int, _ value: (Int, Int) -> Float) throws -> AVDepthData {
        var values = [Float](repeating: 0, count: width * height)
        for y in 0..<height { for x in 0..<width { values[y * width + x] = value(x, y) } }
        let description: [CFString: Any] = [kCGImagePropertyPixelFormat: kCVPixelFormatType_DisparityFloat32,
                                            kCGImagePropertyWidth: width, kCGImagePropertyHeight: height,
                                            kCGImagePropertyBytesPerRow: width * 4]
        let info: [CFString: Any] = [kCGImageAuxiliaryDataInfoData: values.withUnsafeBytes { Data($0) } as CFData,
                                     kCGImageAuxiliaryDataInfoDataDescription: description,
                                     kCGImageAuxiliaryDataInfoMetadata: CGImageMetadataCreateMutable()]
        return try AVDepthData(fromDictionaryRepresentation: info)
    }

    /// The written file's single Float32 channel, row by row.
    private func read(_ url: URL) throws -> (width: Int, height: Int, values: [Float]) {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(image.bitsPerComponent, 32)
        XCTAssertEqual(image.bitsPerPixel, 32, "one channel")
        XCTAssertTrue(image.bitmapInfo.contains(.floatComponents))
        let data = try XCTUnwrap(image.dataProvider?.data) as Data
        var values: [Float] = []
        for y in 0..<image.height {
            values += data.withUnsafeBytes { raw in
                (0..<image.width).map { x in raw.loadUnaligned(fromByteOffset: y * image.bytesPerRow + x * 4, as: Float.self) }
            }
        }
        return (image.width, image.height, values)
    }

    /// Tag 6 ("right, top") means the stored rows run down the picture's right side and the stored columns run along its top:
    /// the upright picture is the stored one turned 90° clockwise. Turned clockwise, stored (x, y) in a 64 × 48 map lands at
    /// (x′, y′) = (47 − y, x) in the upright 48 × 64 map: the stored left edge becomes the top, the stored top edge the right.
    /// So a near top-left quadrant (x < 32, y < 24) is the near top-right quadrant (y′ < 32, x′ ≥ 24); a transpose or a
    /// counter-clockwise turn would put it elsewhere.
    func testDepthLayerIsUpright() throws {
        let near: Float = 2, far: Float = 0.5     // disparity: larger is nearer
        let map = try depth(64, 48) { x, y in x < 32 && y < 24 ? near : far }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("depth-\(UUID().uuidString).tiff")
        defer { try? FileManager.default.removeItem(at: url) }
        try DepthFile.write(map, orientation: .right, to: url)
        let back = try read(url)
        XCTAssertEqual(back.width, 48); XCTAssertEqual(back.height, 64)
        for y in 0..<64 {
            for x in 0..<48 {
                XCTAssertEqual(back.values[y * 48 + x], y < 32 && x >= 24 ? near : far, accuracy: 1e-4, "(\(x), \(y))")
            }
        }
    }

    /// Depth already upright keeps its shape, and its values exactly as Float32.
    func testUprightDepthKeepsItsValues() throws {
        let map = try depth(8, 6) { x, y in Float(x + y * 8) / 48 + 0.25 }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("depth-\(UUID().uuidString).tiff")
        defer { try? FileManager.default.removeItem(at: url) }
        try DepthFile.write(map, orientation: .up, to: url)
        let back = try read(url)
        XCTAssertEqual(back.width, 8); XCTAssertEqual(back.height, 6)
        for i in 0..<48 { XCTAssertEqual(back.values[i], Float(i) / 48 + 0.25, accuracy: 1e-4) }
    }
}
