import AVFoundation
import CoreImage
import ImageIO
import Metal
import os
import Vision

/// Finds the picture's subject: a single-channel matte, 1 on the subject, at any size, upright as the picture given. Nil when
/// there is none. Only Apple's own recognition (plan 7B, "Nothing generative"); a seam for tests.
public protocol SubjectFinder: Sendable {
    func matte(of image: CGImage) async throws -> CGImage?
}

/// Vision's foreground-instance request, every instance joined (call 5).
public struct VisionSubjectFinder: SubjectFinder {
    public init() {}

    public func matte(of image: CGImage) async throws -> CGImage? {
        let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(cgImage: image)
        try handler.perform([request])
        guard let result = request.results?.first, !result.allInstances.isEmpty else { return nil }
        let (w, h, values) = MatteMaker.floats(try result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler))
        return MatteMaker.floatGrey(w, h, values)
    }
}

/// Makes a frame's Subject and Depth mattes (`MaskMattes`): r16Float, one channel, upright and uncropped, clamped to 0...1 here,
/// on the CPU, so the shader reads only values in range. The editor and every export make them through this one type.
public struct MatteMaker: Sendable {
    /// The long edge of the picture the subject is found in (call 5).
    public static let subjectEdge = 1536

    private let gpu: GPU
    private let store: NegativeStore
    private let developer: Developer
    private let finder: SubjectFinder
    private static let log = Logger(subsystem: "com.latitude.cam.two", category: "mattes")

    public init(gpu: GPU, store: NegativeStore, developer: Developer, finder: SubjectFinder = VisionSubjectFinder()) {
        self.gpu = gpu; self.store = store; self.developer = developer; self.finder = finder
    }

    /// The mattes `recipe`'s masks and lens blur read, and only those: a recipe with no Subject mask never runs Vision, and one with no Depth
    /// mask or lens blur never reads the depth layer. A matte that cannot be made is nil (an empty matte).
    public func mattes(for negative: Negative, recipe: Recipe) async -> MaskMattes {
        let kinds = Set(recipe.masks.map(\.kind))
        var m = MaskMattes.none
        if kinds.contains(.depth) || recipe.detail.blur > 0 { m.depth = await depth(for: negative) }
        if kinds.contains(.subject) {
            do { m.subject = try await subject(for: negative) }
            catch { Self.log.error("subject matte failed: \(error, privacy: .public)") }
        }
        return m
    }

    /// The depth layer's matte; nil for a frame saved without depth.
    public func depth(for negative: Negative) async -> MTLTexture? {
        guard negative.layers.contains(.depth) else { return nil }
        do { return try depth(from: try await store.url(for: .depth, of: negative.id)) }
        catch { Self.log.error("depth matte failed: \(error, privacy: .public)"); return nil }
    }

    /// The subject matte: the finder is given the negative's neutral develop (`Recipe.neutral`, no grain) from the layer it develops from,
    /// upright and uncropped, `subjectEdge` on its long side, whatever the frame's own recipe. Nil when no subject is found.
    public func subject(for negative: Negative) async throws -> MTLTexture? {
        let input = try await subjectInput(for: negative)
        try Task.checkCancellation()
        let start = ContinuousClock.now
        let found = try await finder.matte(of: input)
        let ms = (ContinuousClock.now - start) / .milliseconds(1)
        Self.log.notice("Vision subject matte took \(ms, format: .fixed(precision: 0), privacy: .public) ms, \(found == nil ? "nothing found" : "found", privacy: .public)")
        guard let found, let values = Self.drawn(found) else { return nil }
        return try texture(found.width, found.height, values)
    }

