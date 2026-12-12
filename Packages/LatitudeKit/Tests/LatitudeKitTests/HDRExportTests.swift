import XCTest
import Metal
import CoreGraphics
import CoreImage
import ImageIO
import UniformTypeIdentifiers
@testable import LatitudeKit

/// The HDR file: a HEIF whose base is the normal picture, with an ISO gain map beside it (plan 8A, Task 2).
final class HDRExportTests: XCTestCase {
    private let white = max(FilmStock.stock(id: Recipe.neutral.film.stockID).shoulder * 0.18, 0.6)     // the neutral recipe's shoulder white
    /// Raises the frame so 8-bit white lands two stops over the shoulder white and `grey` lands on mid grey.
    private var lift: Double { min(log2(4 * white), 3) }
    private var greyCode: UInt8 {
        let l = 0.18 / exp2(lift), v = l <= 0.0031308 ? 12.92 * l : 1.055 * pow(l, 1 / 2.4) - 0.055
        return UInt8((v * 255).rounded())
    }
    private func recipe() -> Recipe { var r = Recipe.neutral; r.film.grain = 0; r.exposure = lift; return r }

    /// A processed negative, `w`×`h`: the top-left quadrant 8-bit white, the rest the grey that `recipe()` makes mid grey.
    /// A quadrant, so a gain map flipped or mirrored shows.
    private func negative(w: Int = 600, h: Int = 400, flat: UInt8? = nil) async throws -> (Exporter, UUID, URL) {
        let gpu = try GPU.shared(), root = try temporaryDirectory(), store = try NegativeStore(root: root)
        let cs = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let g = CGFloat(flat ?? greyCode) / 255
        ctx.setFillColor(CGColor(colorSpace: cs, components: [g, g, g, 1])!)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        if flat == nil {
            ctx.setFillColor(CGColor(colorSpace: cs, components: [1, 1, 1, 1])!)
            ctx.fill(CGRect(x: 0, y: h / 2, width: w / 2, height: h / 2))       // Core Graphics is y-up: this is the top left
        }
        let url = try temporaryDirectory().appendingPathComponent("q.heic")
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.heic.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, try XCTUnwrap(ctx.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: url])
        return (Exporter(developer: try Developer(gpu: gpu, store: store), gpu: gpu), n.id, root)
    }

    /// Linear extended Display P3 RGBA of `image`, rendered by Core Image without tone mapping.
    private func linear(_ image: CIImage) throws -> (px: [Float], w: Int, h: Int) {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3))
        let ctx = CIContext(options: [.workingColorSpace: space])
        let w = Int(image.extent.width), h = Int(image.extent.height)
        var px = [Float](repeating: 0, count: w * h * 4)
        px.withUnsafeMutableBytes {
            ctx.render(image, toBitmap: $0.baseAddress!, rowBytes: w * 16, bounds: image.extent, format: .RGBAf, colorSpace: space)
        }
        return (px, w, h)
    }
    /// Mean of the green channel over a 32-pixel square centred on (`fx`, `fy`), fractions of the size from the top left.
    private func patch(_ img: (px: [Float], w: Int, h: Int), _ fx: Double, _ fy: Double) -> Float {
        let cx = Int(fx * Double(img.w)), cy = Int(fy * Double(img.h))
        var sum: Float = 0
        for y in cy - 16..<cy + 16 { for x in cx - 16..<cx + 16 { sum += img.px[(y * img.w + x) * 4 + 1] } }
        return sum / 1024
    }
    /// The 16-bit Display P3 codes of the file's primary image: what a reader without HDR shows.
    private func primary(_ url: URL) throws -> (px: [UInt16], w: Int, h: Int) {
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil)), 0, nil))
        let w = image.width, h = image.height, space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        var px = [UInt16](repeating: 0, count: w * h * 4)
        try px.withUnsafeMutableBytes { buf in
            let ctx = try XCTUnwrap(CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 16, bytesPerRow: w * 8, space: space,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue))
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return (px, w, h)
    }

    func testTheFileHasAGainMap() async throws {
        let (ex, id, _) = try await negative(), url = try temporaryDirectory().appendingPathComponent("a.heic")
        let r = try await ex.export(id, recipe: recipe(), source: .processed, options: .hdrExport, to: url)
        XCTAssertEqual(r.size, CGSize(width: 600, height: 400))
        let src = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetType(src) as String?, UTType.heic.identifier)
        XCTAssertNotNil(CGImageSourceCopyAuxiliaryDataInfoAtIndex(src, 0, kCGImageAuxiliaryDataTypeISOGainMap))
    }

    func testTheBaseIsTheNormalPicture() async throws {
        let (ex, id, root) = try await negative(), dir = try temporaryDirectory()
        let a = dir.appendingPathComponent("wide.heic"), b = dir.appendingPathComponent("hdr.heic")
        let wide = try await ex.export(id, recipe: recipe(), source: .processed, options: .wideColour, to: a)
        let hdr = try await ex.export(id, recipe: recipe(), source: .processed, options: .hdrExport, to: b)
        XCTAssertEqual(hdr.outOfRange, wide.outOfRange)                    // call 7: the figure is the base's
        let sdr = try primary(a), base = try primary(b)
        XCTAssertEqual(sdr.w, base.w); XCTAssertEqual(sdr.h, base.h)
        // The two files come from different HEVC encoders, and the Wide colour one's own chroma rounding is about 2/1023 on a flat
        // grey. So per channel the base must be within 1/1023 of the developed picture both were made from, and differ from the
        // Wide colour export by no more than that file's own error plus 1/1023.
        let gpu = try GPU.shared(), dev = try Developer(gpu: gpu, store: try NegativeStore(root: root)), code = 1.0 / 1023
        for (fx, fy) in [(0.25, 0.25), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75)] {
            let x = Int(fx * 600) - 2, y = Int(fy * 400) - 2
            let truth = gpu.read(try await dev.tile(id, recipe: recipe(), source: .processed, region: CGRect(x: x, y: y, width: 4, height: 4)))
            for c in 0..<3 {
                let want = Double(truth[(2 * 4 + 2) * 4 + c]), i = ((y + 2) * sdr.w + x + 2) * 4 + c
                let w = Double(sdr.px[i]) / 65535, got = Double(base.px[i]) / 65535
                print("patch \(fx), \(fy) channel \(c): developed \(want * 1023), Wide colour \(w * 1023), HDR base \(got * 1023) (of 1023)")
                XCTAssertEqual(got, want, accuracy: code, "base against the developed picture")
                XCTAssertLessThanOrEqual(abs(got - w), abs(w - want) + code, "base against the Wide colour export")
            }
        }
    }

    func testOnlyHighlightsGoBrighter() async throws {
        let (ex, id, _) = try await negative(), url = try temporaryDirectory().appendingPathComponent("a.heic")
        try await ex.export(id, recipe: recipe(), source: .processed, options: .hdrExport, to: url)
        let base = try linear(try XCTUnwrap(CIImage(contentsOf: url)))
        let hdr = try linear(try XCTUnwrap(CIImage(contentsOf: url, options: [.expandToHDR: true])))
        for (fx, fy) in [(0.75, 0.25), (0.25, 0.75), (0.75, 0.75)] {          // the grey quadrants: top right, bottom left and right
            XCTAssertLessThan(patch(base, fx, fy), 0.5, "a midtone in the base")
            XCTAssertEqual(patch(hdr, fx, fy) / patch(base, fx, fy), 1, accuracy: 0.02, "grey at \(fx), \(fy)")
        }
        let b = patch(base, 0.25, 0.25), h = patch(hdr, 0.25, 0.25)        // the white quadrant, top left
        print("two stops over white: base \(b), HDR \(h)")
        XCTAssertGreaterThanOrEqual(h, 3 * b)
    }

    func testTheGainMapsEdgesHold() async throws {
        let (ex, id, _) = try await negative(flat: 255), url = try temporaryDirectory().appendingPathComponent("a.heic")
        try await ex.export(id, recipe: recipe(), source: .processed, options: .hdrExport, to: url)
        let base = try linear(try XCTUnwrap(CIImage(contentsOf: url)))
        let hdr = try linear(try XCTUnwrap(CIImage(contentsOf: url, options: [.expandToHDR: true])))
        func ratio(_ x: Int, _ y: Int) -> Float { let i = (y * base.w + x) * 4 + 1; return hdr.px[i] / base.px[i] }
        let middle = ratio(300, 200)
        XCTAssertGreaterThan(middle, 3)
        for (x, y) in [(0, 0), (599, 0), (0, 399), (599, 399), (300, 0), (0, 200), (599, 200), (300, 399)] {
            XCTAssertEqual(ratio(x, y), middle, accuracy: 0.02 * middle, "edge pixel \(x), \(y)")
        }
    }

    func testADimFrameStillExports() async throws {
        let (ex, id, _) = try await negative(flat: 40), url = try temporaryDirectory().appendingPathComponent("a.heic")
        let r = try await ex.export(id, recipe: recipe(), source: .processed, options: .hdrExport, to: url)
        XCTAssertEqual(r.size, CGSize(width: 600, height: 400))
        let src = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetType(src) as String?, UTType.heic.identifier)
        XCTAssertNotNil(CGImageSourceCreateImageAtIndex(src, 0, nil))
    }

    /// Half floats of `texture` in `region`, RGBA.
    private func halves(_ texture: MTLTexture, _ region: MTLRegion) -> [Float16] {
        var px = [Float16](repeating: 0, count: region.size.width * region.size.height * 4)
        px.withUnsafeMutableBytes { texture.getBytes($0.baseAddress!, bytesPerRow: region.size.width * 8, from: region, mipmapLevel: 0) }
        return px
    }
    private func pattern(_ x: Int, _ y: Int) -> SIMD3<Float> {
        let edge: Float = (x / 37 + y / 23) % 2 == 0 ? 2.5 : 0.12, ramp = Float(x % 101) / 40
        return SIMD3(edge + ramp, edge * 0.8 + Float(y % 53) / 30, edge * 0.6 + 0.02)
    }

    func testTheGainIsTheSameInTiles() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), w = 600, h = 400, t = try gpu.texture(width: w, height: h)
        var src = [Float16](repeating: 1, count: w * h * 4)
        for y in 0..<h { for x in 0..<w { let c = pattern(x, y), i = (y * w + x) * 4; src[i] = Float16(c.x); src[i+1] = Float16(c.y); src[i+2] = Float16(c.z) } }
        src.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8) }
        let img = LinearImage(texture: t, fullSize: CGSize(width: w, height: h))

        var detail = Recipe.neutral; detail.film.grain = 0; detail.detail.clarity = 0.5; detail.detail.sharpen = 0.5
        var straight = detail
        straight.crop = Crop(aspect: .fourFive, quarterTurns: 1, straighten: 3)
        straight.crop.rect = CropGeometry.centredRect(aspect: .fourFive, turned: false,
                                                      transformedSize: CropGeometry(crop: straight.crop, fullSize: img.fullSize).transformedSize)
        var masked = detail
        var brush = Mask(kind: .brush); brush.invert = true; brush.amount = 0.5; brush.local.exposure = 1      // brightening, half selected
        masked.masks = [brush]
        var turned = detail; turned.crop.quarterTurns = 1
        for (name, r) in [("plain", detail), ("turned", turned), ("straightened and turned", straight), ("half mask", masked)] {
            let g = CropGeometry(crop: r.crop, fullSize: img.fullSize)
            let whole = try graph.render(img, recipe: r, display: .hdr, seed: 3, geometry: g)
            let tiled = try graph.renderInTiles(img, recipe: r, asShot: .d65, grain: true, seed: 3, tile: 256, display: .hdr, geometry: g)
            let ow = whole.width, oh = whole.height
            XCTAssertEqual(tiled.width, ow); XCTAssertEqual(tiled.height, oh)
            var a = GainBuffer(width: ow, height: oh), b = GainBuffer(width: ow, height: oh)
            halves(whole, MTLRegionMake2D(0, 0, ow, oh)).withUnsafeBufferPointer { a.add($0, width: ow, height: oh, x: 0, y: 0) }
            for y in stride(from: 0, to: oh, by: 256) { for x in stride(from: 0, to: ow, by: 256) {
                let tw = min(256, ow - x), th = min(256, oh - y)
                halves(tiled, MTLRegionMake2D(x, y, tw, th)).withUnsafeBufferPointer { b.add($0, width: tw, height: th, x: x, y: y) }
            } }
            XCTAssertEqual(a.cells.count, (ow + 1) / 2 * ((oh + 1) / 2))
            let worst = zip(a.cells, b.cells).map { abs(Float($0) - Float($1)) }.max() ?? 0
            XCTAssertLessThan(worst, 1e-3, name)
            XCTAssertGreaterThan(a.cells.map { Float($0) }.max() ?? 0, 1.5, "\(name): some highlights")
            XCTAssertEqual(a.cells.map { Float($0) }.min() ?? 0, 1, accuracy: 1e-3, "\(name): some midtones")
        }
    }

    func testTheGainBufferAveragesBlocksAndTreatsBadValuesAsOne() {
        // 3 x 3 pixels: the cells are 2 x 2, the right column and bottom row averaging the pixels they have.
        let gains: [Float16] = [1, 3, 2,
                                .nan, 4, .infinity,
                                2, 4, 3]
        var px = [Float16](repeating: 0, count: 36)
        for (i, g) in gains.enumerated() { px[i * 4 + 3] = g }
        var b = GainBuffer(width: 3, height: 3)
        px.withUnsafeBufferPointer { b.add($0, width: 3, height: 3, x: 0, y: 0) }
        let want: [Float] = [2.25, 1.5, 3, 3]       // NaN and infinity count as 1
        XCTAssertEqual(b.cells.map { Float($0) }, want)
        // Even sides and finite gains take the Accelerate path: the same means, placed at the tile's origin.
        var even = [Float16](repeating: 0, count: 32)
        for (i, g) in ([1, 2, 3, 4, 1, 4, 3, 3] as [Float16]).enumerated() { even[i * 4 + 3] = g }      // 4 x 2
        var c = GainBuffer(width: 4, height: 4)
        even.withUnsafeBufferPointer { c.add($0, width: 4, height: 2, x: 0, y: 2) }
        XCTAssertEqual(c.cells.map { Float($0) }, [1, 1, 2, 3.25])
    }

    func testHDRExportMakesNoSecondFullRaster() async throws {
        XCTAssertEqual(GainBuffer(width: 8064, height: 6048).byteCount, 4032 * 3024 * 2)       // 48 MP: about 24 MB
        XCTAssertEqual(GainBuffer(width: 3001, height: 2001).byteCount, 1501 * 1001 * 2)
        // A frame bigger than a tile exports without any texture bigger than a tile.
        let (ex, id, _) = try await negative(w: 2500, h: 1500), url = try temporaryDirectory().appendingPathComponent("a.heic")
        let gpu = try GPU.shared()
        gpu.resetLargestEdge()
        let r = try await ex.export(id, recipe: recipe(), source: .processed, options: .hdrExport, to: url)
        XCTAssertEqual(r.size, CGSize(width: 2500, height: 1500))
        XCTAssertLessThanOrEqual(gpu.largestEdgeRequested, Exporter.tileEdge)
    }

    func testHDRKeepsTheShotsMetadata() async throws {
        let (ex, id, _) = try await negative(), url = try temporaryDirectory().appendingPathComponent("a.heic")
        let shot = ISO8601DateFormatter().date(from: "2026-12-03T10:20:30Z")!
        let meta = CaptureMetadata(shotAt: shot, timeZone: TimeZone(secondsFromGMT: 0)!, iso: 400, model: "iPhone Duo")
        try await ex.export(id, recipe: recipe(), source: .processed, options: .hdrExport, to: url, metadata: meta)
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil)), 0, nil) as? [CFString: Any])
        let exif = try XCTUnwrap(props[kCGImagePropertyExifDictionary] as? [CFString: Any])
        let tiff = try XCTUnwrap(props[kCGImagePropertyTIFFDictionary] as? [CFString: Any])
        XCTAssertEqual(exif[kCGImagePropertyExifDateTimeOriginal] as? String, "2026:12:03 10:20:30")
        XCTAssertEqual(tiff[kCGImagePropertyTIFFModel] as? String, "iPhone Duo")
        XCTAssertEqual((props[kCGImagePropertyOrientation] as? Int) ?? 1, 1)
    }

    func testHDRExportLeavesTheNegative() async throws {
        let (ex, id, root) = try await negative(), url = try temporaryDirectory().appendingPathComponent("a.heic")
        func files() throws -> [String: Data] {
            var out: [String: Data] = [:]
            for case let f as URL in FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey])! {
                if (try f.resourceValues(forKeys: [.isRegularFileKey])).isRegularFile == true { out[f.path] = try Data(contentsOf: f) }
            }
            return out
        }
        let before = try files()
        XCTAssertFalse(before.isEmpty)
        try await ex.export(id, recipe: recipe(), source: .processed, options: .hdrExport, to: url)
        XCTAssertEqual(try files(), before)
    }
}
