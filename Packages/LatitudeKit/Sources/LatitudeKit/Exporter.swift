import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ExportFormat: Sendable { case heif10, jpeg }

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

    /// Writes a Display P3 file with its colour profile embedded. Returns the file's pixel size.
    @discardableResult
    public func export(_ id: UUID, recipe: Recipe? = nil, source: Source = .sensorRAW, format: ExportFormat = .heif10,
                       to url: URL, onTile: (@Sendable (Int, Int) -> Void)? = nil) async throws -> CGSize {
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
                Self.copy(gpu.read(texture), width: w, height: h, into: raster.bytes + y * bytesPerRow + x * 6, bytesPerRow: bytesPerRow)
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
        let options: [CFString: Any] = format == .heif10 ? [kCGImagePropertyDepth: 10] : [kCGImageDestinationLossyCompressionQuality: 0.95]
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

    /// One tile's float RGBA rows into the 16-bit RGB raster at `origin`.
    static func copy(_ pixels: [Float], width: Int, height: Int, into origin: UnsafeMutableRawPointer, bytesPerRow: Int) {
        for row in 0..<height {
            let out = (origin + row * bytesPerRow).assumingMemoryBound(to: UInt16.self)
            for i in 0..<(width * 3) { out[i] = sample16(pixels[(row * width + i / 3) * 4 + i % 3]).littleEndian }
        }
    }

    /// A display value as a 16-bit sample: clamped to 0...1, NaN as 0 (UInt16(NaN) would trap).
    static func sample16(_ v: Float) -> UInt16 {
        v.isNaN ? 0 : UInt16(min(max(v, 0), 1) * 65535 + 0.5)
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