    private func subjectInput(for n: Negative) async throws -> CGImage {
        let open = try await developer.open(n.id, source: .chosen(for: n), longEdge: Self.subjectEdge, lensCorrection: Recipe.neutral.optics.lensCorrection)
        let rendered = try developer.render(open, recipe: .neutral, grain: false)
        // The texture holds display-encoded P3: Core Image must neither convert nor re-encode it. Its rows run top first, Core Image's bottom first.
        guard let space = CGColorSpace(name: CGColorSpace.displayP3), let ci = CIImage(mtlTexture: rendered, options: [.colorSpace: space]),
              let image = Self.context.createCGImage(ci.oriented(.downMirrored), from: ci.extent, format: .RGBA8, colorSpace: space)
        else { throw RawError.unreadable }
        return image
    }
    private static let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])

    /// A depth matte from `url`: the depth layer's TIFF (one Float32 channel), or a photo's disparity or depth auxiliary data
    /// (a Portrait photo), turned upright by the photo's orientation. Nil when the file holds neither. Normalised per frame
    /// (call 3): the 1st and 99th percentiles of the finite values map to 0 and 1, clamped; holes read 0 (far).
    public func depth(from url: URL) throws -> MTLTexture? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let w: Int, h: Int, values: [Float]
        if let info = (CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeDisparity)
                       ?? CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeDepth)) as? [AnyHashable: Any] {
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            let orientation = (properties?[kCGImagePropertyOrientation] as? UInt32).flatMap(CGImagePropertyOrientation.init) ?? .up
            let depth = try AVDepthData(fromDictionaryRepresentation: info)
            (w, h, values) = Self.floats(depth.converting(toDepthDataType: kCVPixelFormatType_DisparityFloat32).applyingExifOrientation(orientation).depthDataMap)
        } else if let image = CGImageSourceCreateImageAtIndex(source, 0, nil), image.bitsPerComponent == 32, image.bitsPerPixel == 32,
                  image.bitmapInfo.contains(.floatComponents), image.byteOrderInfo == .order32Little, let data = image.dataProvider?.data as Data? {
            // Read as stored, not drawn: drawing would colour-match and could clamp the disparity. Little-endian only, as DepthFile writes.
            (w, h) = (image.width, image.height)
            values = data.withUnsafeBytes { raw in
                (0..<h).flatMap { y in (0..<w).map { x in raw.loadUnaligned(fromByteOffset: y * image.bytesPerRow + x * 4, as: Float.self) } }
            }
        } else { return nil }
        return try texture(w, h, Self.normalised(values))
    }

    /// Call 3's normalisation. Every finite value equal, or none finite: all 0.
    static func normalised(_ values: [Float]) -> [Float] {
        let finite = values.filter(\.isFinite).sorted()
        guard !finite.isEmpty else { return [Float](repeating: 0, count: values.count) }
        let at = { (p: Double) in finite[Int((Double(finite.count - 1) * p).rounded())] }
        let low = at(0.01), high = at(0.99)
        guard high > low else { return [Float](repeating: 0, count: values.count) }
        return values.map { $0.isFinite ? ($0 - low) / (high - low) : 0 }
    }

    /// An r16Float matte, every value clamped to 0...1 (NaN to 0).
    private func texture(_ w: Int, _ h: Int, _ values: [Float]) throws -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Float, width: w, height: h, mipmapped: false)
        d.storageMode = .shared; d.usage = .shaderRead
        guard w > 0, h > 0, values.count == w * h, let t = gpu.device.makeTexture(descriptor: d) else { throw GPUError.outOfMemory }
        let halves = values.map { Float16($0.isNaN ? 0 : min(max($0, 0), 1)) }
        halves.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 2) }
        return t
    }

    /// A one-channel Float32 buffer's values, row by row.
    static func floats(_ buffer: CVPixelBuffer) -> (Int, Int, [Float]) {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer), stride = CVPixelBufferGetBytesPerRow(buffer)
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return (w, h, [Float](repeating: 0, count: w * h)) }
        return (w, h, (0..<h).flatMap { y in (0..<w).map { x in base.loadUnaligned(fromByteOffset: y * stride + x * 4, as: Float.self) } })
    }

    /// One Float32 channel as a linear-grey picture.
    static func floatGrey(_ w: Int, _ h: Int, _ values: [Float]) -> CGImage? {
        let info = CGBitmapInfo(rawValue: CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.none.rawValue)
        guard let space = CGColorSpace(name: CGColorSpace.linearGray),
              let provider = CGDataProvider(data: values.withUnsafeBytes { Data($0) } as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 32, bitsPerPixel: 32, bytesPerRow: w * 4, space: space, bitmapInfo: info,
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// Any picture's grey values, row by row from the top, drawn into one Float32 channel in its own grey space (no
    /// conversion), or linear grey for a colour one.
    static func drawn(_ image: CGImage) -> [Float]? {
        let w = image.width, h = image.height
        let space = image.colorSpace?.model == .monochrome ? image.colorSpace : CGColorSpace(name: CGColorSpace.linearGray)
        var values = [Float](repeating: 0, count: w * h)
        let info = CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.none.rawValue
        let ok = values.withUnsafeMutableBytes { buf -> Bool in
            guard let space, let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 32, bytesPerRow: w * 4,
                                                 space: space, bitmapInfo: info) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))      // a bitmap context's first row is the picture's top
            return true
        }
        return ok ? values : nil
    }
}
