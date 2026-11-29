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
        let full = try await developer.fullSize(id, source: source)
        // Only whole-frame decodes check for a blank frame, so a corrupt file fails here instead of exporting black.
        _ = try await developer.preview(id, recipe: recipe, source: source, longEdge: 256)

        let width = Int(full.width), height = Int(full.height), edge = Self.tileEdge
        let bytesPerRow = width * 6                     // RGB, 16 bits a channel
        let raster = try MappedRaster(byteCount: bytesPerRow * height)
        let columns = (width + edge - 1) / edge, rows = (height + edge - 1) / edge
        for ty in 0..<rows { for tx in 0..<columns {
            let x = tx * edge, y = ty * edge, w = min(edge, width - x), h = min(edge, height - y)
            // One tile at a time: this texture is released at the end of the iteration, before the next is made.
            let texture = try await developer.tile(id, recipe: recipe, source: source, region: CGRect(x: x, y: y, width: w, height: h))
            let pixels = gpu.read(texture)
            for row in 0..<h {
                let out = (raster.bytes + (y + row) * bytesPerRow + x * 6).assumingMemoryBound(to: UInt16.self)
                for col in 0..<w { for c in 0..<3 {
                    let v = min(max(pixels[(row * w + col) * 4 + c], 0), 1)
                    out[col * 3 + c] = UInt16(v * 65535 + 0.5).littleEndian
                } }
            }
            onTile?(ty * columns + tx + 1, rows * columns)
        } }

        guard let space = CGColorSpace(name: CGColorSpace.displayP3), let provider = raster.provider(),
              let image = CGImage(width: width, height: height, bitsPerComponent: 16, bitsPerPixel: 48, bytesPerRow: bytesPerRow,
                                  space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue | CGBitmapInfo.byteOrder16Little.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { throw ExportError.couldNotWrite }

        let type: UTType = format == .heif10 ? .heic : .jpeg
        let options: [CFString: Any] = format == .heif10 ? [kCGImagePropertyDepth: 10] : [kCGImageDestinationLossyCompressionQuality: 0.95]
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else { throw ExportError.couldNotWrite }
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ExportError.couldNotWrite }
        return full
    }
}

/// The output raster, in a memory-mapped scratch file rather than ordinary memory: 48 MP at 16 bits a channel is about 290 MB.
private final class MappedRaster: @unchecked Sendable {   // used only inside one export call; bytes are written before the provider reads them
    let bytes: UnsafeMutableRawPointer
    private let byteCount: Int
    private var handedOff = false

    init(byteCount: Int) throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("export-\(UUID().uuidString).raw").path
        let fd = open(path, O_RDWR | O_CREAT | O_EXCL, 0o600)
        guard fd >= 0 else { throw ExportError.noScratchSpace }
        defer { close(fd); unlink(path) }               // the mapping keeps the space alive; the name goes now, success or failure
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
