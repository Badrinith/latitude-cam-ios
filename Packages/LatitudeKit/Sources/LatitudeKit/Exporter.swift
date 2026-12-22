import Accelerate
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Metal
import simd
import UniformTypeIdentifiers

public enum ExportFormat: Sendable { case heif10, jpeg, tiff16 }

/// Where an export is going: the colour space it is written in, how colours outside it are brought in, and how big it is.
public struct ExportOptions: Equatable, Sendable {
    public enum Space: Sendable { case sRGB, displayP3 }
    public enum Fit: Sendable { case keepHue, clip }
    public var space: Space
    public var format: ExportFormat
    public var longEdge: Int?
    public var fit: Fit
    /// The frame's Subject and Depth mattes; `.none` renders those masks empty.
    public var mattes: MaskMattes
    /// A HEIF whose base is the normal picture, with an ISO 21496-1 gain map for HDR screens; written as HEIF whatever `format` says.
    public var hdr: Bool
    /// The file carries where the frame was taken, when that is known.
    public var place = true
    public init(space: Space, format: ExportFormat, longEdge: Int?, fit: Fit, mattes: MaskMattes = .none, hdr: Bool = false) {
        self.space = space; self.format = format; self.longEdge = longEdge; self.fit = fit; self.mattes = mattes; self.hdr = hdr
    }
    public static let web = ExportOptions(space: .sRGB, format: .jpeg, longEdge: 2048, fit: .keepHue)
    public static let wideColour = ExportOptions(space: .displayP3, format: .heif10, longEdge: nil, fit: .keepHue)
    public static let print = ExportOptions(space: .displayP3, format: .tiff16, longEdge: nil, fit: .keepHue)
    public static let hdrExport = ExportOptions(space: .displayP3, format: .heif10, longEdge: nil, fit: .keepHue, hdr: true)
}

/// What an export wrote: the file's pixel size, and the share of pixels (0...1) that were outside the target space before fitting.
public struct ExportResult: Sendable {
    public let size: CGSize
    public let outOfRange: Double
}

/// What the camera knew when the frame was taken, written into the exported file's EXIF and TIFF tags.
/// A nil value is left out of the file, never written as 0.
public struct CaptureMetadata: Sendable, Equatable {
    public var shotAt: Date
    public var timeZone: TimeZone
    public var exposureSeconds: Double?
    public var iso: Double?
    public var fNumber: Double?
    public var focalLengthMM: Double?
    public var lensModel: String?
    public var make: String          // "Apple"
    public var model: String         // e.g. "iPhone Duo"
    public var lensMake: String?
    /// The camera's other EXIF numbers (`numberTags`), by their tag names.
    public var numbers: [String: Double] = [:]
    /// The film and its strength, as the user comment.
    public var film: String?
    /// Written as GPS tags; nil leaves them out.
    public var place: Place?
    public init(shotAt: Date, timeZone: TimeZone = .current, exposureSeconds: Double? = nil, iso: Double? = nil, fNumber: Double? = nil,
                focalLengthMM: Double? = nil, lensModel: String? = nil, make: String = "Apple", model: String) {
        self.shotAt = shotAt; self.timeZone = timeZone; self.exposureSeconds = exposureSeconds; self.iso = iso
        self.fNumber = fNumber; self.focalLengthMM = focalLengthMM; self.lensModel = lensModel; self.make = make; self.model = model
    }

    static var numberTags: [CFString] { [kCGImagePropertyExifExposureBiasValue, kCGImagePropertyExifFocalLenIn35mmFilm, kCGImagePropertyExifMeteringMode,
                             kCGImagePropertyExifFlash, kCGImagePropertyExifWhiteBalance, kCGImagePropertyExifExposureProgram, kCGImagePropertyExifExposureMode,
                             kCGImagePropertyExifBrightnessValue, kCGImagePropertyExifMaxApertureValue, kCGImagePropertyExifSensingMethod,
                             kCGImagePropertyExifSceneCaptureType, kCGImagePropertyExifDigitalZoomRatio] }
    /// The camera's EXIF, as ImageIO or AVFoundation gives it: what this type has no field of its own for.
    public mutating func readTags(_ exif: [String: Any]) {
        for tag in Self.numberTags { numbers[tag as String] = (exif[tag as String] as? NSNumber)?.doubleValue }
        lensMake = exif[kCGImagePropertyExifLensMake as String] as? String
    }

