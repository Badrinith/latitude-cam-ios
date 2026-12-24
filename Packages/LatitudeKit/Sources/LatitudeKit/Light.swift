import CoreImage

/// How a RAW is brought to the brightness the viewfinder had at the shutter: `stops` first, then `contrast` about mid grey.
public struct Light: Equatable, Sendable {
    public var stops: Double, contrast: Double
    public init(stops: Double, contrast: Double = 1) { self.stops = stops; self.contrast = contrast }

    /// The straight line that best takes one spread of tones to another, both in stops from mid grey; nil when either is empty.
    /// The contrast is held near 1, so a flat scene's noise is not pulled apart; the stops then still match the average.
    init?(from raw: [Double], to shown: [Double]) {
        guard !raw.isEmpty, raw.count == shown.count else { return nil }
        let n = Double(raw.count), x = raw.reduce(0, +) / n, y = shown.reduce(0, +) / n
        let spread = raw.reduce(0) { $0 + ($1 - x) * ($1 - x) }, both = zip(raw, shown).reduce(0) { $0 + ($1.0 - x) * ($1.1 - y) }
        contrast = spread > 0.01 ? min(1.8, max(0.8, both / spread)) : 1
        stops = min(6, max(-6, y / contrast - x))
    }

    /// Past a stop over mid grey, and five under, the gain is held: brighter highlights keep their steps, and black its noise.
    private static let kernel: CIColorKernel? = try? CIKernel.kernels(withMetalString: """
        #include <CoreImage/CoreImage.h>
        [[stitchable]] float4 lightRaw(coreimage::sample_t s, float stops, float contrast) {
            float3 c = s.rgb * exp2(stops);
            float over = clamp(log2(max(dot(c, float3(0.2290, 0.6917, 0.0793)), 1e-6) / 0.18), -5.0, 1.0);
            return float4(c * exp2((contrast - 1) * over), s.a);
        }
        """).first as? CIColorKernel

    /// `image` in linear light in the working space. Per pixel, so tiles agree.
    func apply(to image: CIImage) throws -> CIImage {
        guard let out = Self.kernel?.apply(extent: image.extent, arguments: [image, Float(stops), Float(contrast)]) else { throw RenderGraphError.couldNotStart }
        return out
    }
}
