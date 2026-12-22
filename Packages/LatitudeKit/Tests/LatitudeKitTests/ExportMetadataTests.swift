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
    func testTheFilmTheCamerasNumbersAndThePlaceAreWrittenAndThePlaceCanBeLeftOut() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory(), out = try temporaryDirectory(), gpu = try GPU.shared()
        let store = try NegativeStore(root: root)
        var n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        n.place = Place(latitude: -33.8568, longitude: 151.2153, altitude: 4, accuracy: 8, at: ISO8601DateFormatter().date(from: "2026-12-03T10:20:30Z")!)
        XCTAssertNil(Place(latitude: .nan, longitude: 0, at: Date())); XCTAssertNil(Place(latitude: 91, longitude: 0, at: Date()))
        XCTAssertEqual(try JSONDecoder().decode(Negative.self, from: JSONEncoder().encode(n)).place, n.place)
        try await store.add(n, files: [.processed: try ProcessedNegativeTests.greyHEIF(119, in: src)])
        var meta = CaptureMetadata(shotAt: Date(), model: "iPhone Duo")
        meta.readTags(["ExposureBiasValue": -0.7, "Flash": 16, "FocalLenIn35mmFilm": 24, "MeteringMode": 5, "WhiteBalance": 1, "ExposureProgram": 2, "BrightnessValue": 3, "LensMake": "Apple", "MakerNote": 3])
        XCTAssertEqual(meta.numbers, ["ExposureBiasValue": -0.7, "Flash": 16, "FocalLenIn35mmFilm": 24, "MeteringMode": 5, "WhiteBalance": 1, "ExposureProgram": 2, "BrightnessValue": 3])
        meta.film = "Harvest 200, 80%"; meta.place = n.place
        let exporter = Exporter(developer: try Developer(gpu: gpu, store: store), gpu: gpu)
        for (keep, options) in [(true, ExportOptions.web), (false, .web), (true, .wideColour), (true, .hdrExport), (true, .print)] {
            var options = options; options.place = keep
            let url = out.appendingPathComponent("\(UUID().uuidString).\(options.format == .jpeg ? "jpg" : options.format == .tiff16 ? "tif" : "heic")")
            _ = try await exporter.export(n.id, source: .processed, options: options, to: url, metadata: meta)
            let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithURL(url as CFURL, nil)!, 0, nil) as? [CFString: Any])
            let exif = try XCTUnwrap(props[kCGImagePropertyExifDictionary] as? [CFString: Any]), what = "\(options.format) hdr \(options.hdr)"
            XCTAssertEqual(exif[kCGImagePropertyExifExposureBiasValue] as? Double ?? 0, -0.7, accuracy: 0.001, what)
            XCTAssertEqual(exif[kCGImagePropertyExifFocalLenIn35mmFilm] as? Int, 24, what); XCTAssertEqual(exif[kCGImagePropertyExifFlash] as? Int, 16, what)
            XCTAssertEqual(exif[kCGImagePropertyExifPixelXDimension] as? Int, props[kCGImagePropertyPixelWidth] as? Int, what); XCTAssertNotNil(exif[kCGImagePropertyExifPixelYDimension], what)
            for (tag, n) in meta.numbers { XCTAssertEqual((exif[tag as CFString] as? NSNumber)?.doubleValue ?? .nan, n, accuracy: 0.001, "\(tag) \(what)") }
            XCTAssertEqual(exif[kCGImagePropertyExifUserComment] as? String, "Film: Harvest 200, 80%", what)
            let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any]
            guard keep else { XCTAssertNil(gps?[kCGImagePropertyGPSLatitude], what); continue }
            XCTAssertEqual(gps?[kCGImagePropertyGPSLatitude] as? Double ?? 0, 33.8568, accuracy: 0.0001, what); XCTAssertEqual(gps?[kCGImagePropertyGPSLatitudeRef] as? String, "S", what)
            XCTAssertEqual(gps?[kCGImagePropertyGPSLongitude] as? Double ?? 0, 151.2153, accuracy: 0.0001, what); XCTAssertEqual(gps?[kCGImagePropertyGPSLongitudeRef] as? String, "E", what)
        }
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
