import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import Metal
import UniformTypeIdentifiers
import Synchronization

public enum RawError: Error, Equatable { case unreadable, outOfBounds }

/// Turns a RAW file into an upright, linear, scene-referred half-float texture with the camera's look switched off.
public struct RawDecoder: Sendable {
    public struct Options: Sendable {
        var classicDecoder = false
        /// The longer side of the decoded image, in pixels. nil, zero or negative means full size.
        public var longEdge: Int? = nil
        /// false switches Core Image's lens correction off; true leaves the file's own default alone.
        public var lensCorrection = true
        /// The store's layer the file is read from (.sensorRAW or .proRAW): the authority on which kind of profile applies.
        /// Nil falls back to the file's own local-tone-map flag.
        public var kind: Source? = nil
        /// The negative's `light`: a RAW is brought to the viewfinder's brightness by it.
        public var light: Light? = nil
        public init(longEdge: Int? = nil, lensCorrection: Bool = true, kind: Source? = nil, light: Light? = nil) {
            self.longEdge = longEdge; self.lensCorrection = lensCorrection; self.kind = kind; self.light = light
        }
        init(classicDecoder: Bool, longEdge: Int? = nil, lensCorrection: Bool = true) {
            self.classicDecoder = classicDecoder
            self.longEdge = longEdge
            self.lensCorrection = lensCorrection
        }
    }

    /// Test hook: how many times a RAW file has been opened (a CIRAWFilter made), process-wide.
    static let filesOpened = Mutex(0)
    /// Test hook: the lens-correction flag of the last RAW file opened, process-wide.
    static let lastLensCorrection = Mutex<Bool?>(nil)

    private let gpu: GPU
    private let context: CIContext
    private static let space = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!  // a built-in named space, present on every OS we support

    /// The profiles a RAW is matched against; `CameraProfiles.shipped` unless a test passes its own.
    private let profiles: [CameraProfile]

    public init(gpu: GPU, profiles: [CameraProfile] = CameraProfiles.shipped) {
        self.gpu = gpu
        self.profiles = profiles
        context = CIContext(mtlCommandQueue: gpu.developQueue, options: [
            .workingColorSpace: Self.space, .outputColorSpace: Self.space,
            .workingFormat: CIFormat.RGBAh, .cacheIntermediates: false,
        ])
    }

    public func decode(_ url: URL, _ options: Options = .init()) throws -> LinearImage {
        if let image = try processed(url) { return try decode(image, options) }
        return try decode(open(url, options), options)
    }

    /// The whole frame of a processed (non-RAW) image, already upright with its extent at the origin.
    /// Core Image scales it, since there is no decoder to do the work at the smaller size.
    func decode(_ image: CIImage, _ options: Options) throws -> LinearImage {
        let full = image.extent.size
        guard let longEdge = options.longEdge, longEdge > 0 else {
            return try render(image, size: full, fullSize: full, wholeFrame: true)
        }
        let scale = CGFloat(longEdge) / max(full.width, full.height)
        let size = full.width >= full.height
            ? CGSize(width: CGFloat(longEdge), height: max(1, (full.height * scale).rounded()))
            : CGSize(width: max(1, (full.width * scale).rounded()), height: CGFloat(longEdge))
        let fit = image.clampedToExtent()
            .transformed(by: CGAffineTransform(scaleX: size.width / full.width, y: size.height / full.height))
            .cropped(to: CGRect(origin: .zero, size: size))
        return try render(fit, size: size, fullSize: full, wholeFrame: true)
    }

