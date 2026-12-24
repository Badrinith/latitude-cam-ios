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
    func testFullSizeIsTheSizeDecodeReports() throws {
        let d = try RawDecoder(gpu: .shared()), u = try fixture("sensor.dng")
        let size = try d.fullSize(u)
        XCTAssertEqual(size, try d.decode(u).fullSize)
        XCTAssertEqual(size, try d.decode(u, .init(longEdge: 256)).fullSize)
    }
    func testLensCorrectionLeftAloneByDefault() throws {
        let u = try fixture("sensor.dng")
        let fresh = try XCTUnwrap(CIRAWFilter(imageURL: u)).isLensCorrectionEnabled
        XCTAssertEqual(try RawDecoder(gpu: .shared()).open(u, .init()).isLensCorrectionEnabled, fresh)
    }
    func testLensCorrectionOff() throws {
        let u = try fixture("sensor.dng")
        XCTAssertFalse(try RawDecoder(gpu: .shared()).open(u, .init(lensCorrection: false)).isLensCorrectionEnabled)
    }
    func testFullSizeOfANonRawFileIsUnreadable() throws {
        let dir = try temporaryDirectory(), u = dir.appendingPathComponent("fake.dng")
        try Data("this is not a raw file".utf8).write(to: u)
        XCTAssertThrowsError(try RawDecoder(gpu: .shared()).fullSize(u)) { XCTAssertEqual($0 as? RawError, .unreadable) }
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
        let img = try RawDecoder(gpu: gpu).render(red.composited(over: blue), size: CGSize(width: 4, height: 4), fullSize: .zero, wholeFrame: true)
        let px = gpu.read(img.texture)
        XCTAssertEqual(px[0], 1, accuracy: 0.01)                 // top row red
        XCTAssertEqual(px[2], 0, accuracy: 0.01)
        XCTAssertEqual(px[(3 * 4) * 4 + 2], 1, accuracy: 0.01)   // bottom row blue
        XCTAssertGreaterThanOrEqual(gpu.largestEdgeRequested, 4)  // went through GPU.texture
    }
    func testTextureWrittenFromTheCPUReadsBackTopRowFirst() throws {
        let gpu = try GPU.shared(), t = try gpu.texture(width: 3, height: 2)
        let values: [Float16] = (0..<24).map { Float16(Float($0) * 0.25 - 1) }   // includes negatives, as extended range does
        values.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, 3, 2), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: 3 * 8) }
        XCTAssertEqual(gpu.read(t), values.map(Float.init))
    }
    func testAllBlackRenderIsUnreadable() throws {
        let black = CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: 8, height: 8))
        XCTAssertThrowsError(try RawDecoder(gpu: .shared()).render(black, size: CGSize(width: 8, height: 8), fullSize: .zero, wholeFrame: true)) {
            XCTAssertEqual($0 as? RawError, .unreadable)
        }
    }
    /// Empty, infinite and fractional regions are rejected before the file is opened, so a non-RAW file still gives outOfBounds.
    func testBadRegionsAreOutOfBoundsNotATrap() throws {
        let dir = try temporaryDirectory(), u = dir.appendingPathComponent("fake.dng")
        try Data("this is not a raw file".utf8).write(to: u)
        let d = RawDecoder(gpu: try .shared())
        for r in [CGRect.infinite, .zero, CGRect(x: 0, y: 0, width: 0, height: 8), CGRect(x: 0.5, y: 0, width: 8, height: 8), CGRect.null] {
            XCTAssertThrowsError(try d.decode(u, region: r)) { XCTAssertEqual($0 as? RawError, .outOfBounds, "\(r)") }
        }
    }
    /// The bounds check needs the image size, so it is tested on the helper the decoder calls after opening the file.
    func testRegionMustLieInsideTheImageAndFlipsToCoreImage() throws {
        let full = CGSize(width: 100, height: 50)
        for r in [CGRect(x: 90, y: 0, width: 20, height: 10), CGRect(x: -1, y: 0, width: 10, height: 10), CGRect(x: 0, y: 45, width: 10, height: 10)] {
            XCTAssertThrowsError(try RawDecoder.coreImageRect(of: r, in: full)) { XCTAssertEqual($0 as? RawError, .outOfBounds, "\(r)") }
        }
        XCTAssertEqual(try RawDecoder.coreImageRect(of: CGRect(x: 10, y: 5, width: 20, height: 10), in: full),
                       CGRect(x: 10, y: 35, width: 20, height: 10))
        XCTAssertEqual(try RawDecoder.pixelAligned(CGRect(x: 1.0000001, y: 2, width: 3, height: 4)), CGRect(x: 1, y: 2, width: 3, height: 4))
    }
    /// A tile may honestly be black; the region path renders with wholeFrame false, so it must not throw.
    func testBlackTileIsNotUnreadable() throws {
        let gpu = try GPU.shared()
        let black = CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: 8, height: 8))
        let tile = try RawDecoder(gpu: gpu).render(black, size: CGSize(width: 8, height: 8), fullSize: .zero, wholeFrame: false)
        let px = gpu.read(tile.texture)
        XCTAssertTrue(px.indices.allSatisfy { $0 % 4 == 3 || px[$0] == 0 })   // RGB all zero (alpha is 1)
    }
    /// Row 100 of a 256-row frame lies between the rows the old 32-row sample read (98 and 106): the check must be exact.
    func testOneBrightPixelAnywhereIsSignal() throws {
        let p3 = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!
        let dot = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5, colorSpace: p3)!)
            .cropped(to: CGRect(x: 200, y: 255 - 100, width: 1, height: 1))   // texture row 100, top-down
        let frame = dot.composited(over: CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: 256, height: 256)))
        XCTAssertNoThrow(try RawDecoder(gpu: .shared()).render(frame, size: CGSize(width: 256, height: 256), fullSize: .zero, wholeFrame: true))
    }
    func testOneNegativePixelIsSignal() throws {
        let p3 = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!
        let dot = CIImage(color: CIColor(red: -0.25, green: 0, blue: 0, colorSpace: p3)!).cropped(to: CGRect(x: 3, y: 3, width: 1, height: 1))
        let frame = dot.composited(over: CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: 8, height: 8)))
        XCTAssertNoThrow(try RawDecoder(gpu: .shared()).render(frame, size: CGSize(width: 8, height: 8), fullSize: .zero, wholeFrame: true))
    }
    /// ProRAW stills came out about three stops dark in dim light: the decoder threw away the DNG's own BaselineExposure,
    /// the gain the camera means every viewer to apply, and the viewfinder shows the frame with that gain.
    /// A file with a local tone map (gain 1 changes nothing) stands for a ProRAW.
    func testTheFilesBaselineExposureBrightensTheDevelop() throws {
        let gpu = try GPU.shared(), d = RawDecoder(gpu: gpu), dir = try temporaryDirectory()
        func mean(_ stops: Double) throws -> Float {
            let u = dir.appendingPathComponent("grey\(stops).dng")
            try linearDNG(grey: 2000, baselineExposure: stops, gain: 1).write(to: u)
            XCTAssertEqual(try d.open(u).baselineExposure, try XCTUnwrap(CIRAWFilter(imageURL: u)).baselineExposure, accuracy: 0.001)
            let px = gpu.read(try d.decode(u).texture)
            return stride(from: 1, to: px.count, by: 4).reduce(0) { $0 + px[$1] } / Float(px.count / 4)   // green
        }
        let flat = try mean(0), lifted = try mean(2)
        XCTAssertGreaterThan(flat, 0.005)
        XCTAssertEqual(log2(lifted / flat), 2, accuracy: 0.1)
    }
    /// A Bayer RAW comes out as bright as the viewfinder: the light found is the stops between them, and the develop puts them in.
    func testTheLightBringsASensorRAWToTheViewfindersBrightness() async throws {
        let gpu = try GPU.shared(), d = RawDecoder(gpu: gpu), u = try fixture("sensor.dng"), store = try NegativeStore(root: temporaryDirectory())
        let developer = try Developer(gpu: gpu, store: store)
        var n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.sensorRAW], processed: false, photosAssetID: nil)
        n.recipe.film.grain = 0
        try await store.add(n, files: [.sensorRAW: u])
        func shown(_ stops: Double) async throws -> CGImage {
            var r = n.recipe; r.exposure = stops
            let t = try await developer.preview(n.id, recipe: r, longEdge: 64)
            let ci = try XCTUnwrap(CIImage(mtlTexture: t, options: [.colorSpace: CGColorSpace(name: CGColorSpace.displayP3)!])).oriented(.downMirrored)
            return try XCTUnwrap(CIContext().createCGImage(ci, from: ci.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.displayP3)!))
        }
        func light(_ image: CGImage) throws -> Light { try XCTUnwrap(d.light(of: u, kind: .sensorRAW, shown: image)) }
        let same = try await shown(0), brighter = try await shown(1.5)
        XCTAssertEqual(try light(same).stops, 0, accuracy: 0.1); XCTAssertEqual(try light(same).contrast, 1, accuracy: 0.05)
        XCTAssertEqual(try light(brighter).stops, 1.5, accuracy: 0.15)
        try await store.setLight(light(brighter), for: n.id)
        let kept = try await store.negative(n.id).light
        XCTAssertEqual(kept, try light(brighter))
        let lit = try await shown(0)
        XCTAssertLessThan(try XCTUnwrap(MatchFigure.figure(live: brighter, still: lit)), 1.5)
        XCTAssertGreaterThan(try XCTUnwrap(MatchFigure.figure(live: brighter, still: same)), 8)
    }
    /// Dim shots at 0.5× and 4× needed three stops, and the camera's own contrast.
    func testTheLightMatchesBrightnessAndContrast() throws {
        let raw = stride(from: -5.0, through: -3, by: 0.25).map { $0 }
        let l = try XCTUnwrap(Light(from: raw, to: raw.map { ($0 + 3.5) * 1.5 }))
        XCTAssertEqual(l.stops, 3.5, accuracy: 1e-9); XCTAssertEqual(l.contrast, 1.5, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(Light(from: [-2, -2], to: [-1, -1])), Light(stops: 1))
        XCTAssertNil(Light(from: [], to: []))
        let old = "{\"id\":\"\(UUID())\",\"rollID\":\"\(UUID())\",\"shotAt\":0,\"light\":0.5}", n = try JSONDecoder().decode(Negative.self, from: Data(old.utf8))
        XCTAssertEqual(n.light, Light(stops: 0.5))
    }
    /// A ProRAW's develop adds no exposure of its own on top of the file's.
    func testTheDecoderAddsNoFixedExposure() throws {
        let u = try temporaryDirectory().appendingPathComponent("grey.dng")
        try linearDNG(grey: 2000, baselineExposure: 1.5, gain: 1).write(to: u)
        XCTAssertEqual(try RawDecoder(gpu: .shared()).open(u).exposure, 0)
    }
    /// Stills came out about 0.8 stop darker than the viewfinder in mid tones: the viewfinder shows the camera's frame with
    /// its local tone mapping, and the decoder switched off the local tone map a ProRAW carries for it.
    func testTheFilesLocalToneMapBrightensTheDevelop() throws {
        let gpu = try GPU.shared(), d = RawDecoder(gpu: gpu), dir = try temporaryDirectory()
        let u = dir.appendingPathComponent("mapped.dng")
        try linearDNG(grey: 2000, baselineExposure: 0, gain: 2).write(to: u)
        let f = try d.open(u)
        XCTAssertEqual(f.localToneMapAmount, try XCTUnwrap(CIRAWFilter(imageURL: u)).localToneMapAmount)
        let mapped = try greenMean(d.decode(f, .init()), gpu)
        f.localToneMapAmount = 0
        XCTAssertGreaterThan(log2(mapped / (try greenMean(d.decode(f, .init()), gpu))), 0.5)
    }
    /// The front camera's RAWs came out about 1.5 stops darker than its viewfinder: it is exposed under, and says by how much.
    func testAFrontBayerRawIsLiftedByItsOwnExposureAndABackOneIsNot() {
        XCTAssertEqual(RawDecoder.bayerExposure(baseline: 3, isFront: true), 2.6, accuracy: 0.001)
        XCTAssertEqual(RawDecoder.bayerExposure(baseline: 0.2, isFront: true), 0.7)
        XCTAssertEqual(RawDecoder.bayerExposure(baseline: 3.9, isFront: false), 0.7)
    }
    /// A back camera's Bayer RAW (no local tone map) carries no rendering intent of the camera's: its BaselineExposure is not
    /// what the viewfinder showed. Its develop keeps the +0.7 stop measured on iPhone Bayer RAWs, whatever the tag says.
    func testABayerRawDevelopsSevenTenthsOfAStopOverItsRawDecode() throws {
        let gpu = try GPU.shared(), d = RawDecoder(gpu: gpu), dir = try temporaryDirectory()
        for stops in [0, 1.5] {
            let u = dir.appendingPathComponent("bayer\(stops).dng")
            try linearDNG(grey: 2000, baselineExposure: stops).write(to: u)
            let raw = try d.open(u)                    // the same decode with no exposure at all
            XCTAssertFalse(raw.isLocalToneMapSupported)
            raw.baselineExposure = 0; raw.exposure = 0
            let plain = try greenMean(d.decode(raw, .init()), gpu)
            XCTAssertGreaterThan(plain, 0.005)
            XCTAssertEqual(log2(try greenMean(d.decode(u), gpu) / plain), 0.7, accuracy: 0.05, "BaselineExposure \(stops)")
        }
    }
}

