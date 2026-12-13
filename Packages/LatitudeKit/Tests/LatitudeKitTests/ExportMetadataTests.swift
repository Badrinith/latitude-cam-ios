import XCTest
import ImageIO
@testable import LatitudeKit

final class ExportMetadataTests: XCTestCase {
    func testTheExportedHEIFCarriesTheCapture() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory(), out = try temporaryDirectory(), gpu = try GPU.shared()
        let store = try NegativeStore(root: root)
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: try ProcessedNegativeTests.greyHEIF(119, in: src)])
        let shot = ISO8601DateFormatter().date(from: "2026-12-03T10:20:30Z")!
        let meta = CaptureMetadata(shotAt: shot, timeZone: TimeZone(secondsFromGMT: 0)!, exposureSeconds: 1.0 / 125, iso: 400,
                                   fNumber: 1.78, focalLengthMM: 6.86, lensModel: "iPhone Duo back camera", model: "iPhone Duo")
        let url = out.appendingPathComponent("a.heic")
        _ = try await Exporter(developer: try Developer(gpu: gpu, store: store), gpu: gpu)
            .export(n.id, source: .processed, format: .heif10, to: url, metadata: meta)
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithURL(url as CFURL, nil)!, 0, nil) as? [CFString: Any])
        let exif = try XCTUnwrap(props[kCGImagePropertyExifDictionary] as? [CFString: Any])
        let tiff = try XCTUnwrap(props[kCGImagePropertyTIFFDictionary] as? [CFString: Any])
        XCTAssertEqual(exif[kCGImagePropertyExifDateTimeOriginal] as? String, "2026:12:03 10:20:30")
        XCTAssertEqual(exif[kCGImagePropertyExifExposureTime] as? Double ?? 0, 0.008, accuracy: 1e-6)
        XCTAssertEqual((exif[kCGImagePropertyExifISOSpeedRatings] as? [Int])?.first, 400)
        XCTAssertEqual(exif[kCGImagePropertyExifFNumber] as? Double ?? 0, 1.78, accuracy: 0.001)
        XCTAssertEqual(tiff[kCGImagePropertyTIFFSoftware] as? String, "Film-Prograph")
        XCTAssertEqual(tiff[kCGImagePropertyTIFFModel] as? String, "iPhone Duo")
        XCTAssertEqual((props[kCGImagePropertyOrientation] as? Int) ?? 1, 1)
    }
    func testNoMetadataMeansNoMadeUpValues() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory(), out = try temporaryDirectory(), gpu = try GPU.shared()
        let store = try NegativeStore(root: root)
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: try ProcessedNegativeTests.greyHEIF(119, in: src)])
        let url = out.appendingPathComponent("b.heic")
        _ = try await Exporter(developer: try Developer(gpu: gpu, store: store), gpu: gpu).export(n.id, source: .processed, to: url)
        let props = CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithURL(url as CFURL, nil)!, 0, nil) as? [CFString: Any] ?? [:]
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        XCTAssertNil(exif[kCGImagePropertyExifISOSpeedRatings]); XCTAssertNil(exif[kCGImagePropertyExifExposureTime])
    }
}
