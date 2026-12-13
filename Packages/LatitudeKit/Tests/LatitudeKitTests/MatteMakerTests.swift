import AVFoundation
import CoreGraphics
import ImageIO
import Metal
import Synchronization
import UniformTypeIdentifiers
import XCTest
@testable import LatitudeKit

/// Making the Subject and Depth mattes (plan 7B, Task 4, calls 3 and 5).
final class MatteMakerTests: XCTestCase {
    /// A finder that hands back `answer(input)` and keeps the size of every picture it was given.
    final class FakeFinder: SubjectFinder {
        let inputs = Mutex<[CGSize]>([])
        let answer: @Sendable (CGImage) -> CGImage?
        init(_ answer: @escaping @Sendable (CGImage) -> CGImage?) { self.answer = answer }
        func matte(of image: CGImage) async throws -> CGImage? {
            inputs.withLock { $0.append(CGSize(width: image.width, height: image.height)) }
            return answer(image)
        }
        var calls: Int { inputs.withLock { $0.count } }
    }

    private func maker(_ finder: SubjectFinder, store: NegativeStore) throws -> MatteMaker {
        let gpu = try GPU.shared()
        return MatteMaker(gpu: gpu, store: store, developer: try Developer(gpu: gpu, store: store), finder: finder)
    }

