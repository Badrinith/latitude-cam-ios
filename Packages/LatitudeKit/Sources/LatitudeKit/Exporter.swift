import Accelerate
import CoreGraphics
import Foundation
import ImageIO
import Metal
import UniformTypeIdentifiers

public enum ExportFormat: Sendable { case heif10, jpeg }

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
    public init(shotAt: Date, timeZone: TimeZone = .current, exposureSeconds: Double? = nil, iso: Double? = nil, fNumber: Double? = nil,
                focalLengthMM: Double? = nil, lensModel: String? = nil, make: String = "Apple", model: String) {
        self.shotAt = shotAt; self.timeZone = timeZone; self.exposureSeconds = exposureSeconds; self.iso = iso
        self.fNumber = fNumber; self.focalLengthMM = focalLengthMM; self.lensModel = lensModel; self.make = make; self.model = model
    }

    /// The ImageIO property dictionaries: EXIF and TIFF, with the shot's local time and its offset from UTC.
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
        let tiff: [CFString: Any] = [kCGImagePropertyTIFFMake: make, kCGImagePropertyTIFFModel: model,
                                     kCGImagePropertyTIFFSoftware: "Latitude", kCGImagePropertyTIFFDateTime: date]
        return [kCGImagePropertyExifDictionary: exif, kCGImagePropertyTIFFDictionary: tiff]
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
                       to url: URL, metadata: CaptureMetadata? = nil, onTile: (@Sendable (Int, Int) -> Void)? = nil) async throws -> CGSize {
        let full: CGSize, raster: MappedRaster, bytesPerRow: Int
        do {
            // One session for the whole export: the file is opened and the recipe read once, so a recipe saved
            // meanwhile cannot reach later tiles. It is released when this block ends, before the file is written.
            // Only whole-frame decodes check for a blank frame, so a corrupt file fails here instead of exporting black.
            let session = try await developer.session(id, recipe: recipe, source: source, checkWholeFrame: true)
            full = session.fullSize
            let width = Int(full.width), height = Int(full.height), edge = Self.tileEdge
            let (rowBytes, rowOverflow) = width.multipliedReportingOverflow(by: 6)     // RGB, 16 bits a channel
            let (byteCount, sizeOverflow) = rowBytes.multipliedReportingOverflow(by: height)
            guard !rowOverflow, !sizeOverflow else { throw ExportError.noScratchSpace }
            bytesPerRow = rowBytes
            raster = try MappedRaster(byteCount: byteCount)
            let columns = (width + edge - 1) / edge, rows = (height + edge - 1) / edge
            for ty in 0..<rows { for tx in 0..<columns {
                try Task.checkCancellation()
                let x = tx * edge, y = ty * edge, w = min(edge, width - x), h = min(edge, height - y)
                // One tile at a time: this texture is released at the end of the iteration, before the next is made.
                let texture = try session.tile(CGRect(x: x, y: y, width: w, height: h))
                Self.copy(texture, into: raster.bytes + y * bytesPerRow + x * 6, bytesPerRow: bytesPerRow)
                onTile?(ty * columns + tx + 1, rows * columns)
            } }
        }
        let width = Int(full.width), height = Int(full.height)

        guard let space = CGColorSpace(name: CGColorSpace.displayP3), let provider = raster.provider(),
              let image = CGImage(width: width, height: height, bitsPerComponent: 16, bitsPerPixel: 48, bytesPerRow: bytesPerRow,
                                  space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue | CGBitmapInfo.byteOrder16Little.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { throw ExportError.couldNotWrite }

        let type: UTType = format == .heif10 ? .heic : .jpeg
        var options: [CFString: Any] = format == .heif10 ? [kCGImagePropertyDepth: 10] : [kCGImageDestinationLossyCompressionQuality: 0.95]
        options[kCGImagePropertyOrientation] = 1           // the pixels are already upright
        if let metadata { options.merge(metadata.properties) { $1 } }
        // Write beside the destination, then swap it in, so a failed write never touches a file already at `url`.
        let temporary = url.deletingLastPathComponent().appendingPathComponent(".export-\(UUID().uuidString).\(url.pathExtension)")
        defer { try? FileManager.default.removeItem(at: temporary) }     // gone already after a successful move
        guard let destination = CGImageDestinationCreateWithURL(temporary as CFURL, type.identifier as CFString, 1, nil) else { throw ExportError.couldNotWrite }
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ExportError.couldNotWrite }
        do {
            if FileManager.default.fileExists(atPath: url.path) { _ = try FileManager.default.replaceItemAt(url, withItemAt: temporary) }
            else { try FileManager.default.moveItem(at: temporary, to: url) }
        } catch { throw ExportError.couldNotWrite }
        return full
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
