import CoreImage
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import LatitudeKit

final class CameraProfileTests: XCTestCase {
    static let swap = [0.0, 1, 0, 1, 0, 0, 0, 0, 1]      // red and green change places; rows sum to 1
    func profile(model: String = "iPhone Test", lens: String = "iPhone Test back camera 6.86mm f/1.78", kind: Source = .sensorRAW,
                 matrix: [Double] = swap) -> CameraProfile {
        CameraProfile(model: model, lens: lens, kind: kind, matrix: matrix, meanDeltaE: 1.8, worstDeltaE: 4.2, shots: 3, fitted: "2026-12-12")
    }

    func testShippedProfilesLoad() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "CameraProfiles", withExtension: "json"))
        XCTAssertEqual(try JSONDecoder().decode([CameraProfile].self, from: Data(contentsOf: url)), [])
        XCTAssertEqual(CameraProfiles.shipped, [])
    }

    func testMalformedShippedEntriesAreDropped() {
        XCTAssertTrue(profile().isValid)
        XCTAssertFalse(profile(matrix: [1, 0, 0, 0, 1, 0, 0, 0]).isValid)
        XCTAssertFalse(profile(matrix: [1, 0, 0, 0, 1, 0, 0, 0, .nan]).isValid)
        XCTAssertFalse(profile(matrix: [1, 0, 0, 0, 1, 0, 0, 0, .infinity]).isValid)
        XCTAssertFalse(profile(kind: .processed).isValid)
    }

    /// The store's layer is the authority: a file given as .proRAW never gets a .sensorRAW profile, and the other way round.
    func testTheStoresLayerDecidesTheKind() throws {
        let u = try fixture("sensor.dng"), gpu = try GPU.shared()
        let f = try RawDecoder(gpu: gpu, profiles: []).open(u)
        let id = try XCTUnwrap(CameraProfiles.identity(f.properties, kind: .sensorRAW))
        let bayer = profile(model: id.model, lens: id.lens, kind: .sensorRAW), pro = profile(model: id.model, lens: id.lens, kind: .proRAW)
        XCTAssertNil(CameraProfiles.profile(for: u, kind: .proRAW, in: [bayer]))
        XCTAssertEqual(CameraProfiles.profile(for: u, kind: .proRAW, in: [bayer, pro]), pro)
        XCTAssertNil(CameraProfiles.profile(for: u, kind: .sensorRAW, in: [pro]))
        XCTAssertNil(CameraProfiles.profile(for: u, kind: .processed, in: [bayer, pro]))
        let d = RawDecoder(gpu: gpu, profiles: [bayer])
        XCTAssertNil(d.profile(for: f, kind: .proRAW))
        XCTAssertEqual(d.profile(for: f, kind: .sensorRAW), bayer)
        XCTAssertNil(d.profile(for: f, kind: .processed))
        // and through the decode: told it is a ProRAW, the Bayer profile does not touch the pixels
        let plain = gpu.read(try RawDecoder(gpu: gpu, profiles: []).decode(u, .init(longEdge: 256, kind: .proRAW)).texture)
        XCTAssertEqual(plain, gpu.read(try d.decode(u, .init(longEdge: 256, kind: .proRAW)).texture))
    }

    func testProfileJSONRoundTripsWithTheKindSpelledAsTheSource() throws {
        let json = #"[{"model":"m","lens":"l","kind":"proRAW","matrix":[1,0,0,0,1,0,0,0,1],"meanDeltaE":1.8,"worstDeltaE":4.2,"shots":3,"fitted":"2026-12-12"}]"#
        let list = try JSONDecoder().decode([CameraProfile].self, from: Data(json.utf8))
        XCTAssertEqual(list.first?.kind, .proRAW)
    }

    func testProfileMatchesExactly() {
        let p = profile(), list = [p]
        XCTAssertEqual(CameraProfiles.profile(model: p.model, lens: p.lens, kind: .sensorRAW, in: list), p)
        XCTAssertNil(CameraProfiles.profile(model: p.model, lens: p.lens + " ", kind: .sensorRAW, in: list))
        XCTAssertNil(CameraProfiles.profile(model: p.model, lens: p.lens, kind: .proRAW, in: list))
        XCTAssertNil(CameraProfiles.profile(model: "iPhone Other", lens: p.lens, kind: .sensorRAW, in: list))
        XCTAssertNil(CameraProfiles.profile(model: p.model, lens: p.lens, kind: .processed, in: list))
        XCTAssertNil(CameraProfiles.profile(model: p.model, lens: p.lens, kind: .sensorRAW, in: []))
    }

    func testIdentityReadsModelLensAndKind() {
        let props: [AnyHashable: Any] = ["{TIFF}": ["Model": "iPhone Duo"], "{Exif}": ["LensModel": "iPhone Duo back camera 6.86mm f/1.78"]]
        XCTAssertEqual(CameraProfiles.identity(props, kind: .proRAW),
                       .init(model: "iPhone Duo", lens: "iPhone Duo back camera 6.86mm f/1.78", kind: .proRAW))
        XCTAssertNil(CameraProfiles.identity(["{TIFF}": ["Model": "iPhone Duo"]], kind: .proRAW))
    }

    /// The matrix multiplies linear P3: out = M * in, on a flat colour, rendered in the decoder's own working space.
    func testProfileIsApplied() throws {
        let space = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!
        let context = CIContext(options: [.workingColorSpace: space, .outputColorSpace: space, .workingFormat: CIFormat.RGBAh])
        let rgb: [Double] = [0.2, 0.5, 0.1]
        let matrix = [0.8, 0.3, -0.1, -0.1, 1.2, -0.1, 0.0, 0.25, 0.75]
        let flat = CIImage(color: CIColor(red: rgb[0], green: rgb[1], blue: rgb[2], alpha: 1, colorSpace: space)!)
            .cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))
        var px = [Float](repeating: 0, count: 16 * 4)
        context.render(profile(matrix: matrix).apply(to: flat), toBitmap: &px, rowBytes: 4 * 16, bounds: CGRect(x: 0, y: 0, width: 4, height: 4),
                       format: .RGBAf, colorSpace: space)
        for c in 0..<3 {
            let expect = (0..<3).reduce(0.0) { $0 + matrix[c * 3 + $1] * rgb[$1] }
            XCTAssertEqual(Double(px[c]), expect, accuracy: 1e-4, "channel \(c)")
        }
        XCTAssertEqual(px[3], 1, accuracy: 1e-6)
    }

    /// With no profile (or none that matches) a decode is bit for bit the same as with the list empty.
    func testNoProfileChangesNothing() throws {
        let u = try fixture("sensor.dng"), gpu = try GPU.shared()
        let plain = gpu.read(try RawDecoder(gpu: gpu, profiles: []).decode(u, .init(longEdge: 256)).texture)
        let other = gpu.read(try RawDecoder(gpu: gpu, profiles: [profile()]).decode(u, .init(longEdge: 256)).texture)
        XCTAssertEqual(plain, other)
        XCTAssertEqual(plain, gpu.read(try RawDecoder(gpu: gpu).decode(u, .init(longEdge: 256)).texture))     // the shipped list is empty
    }

    /// A profile that matches the fixture's own model, lens and kind reaches the decoded pixels, and the filter's properties
    /// give the same identity as the file's metadata does.
    func testADecodeAppliesTheMatchingProfile() throws {
        let u = try fixture("sensor.dng"), gpu = try GPU.shared()
        let base = RawDecoder(gpu: gpu, profiles: [])
        let f = try base.open(u)
        let id = try XCTUnwrap(CameraProfiles.identity(f.properties, kind: f.isLocalToneMapSupported ? .proRAW : .sensorRAW))
        XCTAssertEqual(CameraProfiles.identity(of: u), id)
        let p = profile(model: id.model, lens: id.lens, kind: id.kind)
        XCTAssertEqual(CameraProfiles.profile(for: u, in: [p]), p)
        let plain = gpu.read(try base.decode(u, .init(longEdge: 256)).texture)
        let profiled = gpu.read(try RawDecoder(gpu: gpu, profiles: [p]).decode(u, .init(longEdge: 256)).texture)
        XCTAssertEqual(profiled.count, plain.count)
        var checked = 0, worst: Float = 0
        for i in stride(from: 0, to: plain.count, by: 4) {
            worst = max(worst, abs(profiled[i] - plain[i + 1]), abs(profiled[i + 1] - plain[i]), abs(profiled[i + 2] - plain[i + 2]) )
            checked += 1
        }
        XCTAssertGreaterThan(checked, 0)
        XCTAssertLessThan(worst, 2e-3)          // half-float storage
    }

    /// A HEIF carrying a matching model and lens is still never profiled, whichever kind the profile names.
    func testProcessedFilesAreNeverProfiled() throws {
        let dir = try temporaryDirectory(), url = dir.appendingPathComponent("p.heic")
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 64, space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0.8, green: 0.3, blue: 0.2, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.heic.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, [
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "iPhone Test"],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifLensModel: "iPhone Test back camera 6.86mm f/1.78"],
        ] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let list = [profile(kind: .sensorRAW), profile(kind: .proRAW), profile(kind: .processed)]
        XCTAssertNil(CameraProfiles.profile(for: url, in: list))
        let gpu = try GPU.shared()
        XCTAssertEqual(gpu.read(try RawDecoder(gpu: gpu, profiles: list).decode(url).texture), gpu.read(try RawDecoder(gpu: gpu, profiles: []).decode(url).texture))
    }
}
