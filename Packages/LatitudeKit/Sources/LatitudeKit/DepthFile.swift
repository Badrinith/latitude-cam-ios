import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// The depth layer saved at the shutter: Float32 disparity, one channel, upright, as a TIFF (plan 7B, call 2). Written once, never changed.
public enum DepthFile {
    public enum Failure: Error { case notWritten }

    /// Disparity, turned by the photograph's own orientation so it lies as the upright picture does.
    /// Written through ImageIO, not Core Image: Core Image reads a disparity buffer as half floats, which rounds the values.
    public static func write(_ depth: AVDepthData, orientation: CGImagePropertyOrientation, to url: URL) throws {
        let map = depth.converting(toDepthDataType: kCVPixelFormatType_DisparityFloat32).applyingExifOrientation(orientation).depthDataMap
        CVPixelBufferLockBaseAddress(map, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(map, .readOnly) }
        let width = CVPixelBufferGetWidth(map), height = CVPixelBufferGetHeight(map), stride = CVPixelBufferGetBytesPerRow(map)
        guard let base = CVPixelBufferGetBaseAddress(map), let gray = CGColorSpace(name: CGColorSpace.linearGray) else { throw Failure.notWritten }
        let bytes = Data(bytes: base, count: stride * height)   // copied: the provider outlives the lock
        guard let provider = CGDataProvider(data: bytes as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 32, bitsPerPixel: 32, bytesPerRow: stride, space: gray,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
                                                           | CGImageAlphaInfo.none.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
              let file = CGImageDestinationCreateWithURL(url as CFURL, UTType.tiff.identifier as CFString, 1, nil) else { throw Failure.notWritten }
        CGImageDestinationAddImage(file, image, nil)
        guard CGImageDestinationFinalize(file) else { throw Failure.notWritten }
    }
}
