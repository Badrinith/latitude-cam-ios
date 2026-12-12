import CoreImage
import Foundation
import ImageIO

/// A colour matrix fitted from a ColorChecker for one phone, one lens and one kind of RAW (see `ColourChart`).
/// `matrix` is row-major 3x3, rows summing to 1, applied to linear Display P3.
public struct CameraProfile: Codable, Equatable, Sendable {
    public var model: String
    public var lens: String
    /// `sensorRAW` or `proRAW`; a processed file is never profiled.
    public var kind: Source
    public var matrix: [Double]
    public var meanDeltaE: Double
    public var worstDeltaE: Double
    public var shots: Int
    /// "YYYY-MM-DD"
    public var fitted: String

    public init(model: String, lens: String, kind: Source, matrix: [Double], meanDeltaE: Double, worstDeltaE: Double, shots: Int, fitted: String) {
        self.model = model; self.lens = lens; self.kind = kind; self.matrix = matrix
        self.meanDeltaE = meanDeltaE; self.worstDeltaE = worstDeltaE; self.shots = shots; self.fitted = fitted
    }

    /// Nine finite entries, and a RAW kind: anything else is dropped on load, so `apply` can never trap on shipped data.
    var isValid: Bool { matrix.count == 9 && matrix.allSatisfy(\.isFinite) && kind != .processed }

    /// `image` with the matrix multiplied in, in the working space of the decoder's context (linear Display P3).
    public func apply(to image: CIImage) -> CIImage {
        precondition(matrix.count == 9, "a profile matrix has 9 entries")
        let m = matrix.map { CGFloat($0) }
        let f = CIFilter.colorMatrix()
        f.inputImage = image
        f.rVector = CIVector(x: m[0], y: m[1], z: m[2], w: 0)
        f.gVector = CIVector(x: m[3], y: m[4], z: m[5], w: 0)
        f.bVector = CIVector(x: m[6], y: m[7], z: m[8], w: 0)
        f.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        f.biasVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        return f.outputImage ?? image
    }
}

public enum CameraProfiles {
    /// The profiles shipped in `CameraProfiles.json`, loaded once. A missing or unreadable file reads as none.
    public static let shipped: [CameraProfile] = {
        guard let url = Bundle.module.url(forResource: "CameraProfiles", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return ((try? JSONDecoder().decode([CameraProfile].self, from: data)) ?? []).filter(\.isValid)
    }()

    /// The profile whose model, lens and kind all match exactly; nil otherwise.
    public static func profile(model: String, lens: String, kind: Source, in list: [CameraProfile] = shipped) -> CameraProfile? {
        guard kind != .processed else { return nil }      // the camera's own rendering is never profiled
        return list.first { $0.model == model && $0.lens == lens && $0.kind == kind }
    }

    /// The profile for a stored RAW file, from its metadata alone (no pixels decoded). Nil for a processed file,
    /// a file with no model or lens, or no exact match.
    /// `kind` is the store's layer the file is kept as (the authority); nil falls back to the file's local-tone-map flag.
    public static func profile(for url: URL, kind: Source? = nil, in list: [CameraProfile] = shipped) -> CameraProfile? {
        guard !list.isEmpty, !RawDecoder.isProcessed(url), let id = identity(of: url, kind: kind) else { return nil }
        return profile(model: id.model, lens: id.lens, kind: id.kind, in: list)
    }

    struct Identity: Equatable { var model: String, lens: String, kind: Source }

    /// Model and lens come from the file's TIFF and Exif properties; Bayer is told from ProRAW as the decoder does, by the
    /// local tone map.
    static func identity(of url: URL, kind: Source? = nil) -> Identity? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let f = CIRAWFilter(imageURL: url) else { return nil }
        return identity(props, kind: kind ?? guessedKind(of: f))
    }

    /// The only heuristic: a ProRAW has a local tone map, a Bayer RAW does not. Used only when no store layer is known.
    static func guessedKind(of f: CIRAWFilter) -> Source { f.isLocalToneMapSupported ? .proRAW : .sensorRAW }

    static func identity(_ props: [AnyHashable: Any], kind: Source) -> Identity? {
        let tiff = (props[kCGImagePropertyTIFFDictionary as String] ?? props[kCGImagePropertyTIFFDictionary]) as? [AnyHashable: Any]
        let exif = (props[kCGImagePropertyExifDictionary as String] ?? props[kCGImagePropertyExifDictionary]) as? [AnyHashable: Any]
        guard let model = (tiff?[kCGImagePropertyTIFFModel as String] ?? tiff?[kCGImagePropertyTIFFModel]) as? String,
              let lens = (exif?[kCGImagePropertyExifLensModel as String] ?? exif?[kCGImagePropertyExifLensModel]) as? String
        else { return nil }
        return Identity(model: model, lens: lens, kind: kind)
    }
}