    /// A file that is not a RAW (the camera's own HEIF or JPEG), upright, with its extent at the origin; nil for a RAW file,
    /// which takes the RAW path unchanged. Rendering through `context` colour-manages it from its embedded profile into the
    /// working space, so it lands as linear light like a RAW does. The camera already gave it a tone curve, so the develop
    /// pass's curve is undone here, as the viewfinder's frames are, or the still would get two curves and come out dark.
    /// Told apart by the file's name (the store names the layers), not its bytes: CIRAWFilter opens HEIF and JPEG too, and a
    /// file named as a RAW, or with no image type in its name, keeps the RAW path whatever it holds.
    func processed(_ url: URL) throws -> CIImage? {
        guard Self.isProcessed(url) else { return nil }
        guard let image = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]),
              !image.extent.isEmpty, !image.extent.isInfinite else { throw RawError.unreadable }
        return try DisplayCurveUndo.apply(to: image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY)))
    }

    /// True for a file named as a non-RAW image (see `processed`).
    static func isProcessed(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .image) && !type.conforms(to: .rawImage)
    }

    /// The profile for a RAW already open: its model and lens from the filter's own properties, its kind from `kind` (the store's
    /// layer) or, when none is given, from the local tone map.
    func profile(for f: CIRAWFilter, kind: Source? = nil) -> CameraProfile? {
        guard !profiles.isEmpty, let id = CameraProfiles.identity(f.properties, kind: kind ?? CameraProfiles.guessedKind(of: f))
        else { return nil }
        return CameraProfiles.profile(model: id.model, lens: id.lens, kind: id.kind, in: profiles)
    }

    /// The whole frame from a file already open. Leaves the filter at full scale, ready for `upright`.
    func decode(_ f: CIRAWFilter, _ options: Options) throws -> LinearImage {
        let full = try upright(f, kind: options.kind).extent.size
        guard let longEdge = options.longEdge, longEdge > 0 else {
            return try render(upright(f, kind: options.kind, light: options.light), size: full, fullSize: full, wholeFrame: true)
        }
        let scale = CGFloat(longEdge) / max(full.width, full.height)
        let size = full.width >= full.height
            ? CGSize(width: CGFloat(longEdge), height: max(1, (full.height * scale).rounded()))
            : CGSize(width: max(1, (full.width * scale).rounded()), height: CGFloat(longEdge))
        f.scaleFactor = Float(min(1, scale))            // let the decoder do the work at the smaller size
        defer { f.scaleFactor = 1 }
        let image = try upright(f, kind: options.kind, light: options.light)
        // Clamp first so edge pixels sample real neighbours, not transparent ones, then crop back to the target.
        let fit = image.clampedToExtent()
            .transformed(by: CGAffineTransform(scaleX: size.width / image.extent.width, y: size.height / image.extent.height))
            .cropped(to: CGRect(origin: .zero, size: size))
        return try render(fit, size: size, fullSize: full, wholeFrame: true)
    }

    /// The white the camera measured for this frame; D65 (6504 K) for a processed file, which has no as-shot white.
    public func asShot(_ url: URL) throws -> WhitePoint {
        if try processed(url) != nil { return .d65 }
        return asShot(try open(url))
    }

    func asShot(_ f: CIRAWFilter) -> WhitePoint {
        let c = f.neutralChromaticity
        return WhitePoint(xy: [Double(c.x), Double(c.y)], kelvin: Double(f.neutralTemperature))
    }

    /// The upright full size `decode` reports as `fullSize`, from the same filter and orientation, without rendering.
    public func fullSize(_ url: URL, _ options: Options = .init()) throws -> CGSize {
        if let image = try processed(url) { return image.extent.size }
        return try upright(open(url, options), kind: options.kind).extent.size
    }

    /// One tile of the full-size image, in full-size pixel coordinates with the origin top-left.
    /// `options.longEdge` is ignored: a tile is always at full size.
    /// Throws `RawError.outOfBounds` for a region that is empty, not finite, not on whole pixels, or not fully inside the image.
    public func decode(_ url: URL, region: CGRect, _ options: Options = .init()) throws -> LinearImage {
        let region = try Self.pixelAligned(region)     // checked before opening the file
        if let image = try processed(url) { return try decode(image, region: region) }
        return try decode(upright(open(url, options), kind: options.kind, light: options.light), region: region)
    }

    /// One tile, as above, from the upright image of a file already open. A CIImage is a recipe for pixels, not pixels:
    /// each call decodes only what its region needs.
    func decode(_ image: CIImage, region: CGRect) throws -> LinearImage {
        let region = try Self.pixelAligned(region)
        let full = image.extent.size
        let ciRect = try Self.coreImageRect(of: region, in: full)
        let tile = image.cropped(to: ciRect).transformed(by: CGAffineTransform(translationX: -ciRect.minX, y: -ciRect.minY))
        return try render(tile, size: region.size, fullSize: full, wholeFrame: false)
    }

    /// The region with float noise removed; throws unless it is finite, non-empty and on whole pixels.
    static func pixelAligned(_ region: CGRect) throws -> CGRect {
        // CGRect.infinite and .null are built from huge but finite numbers, so they need their own checks.
        guard !region.isInfinite, !region.isNull else { throw RawError.outOfBounds }
        let v = [region.origin.x, region.origin.y, region.size.width, region.size.height]
        guard v.allSatisfy({ $0.isFinite && abs($0 - $0.rounded()) < 0.001 }) else { throw RawError.outOfBounds }
        let r = CGRect(x: v[0].rounded(), y: v[1].rounded(), width: v[2].rounded(), height: v[3].rounded())
        guard r.width > 0, r.height > 0 else { throw RawError.outOfBounds }
        return r
    }

    /// A top-left-origin region as a Core Image (bottom-left-origin) rect; throws unless it lies inside `full`.
    static func coreImageRect(of region: CGRect, in full: CGSize) throws -> CGRect {
        guard CGRect(origin: .zero, size: full).contains(region) else { throw RawError.outOfBounds }
        return CGRect(x: region.minX, y: full.height - region.maxY, width: region.width, height: region.height)
    }

    /// The stops a Bayer RAW is developed over its bare decode, measured on iPhone files against the viewfinder at the shutter.
    /// Back cameras: +0.7, whatever the file's BaselineExposure (0 to 3.9 measured). The front camera is exposed 2 to 3 stops under and
    /// says so there: its viewfinder showed that less 0.4, within half a stop on six selfies.
    static func bayerExposure(baseline: Float, isFront: Bool) -> Float { isFront ? max(0.7, baseline - 0.4) : 0.7 }

    /// What brings a RAW to the brightness and contrast of `shown`, the viewfinder at the shutter in the neutral recipe.
    /// The camera lifts its own picture by up to four stops in dim light and adds contrast, and the RAW says neither. The spread of tones
    /// is compared, not the pixels: the two differ in framing and may be mirrored. Nil when either is all black.
    public func light(of raw: URL, kind: Source, shown: CGImage) throws -> Light? {
        let shown = try decode(DisplayCurveUndo.apply(to: CIImage(cgImage: shown)), .init(longEdge: 64))
        return try Light(from: tones(decode(raw, .init(longEdge: 64, kind: kind))), to: tones(shown))
    }

    /// The stops from mid grey below which 10, 20, ... 90 % of the picture lies; empty for one with nothing above black.
    private func tones(_ image: LinearImage) -> [Double] {
        let t = image.texture
        var px = [Float16](repeating: 0, count: t.width * t.height * 4)
        px.withUnsafeMutableBytes { t.getBytes($0.baseAddress!, bytesPerRow: t.width * 8, from: MTLRegionMake2D(0, 0, t.width, t.height), mipmapLevel: 0) }
        let stops = stride(from: 0, to: px.count, by: 4).map { 0.2290 * Double(px[$0]) + 0.6917 * Double(px[$0 + 1]) + 0.0793 * Double(px[$0 + 2]) }
            .filter { $0 > 1e-5 }.map { log2($0 / 0.18) }.sorted()
        return stops.isEmpty ? [] : (1...9).map { stops[(stops.count - 1) * $0 / 10] }
    }

    /// Opens the file: one CIRAWFilter with the camera's tone curve switched off; a ProRAW keeps its exposure and local tone map, a Bayer RAW gets `bayerExposure`. Its `upright` image renders any number of regions.
    func open(_ url: URL, _ options: Options = .init()) throws -> CIRAWFilter {
        Self.filesOpened.withLock { $0 += 1 }
        Self.lastLensCorrection.withLock { $0 = options.lensCorrection }
        guard let f = CIRAWFilter(imageURL: url), f.nativeSize.width > 0, f.nativeSize.height > 0 else {
            throw RawError.unreadable
        }
        f.shadowBias = 0
        f.boostAmount = 0
        f.isGamutMappingEnabled = false
        f.extendedDynamicRangeAmount = 1
        // Boost stays off: it is the camera's global tone curve, and the develop pass draws its own.
        // A ProRAW (it has a local tone map) carries the camera's rendering intent: its baselineExposure is the gain applied past
        // the sensor (several stops in dim light) and its tone map lifts the mid tones. The viewfinder showed both, so both stay;
        // the map is per pixel, so tiles agree. A Bayer RAW has no such map and gets a measured exposure in its place.
        if !f.isLocalToneMapSupported {
            let exif = f.properties[kCGImagePropertyExifDictionary as String] as? [AnyHashable: Any]
            let lens = (exif?[kCGImagePropertyExifLensModel as String] ?? exif?[kCGImagePropertyExifLensModel]) as? String
            f.exposure = Self.bayerExposure(baseline: f.baselineExposure, isFront: lens?.localizedCaseInsensitiveContains("front") == true)
            f.baselineExposure = 0
        }
        if !options.lensCorrection { f.isLensCorrectionEnabled = false }
        if options.classicDecoder {
            // The header does not say which version is the machine-learning one. Version 9 is assumed because it arrived
            // (OS 27) with the on-demand model download APIs. On an OS with no version 9 this option changes nothing.
            // supportedDecoderVersions is sorted oldest first.
            var ml: Set<CIRAWDecoderVersion> = []
            if #available(macOS 27, iOS 27, *) { ml = [.version9, .version9DNG] }
            guard let classic = f.supportedDecoderVersions.last(where: { !ml.contains($0) }) else { throw RawError.unreadable }
            f.decoderVersion = classic
        }
        return f
    }

    /// The filter's output, already turned upright by its orientation, moved so its extent starts at zero.
    func upright(_ f: CIRAWFilter, kind: Source? = nil, light: Light? = nil) throws -> CIImage {
        guard var image = f.outputImage, !image.extent.isEmpty, !image.extent.isInfinite else { throw RawError.unreadable }
        if let profile = profile(for: f, kind: kind) { image = profile.apply(to: image) }   // the one place a RAW is profiled: every path goes through here
        if let light { image = try light.apply(to: image) }
        return image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
    }

    /// Renders `image` (extent at the origin, `size` big) into a fresh texture, top row first.
    /// `wholeFrame` turns on the blank-frame check; a tile may honestly be black (night sky, black border), so tiles skip it.
    func render(_ image: CIImage, size: CGSize, fullSize: CGSize, wholeFrame: Bool) throws -> LinearImage {
        let texture = try gpu.texture(width: Int(size.width.rounded()), height: Int(size.height.rounded()))
        let destination = CIRenderDestination(mtlTexture: texture, commandBuffer: nil)
        destination.colorSpace = Self.space
        destination.isFlipped = true                    // Metal rows run top-down, Core Image's bottom-up
        do {
            _ = try context.startTask(toRender: image, to: destination).waitUntilCompleted()
        } catch {
            throw RawError.unreadable
        }
        // An all-zero frame is unreadable: Core Image renders missing data as black without an error, and a real exposure has noise above zero.
        if wholeFrame, try !hasSignal(texture) { throw RawError.unreadable }
        return LinearImage(texture: texture, fullSize: fullSize)
    }

    /// True when any RGB value anywhere in the texture is non-zero. Exact: CIAreaMinMax reduces the whole texture on the GPU,
    /// and only its two result pixels (the minimum and the maximum) come back to the CPU.
    func hasSignal(_ texture: MTLTexture) throws -> Bool {
        guard let image = CIImage(mtlTexture: texture, options: [.colorSpace: Self.space]) else { throw RawError.unreadable }
        let minMax = CIFilter.areaMinMax()
        minMax.inputImage = image
        minMax.extent = image.extent
        guard let out = minMax.outputImage else { throw RawError.unreadable }
        var px = [Float16](repeating: 0, count: 8)      // two RGBA pixels: minimum, then maximum
        px.withUnsafeMutableBytes {
            context.render(out, toBitmap: $0.baseAddress!, rowBytes: 16, bounds: CGRect(x: 0, y: 0, width: 2, height: 1),
                           format: .RGBAh, colorSpace: Self.space)
        }
        // Negative values are real signal in extended range, so both the minimum and the maximum are checked.
        return [0, 1, 2, 4, 5, 6].contains { px[$0] != 0 }
    }
}