    /// The ImageIO property dictionaries: EXIF and TIFF (and GPS with a place), with the shot's local time and its offset from UTC.
    var properties: [CFString: Any] {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = timeZone; f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        let date = f.string(from: shotAt)
        let offset = timeZone.secondsFromGMT(for: shotAt)
        let offsetText = String(format: "%@%02d:%02d", offset < 0 ? "-" : "+", abs(offset) / 3600, abs(offset) % 3600 / 60)
        var exif: [CFString: Any] = [kCGImagePropertyExifDateTimeOriginal: date, kCGImagePropertyExifOffsetTimeOriginal: offsetText]
        exif[kCGImagePropertyExifExposureTime] = exposureSeconds
        exif[kCGImagePropertyExifISOSpeedRatings] = iso.map { [Int($0.rounded())] }
        exif[kCGImagePropertyExifFNumber] = fNumber
        exif[kCGImagePropertyExifFocalLength] = focalLengthMM
        exif[kCGImagePropertyExifLensModel] = lensModel
        exif[kCGImagePropertyExifLensMake] = lensMake
        exif[kCGImagePropertyExifDateTimeDigitized] = date
        exif[kCGImagePropertyExifOffsetTimeDigitized] = offsetText
        exif[kCGImagePropertyExifUserComment] = film.map { "Film: \($0)" }
        // ImageIO drops a whole-number tag (flash, 35 mm focal length…) given as a Double from a JPEG or HEIF.
        for (tag, n) in numbers { exif[tag as CFString] = Int(exactly: n) as Any? ?? n }
        let tiff: [CFString: Any] = [kCGImagePropertyTIFFMake: make, kCGImagePropertyTIFFModel: model,
                                     kCGImagePropertyTIFFSoftware: "Film-Prograph", kCGImagePropertyTIFFDateTime: date]
        var all: [CFString: Any] = [kCGImagePropertyExifDictionary: exif, kCGImagePropertyTIFFDictionary: tiff]
        all[kCGImagePropertyGPSDictionary] = place?.gps
        return all
    }
}

/// Why an export could not happen: no room for the output raster, or ImageIO would not write the file.
public enum ExportError: Error { case noScratchSpace, couldNotWrite }

/// Writes a developed negative at full size, built tile by tile so no full-size working texture is ever made.
public struct Exporter: Sendable {
    private let developer: Developer
    private let gpu: GPU

    public init(developer: Developer, gpu: GPU) {
        self.developer = developer
        self.gpu = gpu
    }

    public static let tileEdge = 1024

    /// Writes a Display P3 file with its colour profile embedded, and `metadata` when given. Returns the file's pixel size.
    @discardableResult
    public func export(_ id: UUID, recipe: Recipe? = nil, source: Source = .sensorRAW, format: ExportFormat = .heif10,
                       to url: URL, metadata: CaptureMetadata? = nil, mattes: MaskMattes = .none,
                       onTile: (@Sendable (Int, Int) -> Void)? = nil) async throws -> CGSize {
        try await export(id, recipe: recipe, source: source, options: ExportOptions(space: .displayP3, format: format, longEdge: nil, fit: .clip, mattes: mattes),
                         to: url, metadata: metadata, onTile: onTile).size
    }

