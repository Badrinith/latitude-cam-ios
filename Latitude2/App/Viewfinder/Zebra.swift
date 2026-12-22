import LatitudeKit
import Metal

/// The clipping zebra: copies the developed viewfinder picture to the screen and marks, at 40 %, the two kinds of loss the meter shows.
/// Red diagonal stripes: the sensor clipped (the linear frame at or above `LiveMeter.limit`), lost for good. Dark stripes running the
/// other way: past the film's white limit, lost only in this print. A sparse white dot grid: under the film's black limit (stripes would
/// hide the shadow detail). The film's limits are measured on the linear frame, in the stops the meter and its band use, so the two
/// always agree. With `edges`, focus peaking too: red where the detail is sharp. On screen only; the photo is never touched.
struct ZebraPass {
    struct Marks: OptionSet {
        let rawValue: UInt32
        static let clipping = Marks(rawValue: 1), edges = Marks(rawValue: 2)
        mutating func set(_ m: Marks, _ on: Bool) { if on { insert(m) } else { remove(m) } }
    }
    private let pipeline: MTLComputePipelineState

    /// Source compiled once with the renderer: a few lines are not worth a Metal file and its build step.
    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct Limits { float sensor; float white; float black; uint linear; uint marks; };   // stops from mid grey; linear: an HDR layer's light; marks: 1 clipping, 2 edges
    static float decode(float y) { return y <= 12.92 * 0.0031308 ? y / 12.92 : pow((y - 1.0) / 1.055 + 1.0, 2.4); }   // Develop.metal's srgbDecode
    kernel void zebra(texture2d<float, access::read> picture [[texture(0)]],
                      texture2d<float, access::sample> linear [[texture(1)]],
                      texture2d<float, access::write> screen [[texture(2)]],
                      constant Limits& limits [[buffer(0)]],
                      uint2 gid [[thread_position_in_grid]]) {
        if (gid.x >= screen.get_width() || gid.y >= screen.get_height()) return;
        constexpr sampler smooth(coord::normalized, filter::linear, address::clamp_to_edge);
        float3 c = saturate(picture.read(gid).rgb);
        float3 light = linear.sample(smooth, (float2(gid) + 0.5) / float2(screen.get_width(), screen.get_height())).rgb;
        float stop = log2(max(dot(light, float3(0.2126, 0.7152, 0.0722)), 1e-9) / 0.18);   // the meter's weights
        const float3 red = float3(0.941, 0.196, 0.169);   // the app's
        bool down = ((gid.x + gid.y) / 12) % 2 == 0;                  // 12 px stripes, about 4 pt on a 3x screen
        bool up = ((gid.x - gid.y + 12000u) / 12) % 2 == 0;           // the other way
        bool spot = gid.x % 12 < 3 && gid.y % 12 < 3;
        if ((limits.marks & 2) != 0) {
            // How sharply the brightness bends within a point or so of here, against the brightness there: fine detail in focus bends,
            // while a blurred edge, however strong, only slopes.
            uint2 most = uint2(screen.get_width() - 1, screen.get_height() - 1), step = uint2(max(2u, screen.get_width() / 600));
            const float3 weigh = float3(0.2126, 0.7152, 0.0722);
            float m = dot(c, weigh), l = dot(picture.read(uint2(gid.x - min(gid.x, step.x), gid.y)).rgb, weigh), r = dot(picture.read(uint2(min(gid.x + step.x, most.x), gid.y)).rgb, weigh);
            float t = dot(picture.read(uint2(gid.x, gid.y - min(gid.y, step.y))).rgb, weigh), b = dot(picture.read(uint2(gid.x, min(gid.y + step.y, most.y))).rgb, weigh);
            float edge = length(float2(l + r - 2 * m, t + b - 2 * m)) / ((l + r + t + b) / 4 + 0.25);
            c = mix(c, red, smoothstep(0.09, 0.17, edge));
        }
        if ((limits.marks & 1) != 0 && !isnan(stop)) {
            if (stop >= limits.sensor) { if (down) c = mix(c, red, 0.4); }
            else if (stop >= limits.white) { if (up) c *= 0.6; }
            else if (stop <= limits.black && spot) c = mix(c, float3(1.0), 0.4);
        }
        if (limits.linear != 0) c = float3(decode(c.x), decode(c.y), decode(c.z));   // unlifted: the marks are on the normal picture
        screen.write(float4(c, 1.0), gid);
    }
    """

    init(gpu: GPU) throws {
        let library = try gpu.device.makeLibrary(source: Self.source, options: nil)
        guard let function = library.makeFunction(name: "zebra") else { throw RenderGraphError.shaderMissing }
        pipeline = try gpu.device.makeComputePipelineState(function: function)
    }

    /// `picture`: the developed frame, the screen's size. `linear`: the frame it was developed from, any size. `band`: the film's latitude
    /// and `sensor` the sensor's limit, in stops from mid grey. `screen`: the drawable. `linearLight`: it is an HDR layer, written in
    /// linear light. Encodes and returns; the caller commits.
    func encode(_ picture: MTLTexture, linear: MTLTexture, band: ClosedRange<Double>, sensor: Double, marks: Marks, into screen: MTLTexture,
                linearLight: Bool = false, on commandBuffer: MTLCommandBuffer) throws {
        guard let encoder = commandBuffer.makeComputeCommandEncoder() else { throw RenderGraphError.couldNotStart }
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(picture, index: 0)
        encoder.setTexture(linear, index: 1)
        encoder.setTexture(screen, index: 2)
        var limits = (Float(sensor), Float(band.upperBound), Float(band.lowerBound), UInt32(linearLight ? 1 : 0), marks.rawValue)
        encoder.setBytes(&limits, length: 20, index: 0)
        encoder.dispatchThreads(MTLSize(width: screen.width, height: screen.height, depth: 1),
                                threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
        encoder.endEncoding()
    }
}