    /// A stored processed negative `w` × `h`, with `recipe`.
    private func negative(_ store: NegativeStore, w: Int, h: Int, recipe: Recipe = .neutral, depth: URL? = nil) async throws -> Negative {
        var files: [Layer: URL] = [.processed: try ProcessedNegativeTests.greyHEIF(119, w: w, h: h, in: try temporaryDirectory())]
        files[.depth] = depth
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: recipe, layers: Set(files.keys), processed: true, photosAssetID: nil)
        try await store.add(n, files: files)
        return try await store.negative(n.id)
    }

    /// A single-channel Float32 picture.
    private static func floatGrey(_ w: Int, _ h: Int, _ f: (Int, Int) -> Float) -> CGImage {
        var v = [Float](repeating: 0, count: w * h)
        for y in 0..<h { for x in 0..<w { v[y * w + x] = f(x, y) } }
        let info = CGBitmapInfo(rawValue: CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.none.rawValue)
        return CGImage(width: w, height: h, bitsPerComponent: 32, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.linearGray)!,
                       bitmapInfo: info, provider: CGDataProvider(data: v.withUnsafeBytes { Data($0) } as CFData)!, decode: nil,
                       shouldInterpolate: false, intent: .defaultIntent)!
    }

    /// A matte's values, row by row, top first.
    private func values(_ t: MTLTexture) -> [Float] {
        XCTAssertEqual(t.pixelFormat, .r16Float)
        var h = [Float16](repeating: 0, count: t.width * t.height)
        h.withUnsafeMutableBytes { t.getBytes($0.baseAddress!, bytesPerRow: t.width * 2, from: MTLRegionMake2D(0, 0, t.width, t.height), mipmapLevel: 0) }
        return h.map(Float.init)
    }

    /// Disparity as the camera hands it over.
    private func disparity(_ w: Int, _ h: Int, _ f: (Int, Int) -> Float) throws -> AVDepthData {
        var v = [Float](repeating: 0, count: w * h)
        for y in 0..<h { for x in 0..<w { v[y * w + x] = f(x, y) } }
        let description: [CFString: Any] = [kCGImagePropertyPixelFormat: kCVPixelFormatType_DisparityFloat32,
                                            kCGImagePropertyWidth: w, kCGImagePropertyHeight: h, kCGImagePropertyBytesPerRow: w * 4]
        return try AVDepthData(fromDictionaryRepresentation: [kCGImageAuxiliaryDataInfoData: v.withUnsafeBytes { Data($0) } as CFData,
                                                              kCGImageAuxiliaryDataInfoDataDescription: description,
                                                              kCGImageAuxiliaryDataInfoMetadata: CGImageMetadataCreateMutable()])
    }

    // MARK: depth (call 3)

    func testDepthNormalises() async throws {
        let store = try NegativeStore(root: try temporaryDirectory()), m = try maker(FakeFinder { _ in nil }, store: store)
        let url = try temporaryDirectory().appendingPathComponent("depth.tiff")
        // 0...199 along the rows, one hole (NaN) and one infinity: the 1st and 99th percentiles of the finite values are ~2 and ~197.
        try DepthFile.write(try disparity(20, 10) { x, y in
            let i = y * 20 + x
            return i == 5 ? .nan : i == 6 ? .infinity : Float(i)
        }, orientation: .up, to: url)
        let t = try XCTUnwrap(try m.depth(from: url))
        XCTAssertEqual(t.width, 20); XCTAssertEqual(t.height, 10)
        let v = values(t)
        XCTAssertEqual(v[0], 0, "below the 1st percentile")
        XCTAssertEqual(v[199], 1, "above the 99th")
        XCTAssertEqual(v[5], 0, "a hole reads far"); XCTAssertEqual(v[6], 0, "so does infinity")
        XCTAssertEqual(v[100], 0.5, accuracy: 0.02)
        XCTAssertEqual(v[50], 0.25, accuracy: 0.02)
        XCTAssertTrue(v.allSatisfy { $0 >= 0 && $0 <= 1 })
        for i in 8..<199 { XCTAssertGreaterThanOrEqual(v[i], v[i - 1], "\(i)") }
        // Every finite value equal, or none finite: all 0.
        for flat in [{ (_: Int, _: Int) -> Float in 0.7 }, { _, _ in .nan }] {
            try DepthFile.write(try disparity(8, 6, flat), orientation: .up, to: url)
            XCTAssertEqual(values(try XCTUnwrap(try m.depth(from: url))), [Float](repeating: 0, count: 48))
        }
    }

    func testDepthFromAuxiliaryData() async throws {
        let store = try NegativeStore(root: try temporaryDirectory()), m = try maker(FakeFinder { _ in nil }, store: store)
        let dir = try temporaryDirectory()
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 64, height: 48, bitsPerComponent: 8, bytesPerRow: 256, space: cs,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        ctx.setFillColor(gray: 0.5, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
        func heic(_ name: String, depth: AVDepthData?) throws -> URL {
            let url = dir.appendingPathComponent(name)
            let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.heic.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(dest, try XCTUnwrap(ctx.makeImage()), [kCGImagePropertyOrientation: 6] as CFDictionary)
            if let depth {
                var type: NSString?
                let info = try XCTUnwrap(depth.dictionaryRepresentation(forAuxiliaryDataType: &type))
                CGImageDestinationAddAuxiliaryDataInfo(dest, try XCTUnwrap(type) as CFString, info as CFDictionary)
            }
            XCTAssertTrue(CGImageDestinationFinalize(dest))
            return url
        }
        // A Portrait-style photo, stored sideways (tag 6): its near left half lies along the top of the upright picture.
        let portrait = try heic("portrait.heic", depth: try disparity(16, 12) { x, _ in x < 8 ? 2 : 0.5 })
        let t = try XCTUnwrap(try m.depth(from: portrait))
        XCTAssertEqual(t.width, 12); XCTAssertEqual(t.height, 16, "upright")
        let v = values(t)
        for y in 0..<16 { for x in 0..<12 { XCTAssertEqual(v[y * 12 + x], y < 8 ? 1 : 0, "(\(x), \(y))") } }
        // A photo with no depth has no depth matte.
        XCTAssertNil(try m.depth(from: try heic("plain.heic", depth: nil)))
    }

    // MARK: subject (call 5)

    func testSubjectUsesTheFinder() async throws {
        let store = try NegativeStore(root: try temporaryDirectory())
        // The top-left quarter, with values outside 0...1 that the maker must clamp.
        let finder = FakeFinder { image in
            Self.floatGrey(image.width, image.height) { x, y in x < image.width / 2 && y < image.height / 2 ? 1.5 : -0.5 }
        }
        let m = try maker(finder, store: store), n = try await negative(store, w: 640, h: 480)
        let found = try await m.subject(for: n), t = try XCTUnwrap(found)
        // The finder's own size (the 1536 input, as Vision answers), the picture's shape and way up.
        XCTAssertEqual(t.width, 1536); XCTAssertEqual(t.height, 1152)
        let v = values(t)
        for y in stride(from: 0, to: 1152, by: 7) { for x in stride(from: 0, to: 1536, by: 7) {
            XCTAssertEqual(v[y * 1536 + x], x < 768 && y < 576 ? 1 : 0, "(\(x), \(y))")
        } }
    }

    /// The finder sees the picture the right way up: a source bright on top gives a matte bright on top.
    func testSubjectInputIsUpright() async throws {
        let store = try NegativeStore(root: try temporaryDirectory())
        let m = try maker(FakeFinder { $0 }, store: store)        // the input's own brightness, as the matte
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!, w = 640, h = 480
        let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        ctx.setFillColor(gray: 0.05, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(gray: 0.95, alpha: 1); ctx.fill(CGRect(x: 0, y: h / 2, width: w, height: h / 2))     // the top half: y runs up
        let url = try temporaryDirectory().appendingPathComponent("top.heic")
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.heic.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, try XCTUnwrap(ctx.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: url])
        let found = try await m.subject(for: try await store.negative(n.id)), t = try XCTUnwrap(found), v = values(t)
        let half = t.width * t.height / 2
        let top = v[..<half].reduce(0, +) / Float(half), bottom = v[half...].reduce(0, +) / Float(half)
        XCTAssertGreaterThan(top, bottom + 0.5, "top \(top), bottom \(bottom)")
    }

    func testSubjectInputIsFixed() async throws {
        let store = try NegativeStore(root: try temporaryDirectory()), finder = FakeFinder { _ in nil }, m = try maker(finder, store: store)
        var cropped = Recipe.neutral; cropped.crop = Crop(aspect: .square, quarterTurns: 1, straighten: 4)
        cropped.crop.rect = CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.4)
        for recipe in [Recipe.neutral, cropped] {
            let n = try await negative(store, w: 2000, h: 1500, recipe: recipe)
            _ = try await m.subject(for: n)
        }
        XCTAssertEqual(finder.inputs.withLock { $0 }, [CGSize(width: 1536, height: 1152), CGSize(width: 1536, height: 1152)])
    }

    func testNoSubjectIsNil() async throws {
        let store = try NegativeStore(root: try temporaryDirectory()), m = try maker(FakeFinder { _ in nil }, store: store)
        var r = Recipe.neutral; r.masks = [Mask(kind: .subject)]
        let n = try await negative(store, w: 64, h: 48, recipe: r)
        let s = try await m.subject(for: n)
        XCTAssertNil(s)
        let mattes = await m.mattes(for: n, recipe: r)
        XCTAssertNil(mattes.subject); XCTAssertNil(mattes.depth, "no depth layer")
    }

    /// Only a recipe with a Subject mask pays for Vision, and only one with a Depth mask reads the depth layer.
    func testMattesOnlyForTheKindsUsed() async throws {
        let store = try NegativeStore(root: try temporaryDirectory())
        let finder = FakeFinder { image in Self.floatGrey(image.width, image.height) { _, _ in 1 } }, m = try maker(finder, store: store)
        let depth = try temporaryDirectory().appendingPathComponent("depth.tiff")
        try DepthFile.write(try disparity(8, 6) { x, _ in Float(x) }, orientation: .up, to: depth)
        let n = try await negative(store, w: 64, h: 48, depth: depth)
        var r = Recipe.neutral
        r.masks = [Mask(kind: .brightness), Mask(kind: .colour), Mask(kind: .brush)]
        var got = await m.mattes(for: n, recipe: r)
        XCTAssertNil(got.subject); XCTAssertNil(got.depth, "the frame has depth, but no mask reads it"); XCTAssertEqual(finder.calls, 0)
        r.masks.append(Mask(kind: .depth))
        got = await m.mattes(for: n, recipe: r)
        XCTAssertNotNil(got.depth); XCTAssertNil(got.subject); XCTAssertEqual(finder.calls, 0)
        r.masks.append(Mask(kind: .subject))
        got = await m.mattes(for: n, recipe: r)
        XCTAssertNotNil(got.subject); XCTAssertEqual(finder.calls, 1)
    }

    /// Apple's own request, on a bright disc on a dark ground. Skipped where Vision cannot run it or finds nothing.
    func testVisionFinderSmoke() async throws {
        let w = 512, h = 384, cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        ctx.setFillColor(red: 0.1, green: 0.15, blue: 0.2, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(red: 0.95, green: 0.6, blue: 0.2, alpha: 1); ctx.fillEllipse(in: CGRect(x: 156, y: 92, width: 200, height: 200))
        let image = try XCTUnwrap(ctx.makeImage())
        let found: CGImage?
        do { found = try await VisionSubjectFinder().matte(of: image) } catch { throw XCTSkip("Vision cannot run the request here: \(error)") }
        guard let found else { throw XCTSkip("Vision found no subject in the synthetic picture") }
        XCTAssertEqual(found.width, w); XCTAssertEqual(found.height, h)
    }
}