    /// Writes the negative for a destination: in its colour space, colours it cannot hold fitted in, and scaled down to its long edge.
    @discardableResult
    public func export(_ id: UUID, recipe: Recipe? = nil, source: Source, options: ExportOptions, to url: URL,
                       metadata: CaptureMetadata? = nil, onTile: ((Int, Int) -> Void)? = nil) async throws -> ExportResult {
        let full: CGSize, raster: MappedRaster, bytesPerRow: Int
        var outside = 0, gain: GainBuffer?
        do {
            // One session for the whole export: the file is opened and the recipe read once, so a recipe saved
            // meanwhile cannot reach later tiles. It is released when this block ends, before the file is written.
            // Only whole-frame decodes check for a blank frame, so a corrupt file fails here instead of exporting black.
            let session = try await developer.session(id, recipe: recipe, source: source, checkWholeFrame: true, mattes: options.mattes,
                                                  display: options.hdr ? .hdr : .sdr)
            full = session.outputSize        // the cropped picture's; the source's for a neutral crop
            let width = Int(full.width), height = Int(full.height), edge = Self.tileEdge
            let (rowBytes, rowOverflow) = width.multipliedReportingOverflow(by: 6)     // RGB, 16 bits a channel
            let (byteCount, sizeOverflow) = rowBytes.multipliedReportingOverflow(by: height)
            guard !rowOverflow, !sizeOverflow else { throw ExportError.noScratchSpace }
            bytesPerRow = rowBytes
            raster = try MappedRaster(byteCount: byteCount)
            if options.hdr { gain = GainBuffer(width: width, height: height) }
            let columns = (width + edge - 1) / edge, rows = (height + edge - 1) / edge
            for ty in 0..<rows { for tx in 0..<columns {
                try Task.checkCancellation()
                let x = tx * edge, y = ty * edge, w = min(edge, width - x), h = min(edge, height - y)
                // One tile at a time: this texture is released at the end of the iteration, before the next is made.
                let texture = try session.tile(CGRect(x: x, y: y, width: w, height: h))
                outside += Self.place(texture, space: options.space, fit: options.fit, into: raster.bytes + y * bytesPerRow + x * 6, bytesPerRow: bytesPerRow,
                                 gain: &gain, x: x, y: y)
                onTile?(ty * columns + tx + 1, rows * columns)
            } }
        }
        let width = Int(full.width), height = Int(full.height)

        guard let space = CGColorSpace(name: options.space == .sRGB ? CGColorSpace.sRGB : CGColorSpace.displayP3), let provider = raster.provider(),
              var image = CGImage(width: width, height: height, bitsPerComponent: 16, bitsPerPixel: 48, bytesPerRow: bytesPerRow,
                                  space: space, bitmapInfo: Self.rgb16,
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { throw ExportError.couldNotWrite }
        if let longEdge = options.longEdge, longEdge > 0, longEdge < max(width, height) { image = try Self.scaled(image, longEdge: longEdge, space: space) }

        let type: UTType = switch options.format { case .heif10: .heic; case .jpeg: .jpeg; case .tiff16: .tiff }
        var properties: [CFString: Any] = [:]
        switch options.format {
        case .heif10: properties[kCGImagePropertyDepth] = 10
        case .jpeg: properties[kCGImageDestinationLossyCompressionQuality] = 0.95
        case .tiff16: break                        // the image is 16 bits a channel, and TIFF keeps it
        }
        properties[kCGImagePropertyOrientation] = 1           // the pixels are already upright
        if var metadata {
            if !options.place { metadata.place = nil }
            var written = metadata.properties
            // ImageIO adds the resolution itself to a JPEG, but not to a HEIF.
            var exif = written[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
            exif[kCGImagePropertyExifPixelXDimension] = image.width; exif[kCGImagePropertyExifPixelYDimension] = image.height
            written[kCGImagePropertyExifDictionary] = exif
            properties.merge(written) { $1 }
        }
        // Write beside the destination, then swap it in, so a failed write never touches a file already at `url`.
        let temporary = url.deletingLastPathComponent().appendingPathComponent(".export-\(UUID().uuidString).\(url.pathExtension)")
        defer { try? FileManager.default.removeItem(at: temporary) }     // gone already after a successful move
        if let gain { try Self.writeHDR(image, gain: gain, properties: properties, to: temporary) } else {
            guard let destination = CGImageDestinationCreateWithURL(temporary as CFURL, type.identifier as CFString, 1, nil) else { throw ExportError.couldNotWrite }
            CGImageDestinationAddImage(destination, image, properties as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { throw ExportError.couldNotWrite }
        }
        do {
            if FileManager.default.fileExists(atPath: url.path) { _ = try FileManager.default.replaceItemAt(url, withItemAt: temporary) }
            else { try FileManager.default.moveItem(at: temporary, to: url) }
        } catch { throw ExportError.couldNotWrite }
        return ExportResult(size: CGSize(width: image.width, height: image.height), outOfRange: Double(outside) / Double(max(1, width * height)))
    }

    /// `image` as the base of a HEIF, with Core Image's ISO gain map from the HDR rendition `image` × gain, in linear light.
    private static func writeHDR(_ image: CGImage, gain: GainBuffer, properties: [CFString: Any], to url: URL) throws {
        try autoreleasepool {      // Core Image's temporaries go at the end of each file, not of a whole batch
            guard let p3 = CGColorSpace(name: CGColorSpace.displayP3), let linear = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)
            else { throw ExportError.couldNotWrite }
            let sdr = CIImage(cgImage: image, options: [.properties: properties])
            let data = try gain.cells.withUnsafeBytes { cells in try {
                // No copy: Core Image reads the buffer only while this closure runs.
                let bytes = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: cells.baseAddress!), count: cells.count, deallocator: .none)
                let red = CIVector(x: 1, y: 0, z: 0, w: 0)
                let map = CIImage(bitmapData: bytes, bytesPerRow: gain.width * 2, size: CGSize(width: gain.width, height: gain.height), format: .Rh, colorSpace: nil)
                    .applyingFilter("CIColorMatrix", parameters: ["inputRVector": red, "inputGVector": red, "inputBVector": red])
                    .samplingLinear()
                    .clampedToExtent()          // else linear sampling mixes clear into the outermost row and column
                    .transformed(by: CGAffineTransform(scaleX: CGFloat(image.width) / CGFloat(gain.width), y: CGFloat(image.height) / CGFloat(gain.height)))
                    .cropped(to: sdr.extent)
                let hdr = map.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: sdr])
                    .settingContentHeadroom(exp2(HDRGain.headroomStops))
                let context = CIContext(options: [.workingColorSpace: linear, .cacheIntermediates: false])
                do { return try context.heif10Representation(of: sdr, colorSpace: p3, options: [.hdrImage: hdr]) }
                catch { throw ExportError.couldNotWrite }
            }() }
            do { try data.write(to: url) } catch { throw ExportError.couldNotWrite }
        }
    }

    private static let rgb16 = CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue | CGBitmapInfo.byteOrder16Little.rawValue)

    /// `image` shrunk so its long edge is `longEdge`, at 16 bits a channel, with `.high` interpolation.
    private static func scaled(_ image: CGImage, longEdge: Int, space: CGColorSpace) throws -> CGImage {
        let factor = Double(longEdge) / Double(max(image.width, image.height))
        let w = max(1, Int((Double(image.width) * factor).rounded())), h = max(1, Int((Double(image.height) * factor).rounded()))
        // Core Graphics has no 16-bit RGB without alpha to draw into, so draw RGBA and drop the opaque alpha after.
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 16, bytesPerRow: w * 8, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue),
              let pixels = ctx.data else { throw ExportError.couldNotWrite }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        var rgb = Data(count: w * h * 6)
        let converted = rgb.withUnsafeMutableBytes { out -> vImage_Error in
            var src = vImage_Buffer(data: pixels, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w * 8)
            var dst = vImage_Buffer(data: out.baseAddress, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w * 6)
            return vImageConvert_RGBA16UtoRGB16U(&src, &dst, vImage_Flags(kvImageNoFlags))
        }
        guard converted == kvImageNoError, let provider = CGDataProvider(data: rgb as CFData),
              let out = CGImage(width: w, height: h, bitsPerComponent: 16, bitsPerPixel: 48, bytesPerRow: w * 6, space: space, bitmapInfo: rgb16,
                                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { throw ExportError.couldNotWrite }
        return out
    }

    // MARK: colour

    private static func decode(_ v: Float) -> Float {          // sRGB curve to linear, keeping the sign
        let a = abs(v), l = a <= 0.04045 ? a / 12.92 : powf((a + 0.055) / 1.055, 2.4)
        return v < 0 ? -l : l
    }
    private static func encode(_ l: Float) -> Float {
        let a = abs(l), v = a <= 0.0031308 ? a * 12.92 : 1.055 * powf(a, 1 / 2.4) - 0.055
        return l < 0 ? -v : v
    }
    /// Linear 0...1 values (overwritten) to sRGB-encoded 16-bit codes. The power piece is taken on max(a, 0.0031308), where it equals
    /// 12.92 * 0.0031308, so `min(12.92 a, power piece)` is the linear piece at and below the knee and the power piece above it.
    static func encodeSRGB(_ linear: UnsafeMutablePointer<Float>, count: Int, into codes: UnsafeMutablePointer<UInt16>) {
        var knee: Float = 0.0031308, scale: Float = 1.055, offset: Float = -0.055, slope: Float = 12.92, full: Float = 65535
        var n = Int32(count), power = [Float](repeating: 0, count: count), exponent = [Float](repeating: 1 / 2.4, count: count)
        var floor = [Float](repeating: 0, count: count)
        let length = vDSP_Length(count)
        vDSP_vthr(linear, 1, &knee, &floor, 1, length)
        vvpowf(&power, &exponent, &floor, &n)
        vDSP_vsmsa(power, 1, &scale, &offset, &power, 1, length)
        vDSP_vsmul(linear, 1, &slope, linear, 1, length)
        vDSP_vmin(linear, 1, power, 1, linear, 1, length)
        vDSP_vsmul(linear, 1, &full, linear, 1, length)
        vDSP_vfixru16(linear, 1, codes, 1, length)
    }
    /// The edges of `GamutFit.outside`, on the curve-encoded values the tiles hold.
    /// Linear light for every half-float bit pattern, with NaN as 0 and values held to +-4 as before.
    private static let decodeTable: [Float] = (0...UInt16.max).map { bits in
        let v = Float(Float16(bitPattern: bits))
        return decode(v.isNaN ? 0 : min(max(v, -4), 4))
    }
    private static let encodedLow = -encode(1.0 / 1024), encodedHigh = encode(1 + 1.0 / 1024)

    /// One tile into the 16-bit raster at `origin`, in the target space with colours it cannot hold fitted in. Returns how many
    /// of its pixels were outside before fitting. Display P3 pixels are already in the tile's space: they are copied as they
    /// always were, and only the few outside it are looked at again.
    /// With `gain`, the tile's alpha (its HDR gain) is gathered into it at (`x`, `y`) too.
    static func place(_ texture: MTLTexture, space: ExportOptions.Space, fit: ExportOptions.Fit, into origin: UnsafeMutableRawPointer, bytesPerRow: Int,
                      gain: inout GainBuffer?, x: Int, y: Int) -> Int {
        var halves = [Float16](repeating: 0, count: texture.width * texture.height * 4)
        halves.withUnsafeMutableBytes {
            texture.getBytes($0.baseAddress!, bytesPerRow: texture.width * 8, from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
        }
        let width = texture.width, height = texture.height
        halves.withUnsafeBufferPointer { gain?.add($0, width: width, height: height, x: x, y: y) }
        return halves.withUnsafeMutableBufferPointer { px in
            var outside = 0
            if space == .displayP3 {
                copy(px, width: width, height: height, into: origin, bytesPerRow: bytesPerRow)   // clipped, as before
                // Most tiles are wholly inside: two Accelerate passes say so, and the per-pixel loop below (slow in Debug) is skipped.
                // The test is written so a NaN anywhere fails it and sends the tile through the loop.
                // RGB only: in `.hdr` alpha is the gain, up to 4, and would send every bright tile through the loop.
                var floats = [Float](repeating: 0, count: px.count), inside = true
                var src = vImage_Buffer(data: px.baseAddress, height: 1, width: vImagePixelCount(px.count), rowBytes: px.count * 2)
                floats.withUnsafeMutableBufferPointer { f in
                    var dst = vImage_Buffer(data: f.baseAddress, height: 1, width: vImagePixelCount(px.count), rowBytes: px.count * 4)
                    vImageConvert_Planar16FtoPlanarF(&src, &dst, vImage_Flags(kvImageNoFlags))
                    for c in 0..<3 {
                        var low: Float = 0, high: Float = 0
                        vDSP_minv(f.baseAddress! + c, 4, &low, vDSP_Length(f.count / 4)); vDSP_maxv(f.baseAddress! + c, 4, &high, vDSP_Length(f.count / 4))
                        inside = inside && low >= encodedLow && high <= encodedHigh
                    }
                }
                if inside { return 0 }
            }
            if space == .sRGB {
                // Per row, in planes (r | g | b) so Accelerate does the arithmetic, which keeps this usable in a Debug build:
                // decode by table (exact: the input is half float), matrix, fit only the rows that need it, then encode.
                let table = decodeTable, m = GamutFit.p3ToSRGB, luma = GamutFit.srgbLuma, n = vDSP_Length(width), total = width * 3
                var src = [Float](repeating: 0, count: total), lin = [Float](repeating: 0, count: total)
                var codes = [UInt16](repeating: 0, count: total)
                for y in 0..<height {
                    var rowOutside = false
                    src.withUnsafeMutableBufferPointer { s in lin.withUnsafeMutableBufferPointer { l in
                        let r = s.baseAddress!, g = r + width, b = g + width
                        table.withUnsafeBufferPointer { t in
                            for x in 0..<width {
                                let i = (y * width + x) * 4
                                r[x] = t[Int(px[i].bitPattern)]; g[x] = t[Int(px[i + 1].bitPattern)]; b[x] = t[Int(px[i + 2].bitPattern)]
                            }
                        }
                        // simd matrices are column-major: output k is columns[0][k] * r + columns[1][k] * g + columns[2][k] * b.
                        for k in 0..<3 {
                            let out = l.baseAddress! + k * width
                            var c0 = m[0][k], c1 = m[1][k], c2 = m[2][k]
                            vDSP_vsmul(r, 1, &c0, out, 1, n)
                            vDSP_vsma(g, 1, &c1, out, 1, out, 1, n)
                            vDSP_vsma(b, 1, &c2, out, 1, out, 1, n)
                        }
                        var low: Float = 0, high: Float = 0
                        vDSP_minv(l.baseAddress!, 1, &low, vDSP_Length(total)); vDSP_maxv(l.baseAddress!, 1, &high, vDSP_Length(total))
                        rowOutside = low < 0 || high > 1
                        if rowOutside {                      // rare: a few pixels need the fit, so look at each in this row
                            let lr = l.baseAddress!, lg = lr + width, lb = lg + width
                            let e: Float = 1.0 / 1024
                            for x in 0..<width {
                                let pr = lr[x], pg = lg[x], pb = lb[x]
                                if min(pr, pg, pb) >= 0 && max(pr, pg, pb) <= 1 { continue }
                                if min(pr, pg, pb) < -e || max(pr, pg, pb) > 1 + e { outside += 1 }     // as GamutFit.outside
                                let f = GamutFit.fit(pr, pg, pb, luma: luma, fit)
                                lr[x] = f.0; lg[x] = f.1; lb[x] = f.2
                            }
                        }
                    } }
                    lin.withUnsafeMutableBufferPointer { l in codes.withUnsafeMutableBufferPointer { c in
                        encodeSRGB(l.baseAddress!, count: total, into: c.baseAddress!)
                    } }
                    let row = (origin + y * bytesPerRow).assumingMemoryBound(to: UInt16.self)
                    for x in 0..<width { row[x * 3] = codes[x]; row[x * 3 + 1] = codes[width + x]; row[x * 3 + 2] = codes[2 * width + x] }
                }
                return outside
            }
            for y in 0..<height {
                let row = (origin + y * bytesPerRow).assumingMemoryBound(to: UInt16.self)
                for x in 0..<width {
                    let i = (y * width + x) * 4
                    var v = SIMD3(Float(px[i]), Float(px[i + 1]), Float(px[i + 2]))
                    if space == .displayP3 {
                        guard v.min() < encodedLow || v.max() > encodedHigh else { continue }       // NaN fails both tests
                        outside += 1
                        if fit == .clip { continue }
                    }
                    v = simd_clamp(v, SIMD3(repeating: -4), SIMD3(repeating: 4))
                    let linear = SIMD3(decode(v.x), decode(v.y), decode(v.z))
                    let fitted = GamutFit.fit(linear, luma: GamutFit.p3Luma, fit)
                    for c in 0..<3 { row[x * 3 + c] = UInt16((encode(fitted[c]) * 65535).rounded()) }
                }
            }
            return outside
        }
    }

    /// One tile's half-float RGBA pixels into the 16-bit RGB raster at `origin`. Accelerate does the per-pixel work, so a
    /// 48 MP export stays fast even in an unoptimised (Debug) build.
    static func copy(_ texture: MTLTexture, into origin: UnsafeMutableRawPointer, bytesPerRow: Int) {
        var halves = [Float16](repeating: 0, count: texture.width * texture.height * 4)
        halves.withUnsafeMutableBytes {
            texture.getBytes($0.baseAddress!, bytesPerRow: texture.width * 8, from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
        }
        halves.withUnsafeMutableBufferPointer { copy($0, width: texture.width, height: texture.height, into: origin, bytesPerRow: bytesPerRow) }
    }

    /// RGBA half floats, row-major, into 16-bit RGB rows. Values are clamped to 0...1; NaN becomes 0.
    static func copy(_ pixels: UnsafeMutableBufferPointer<Float16>, width: Int, height: Int, into origin: UnsafeMutableRawPointer, bytesPerRow: Int) {
        let n = vImagePixelCount(pixels.count)
        // Half float straight to 16 bits (clamped, NaN to 0: the bad-pixel test checks it); then drop alpha into the raster.
        var rgba16 = [UInt16](repeating: 0, count: pixels.count)
        rgba16.withUnsafeMutableBufferPointer { u in
            var src = vImage_Buffer(data: pixels.baseAddress, height: 1, width: n, rowBytes: pixels.count * 2)
            var dst = vImage_Buffer(data: u.baseAddress, height: 1, width: n, rowBytes: pixels.count * 2)
            vImageConvert_16Fto16U(&src, &dst, vImage_Flags(kvImageNoFlags))
            var rgba = vImage_Buffer(data: u.baseAddress, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width * 8)
            var rgb = vImage_Buffer(data: origin, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: bytesPerRow)
            vImageConvert_RGBA16UtoRGB16U(&rgba, &rgb, vImage_Flags(kvImageNoFlags))
        }
    }
}

/// The HDR gain at half size, `ceil(w/2)` × `ceil(h/2)`: each cell the mean gain of its 2×2 block of pixels, fewer at an odd
/// edge. About 24 MB at 48 MP, the only new full-frame-scale allocation an HDR export makes.
struct GainBuffer {
    let width: Int, height: Int
    private(set) var cells: [Float16]
    var byteCount: Int { cells.count * MemoryLayout<Float16>.stride }

    /// For a picture `width` × `height`.
    init(width: Int, height: Int) {
        self.width = (width + 1) / 2; self.height = (height + 1) / 2
        cells = [Float16](repeating: 1, count: self.width * self.height)
    }

    /// A tile's RGBA half floats, its alpha the gain, placed at (`x`, `y`). Tile origins are even, so no block straddles two tiles.
    /// A NaN or infinite gain counts as 1.
    mutating func add(_ px: UnsafeBufferPointer<Float16>, width w: Int, height h: Int, x: Int, y: Int) {
        assert(x % 2 == 0 && y % 2 == 0, "a tile at an odd origin would split its blocks")
        // Accelerate does the usual tile (even sides, every gain finite), so a 48 MP export stays fast in a Debug build.
        let n = w * h, flags = vImage_Flags(kvImageNoFlags), stride = width
        var bits = [UInt16](repeating: 0, count: n), a = [Float](repeating: 0, count: n), sum: Float = 0
        bits.withUnsafeMutableBytes { b in a.withUnsafeMutableBytes { f in
            var rgba = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: px.baseAddress!), height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w * 8)
            var plane = vImage_Buffer(data: b.baseAddress, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w * 2)
            var floats = vImage_Buffer(data: f.baseAddress, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w * 4)
            vImageExtractChannel_ARGB16U(&rgba, &plane, 3, flags)
            vImageConvert_Planar16FtoPlanarF(&plane, &floats, flags)
        } }
        vDSP_sve(a, 1, &sum, vDSP_Length(n))
        cells.withUnsafeMutableBufferPointer { out in a.withUnsafeBufferPointer { a in
            let g = a.baseAddress!
            if sum.isFinite, w % 2 == 0, h % 2 == 0 {
                let half = vDSP_Length(w / 2)
                var row = [Float](repeating: 0, count: w / 2), quarter: Float = 0.25
                row.withUnsafeMutableBufferPointer { r in
                    let m = r.baseAddress!
                    for cy in 0..<h / 2 {
                        let r0 = g + 2 * cy * w, r1 = r0 + w
                        vDSP_vadd(r0, 2, r0 + 1, 2, m, 1, half)
                        vDSP_vadd(r1, 2, m, 1, m, 1, half)
                        vDSP_vadd(r1 + 1, 2, m, 1, m, 1, half)
                        vDSP_vsmul(m, 1, &quarter, m, 1, half)
                        var src = vImage_Buffer(data: m, height: 1, width: half, rowBytes: w / 2 * 4)
                        var dst = vImage_Buffer(data: out.baseAddress! + (y / 2 + cy) * stride + x / 2, height: 1, width: half, rowBytes: w / 2 * 2)
                        vImageConvert_PlanarFtoPlanar16F(&src, &dst, flags)
                    }
                }
                return
            }
            for cy in 0..<(h + 1) / 2 { for cx in 0..<(w + 1) / 2 {
                var total: Float = 0, count: Float = 0
                for py in 2 * cy..<min(2 * cy + 2, h) { for qx in 2 * cx..<min(2 * cx + 2, w) {
                    let v = g[py * w + qx]
                    total += v.isFinite ? v : 1; count += 1
                } }
                out[(y / 2 + cy) * stride + x / 2 + cx] = Float16(total / count)
            } }
        } }
    }
}

