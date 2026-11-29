import CoreImage
import Foundation
import Metal

public enum RawError: Error, Equatable { case unreadable }

/// Turns a RAW file into an upright, linear, scene-referred half-float texture with the camera's look switched off.
public struct RawDecoder: Sendable {
    public struct Options: Sendable {
        public var classicDecoder = false
        public var longEdge: Int? = nil                 // nil = full size
        public init(classicDecoder: Bool = false, longEdge: Int? = nil) {
            self.classicDecoder = classicDecoder
            self.longEdge = longEdge
        }
    }

    private let gpu: GPU
    private let context: CIContext
    private static let space = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!

    public init(gpu: GPU) {
        self.gpu = gpu
        context = CIContext(mtlCommandQueue: gpu.queue, options: [
            .workingColorSpace: Self.space, .outputColorSpace: Self.space,
            .workingFormat: CIFormat.RGBAh, .cacheIntermediates: false,
        ])
    }

    public func decode(_ url: URL, _ options: Options = .init()) throws -> LinearImage {
        let probe = try filter(url, options)
        let full = try upright(probe).extent.size
        guard let longEdge = options.longEdge, longEdge > 0 else {
            return try render(upright(probe), size: full, fullSize: full)
        }
        let scale = CGFloat(longEdge) / max(full.width, full.height)
        let size = full.width >= full.height
            ? CGSize(width: CGFloat(longEdge), height: max(1, (full.height * scale).rounded()))
            : CGSize(width: max(1, (full.width * scale).rounded()), height: CGFloat(longEdge))
        let small = try filter(url, options)
        small.scaleFactor = Float(min(1, scale))        // let the decoder do the work at the smaller size
        let image = try upright(small)
        let fit = image.transformed(by: CGAffineTransform(scaleX: size.width / image.extent.width,
                                                          y: size.height / image.extent.height))
        return try render(fit, size: size, fullSize: full)
    }

    /// One tile of the full-size image, in full-size pixel coordinates with the origin top-left.
    public func decode(_ url: URL, region: CGRect, _ options: Options = .init()) throws -> LinearImage {
        let image = try upright(filter(url, options))
        let full = image.extent.size
        let region = region.integral
        // Core Image's origin is bottom-left: flip the tile's y before cropping.
        let ciRect = CGRect(x: region.minX, y: full.height - region.maxY, width: region.width, height: region.height)
        let tile = image.cropped(to: ciRect).transformed(by: CGAffineTransform(translationX: -ciRect.minX, y: -ciRect.minY))
        return try render(tile, size: region.size, fullSize: full)
    }

    private func filter(_ url: URL, _ options: Options) throws -> CIRAWFilter {
        guard let f = CIRAWFilter(imageURL: url), f.nativeSize.width > 0, f.nativeSize.height > 0 else {
            throw RawError.unreadable
        }
        f.baselineExposure = 0
        f.shadowBias = 0
        f.boostAmount = 0
        f.localToneMapAmount = 0
        f.isGamutMappingEnabled = false
        f.extendedDynamicRangeAmount = 1
        if options.classicDecoder {
            // Version 9 (OS 27+) is the machine-learning decoder; before 27 every version is classic. The list is sorted oldest first.
            var ml: Set<CIRAWDecoderVersion> = []
            if #available(macOS 27, iOS 27, *) { ml = [.version9, .version9DNG] }
            guard let classic = f.supportedDecoderVersions.last(where: { !ml.contains($0) }) else { throw RawError.unreadable }
            f.decoderVersion = classic
        }
        return f
    }

    /// The filter's output, already turned upright by its orientation, moved so its extent starts at zero.
    private func upright(_ f: CIRAWFilter) throws -> CIImage {
        guard let image = f.outputImage, !image.extent.isEmpty, !image.extent.isInfinite else { throw RawError.unreadable }
        return image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
    }

    /// Renders `image` (extent at the origin, `size` big) into a fresh texture, top row first.
    func render(_ image: CIImage, size: CGSize, fullSize: CGSize) throws -> LinearImage {
        let texture = try gpu.texture(width: Int(size.width.rounded()), height: Int(size.height.rounded()))
        let destination = CIRenderDestination(mtlTexture: texture, commandBuffer: nil)
        destination.colorSpace = Self.space
        destination.isFlipped = true                    // Metal rows run top-down, Core Image's bottom-up
        do {
            _ = try context.startTask(toRender: image, to: destination).waitUntilCompleted()
        } catch {
            throw RawError.unreadable
        }
        return LinearImage(texture: texture, fullSize: fullSize)
    }
}