/// The mean green of a decoded picture.
func greenMean(_ image: LinearImage, _ gpu: GPU) -> Float {
    let px = gpu.read(image.texture)
    return stride(from: 1, to: px.count, by: 4).reduce(0) { $0 + px[$1] } / Float(px.count / 4)
}

/// A small uncompressed linear (demosaiced) DNG, 256 x 256 (Core Image rejects much smaller ones), every pixel `grey` of 65535, carrying a BaselineExposure tag,
/// and with `gain` a local tone map that multiplies every pixel by it.
func linearDNG(grey: UInt16, baselineExposure: Double, gain: Float? = nil) -> Data {
    let w = 256, h = 256, pixels = w * h * 3 * 2
    enum T: UInt16 { case byte = 1, ascii = 2, short = 3, long = 4, rational = 5, undefined = 7, srational = 10 }
    var entries: [(UInt16, T, [Int64])] = [
        (254, .long, [0]), (256, .long, [Int64(w)]), (257, .long, [Int64(h)]), (258, .short, [16, 16, 16]),
        (259, .short, [1]), (262, .short, [34892]), (273, .long, [0]), (274, .short, [1]), (277, .short, [3]),
        (278, .long, [Int64(h)]), (279, .long, [Int64(pixels)]), (284, .short, [1]),
        (50706, .byte, [1, 4, 0, 0]), (50708, .ascii, Array("Latitude test".utf8.map(Int64.init)) + [0]),
        (50721, .srational, [3240, 10000, -1537, 10000, -499, 10000, -969, 10000, 1876, 10000, 42, 10000, 56, 10000, -204, 10000, 1057, 10000]),
        (50728, .rational, [1, 1, 1, 1, 1, 1]),
        (50730, .srational, [Int64((baselineExposure * 100).rounded()), 100]),
        (50778, .short, [21]),
    ]
    if let gain {
        // DNG 1.6 ProfileGainTableMap (the local tone map ProRAW carries), in the file's byte order: a 2 x 2 map over the whole frame, two input points, every gain `gain`.
        var map = Data()
        func put<I: FixedWidthInteger>(_ v: I) { withUnsafeBytes(of: v.littleEndian) { map.append(contentsOf: $0) } }
        put(UInt32(2)); put(UInt32(2))
        for v in [1.0, 1.0, 0.0, 0.0] { put(v.bitPattern) }
        put(UInt32(2))
        for v: Float in [0, 0, 0, 0, 1] { put(v.bitPattern) }
        for _ in 0..<8 { put(gain.bitPattern) }
        entries[entries.firstIndex { $0.0 == 50706 }!].2 = [1, 6, 0, 0]
        entries.append((52525, .undefined, map.map(Int64.init)))
    }
    func size(_ t: T) -> Int { switch t { case .byte, .ascii, .undefined: 1; case .short: 2; case .long: 4; case .rational, .srational: 4 } }
    let ifd = 8, extra = ifd + 2 + entries.count * 12 + 4
    var out = Data(), tail = Data()
    func le<I: FixedWidthInteger>(_ v: I, _ d: inout Data) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
    // The pixels follow the out-of-line tag values; their offset is fixed before any of it is written.
    let outOfLine = entries.reduce(0) { n, e in let b = e.2.count * size(e.1); return b > 4 ? n + b + b % 2 : n }
    entries[entries.firstIndex { $0.0 == 273 }!].2 = [Int64(extra + outOfLine)]
    out.append(contentsOf: [0x49, 0x49]); le(UInt16(42), &out); le(UInt32(ifd), &out); le(UInt16(entries.count), &out)
    for (tag, type, values) in entries {
        var bytes = Data()
        for v in values { switch size(type) { case 1: bytes.append(UInt8(v)); case 2: le(UInt16(v), &bytes); default: le(Int32(truncatingIfNeeded: v), &bytes) } }
        let count = type == .rational || type == .srational ? values.count / 2 : values.count
        le(tag, &out); le(type.rawValue, &out); le(UInt32(count), &out)
        if bytes.count <= 4 { out.append(bytes + Data(count: 4 - bytes.count)) } else {
            le(UInt32(extra + tail.count), &out); tail.append(bytes); if bytes.count % 2 == 1 { tail.append(0) }
        }
    }
    le(UInt32(0), &out)
    out.append(tail)
    for _ in 0..<(w * h * 3) { le(grey, &out) }
    return out
}