/// The output raster, in a memory-mapped scratch file rather than ordinary memory: 48 MP at 16 bits a channel is about 290 MB.
final class MappedRaster: @unchecked Sendable {   // used only inside one export call; bytes are written before the provider reads them
    let bytes: UnsafeMutableRawPointer
    private let byteCount: Int
    private var handedOff = false

    init(byteCount: Int) throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("export-\(UUID().uuidString).raw").path
        let fd = open(path, O_RDWR | O_CREAT | O_EXCL, 0o600)
        guard fd >= 0 else { throw ExportError.noScratchSpace }
        defer { close(fd); unlink(path) }               // the mapping keeps the space alive; the name goes now, success or failure
        // ftruncate alone leaves the file sparse, and a full disk would then SIGBUS a write into the mapping: reserve first.
        // APFS refuses contiguous space even for small files (ENOSPC), so fall back to any blocks.
        var space = fstore_t(fst_flags: UInt32(F_ALLOCATECONTIG | F_ALLOCATEALL), fst_posmode: F_PEOFPOSMODE,
                             fst_offset: 0, fst_length: off_t(byteCount), fst_bytesalloc: 0)
        if fcntl(fd, F_PREALLOCATE, &space) == -1 {
            space.fst_flags = UInt32(F_ALLOCATEALL)
            guard fcntl(fd, F_PREALLOCATE, &space) != -1 else { throw ExportError.noScratchSpace }
        }
        guard ftruncate(fd, off_t(byteCount)) == 0,
              let p = mmap(nil, byteCount, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0), p != MAP_FAILED
        else { throw ExportError.noScratchSpace }
        bytes = p
        self.byteCount = byteCount
    }

    /// Core Graphics reads the mapped bytes directly and unmaps them when it lets go of the provider.
    func provider() -> CGDataProvider? {
        guard let provider = CGDataProvider(dataInfo: nil, data: bytes, size: byteCount,
                                            releaseData: { _, data, size in munmap(UnsafeMutableRawPointer(mutating: data), size) })
        else { return nil }
        handedOff = true
        return provider
    }

    deinit { if !handedOff { munmap(bytes, byteCount) } }
}
