import LatitudeKit
import Metal

/// The clipping zebra: copies the developed viewfinder picture to the screen, laying the clip colour (system red) at 40 % in diagonal
/// stripes over every pixel with a channel at the top of its range. On screen only; the photo is never touched.
struct ZebraPass {
    private let pipeline: MTLComputePipelineState

    /// Source compiled once with the renderer: a dozen lines are not worth a Metal file and its build step.
    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    kernel void zebra(texture2d<float, access::read> picture [[texture(0)]],
                      texture2d<float, access::write> screen [[texture(1)]],
                      uint2 gid [[thread_position_in_grid]]) {
        if (gid.x >= screen.get_width() || gid.y >= screen.get_height()) return;
        float4 c = picture.read(gid);
        bool clipped = max(c.r, max(c.g, c.b)) >= 0.99;
        bool stripe = ((gid.x + gid.y) / 12) % 2 == 0;      // 12 px stripes, about 4 pt on a 3x screen
        float3 red = float3(1.0, 0.271, 0.227);              // the system red, dark appearance
        screen.write(float4(clipped && stripe ? mix(saturate(c.rgb), red, 0.4) : saturate(c.rgb), 1.0), gid);
    }
    """

    init(gpu: GPU) throws {
        let library = try gpu.device.makeLibrary(source: Self.source, options: nil)
        guard let function = library.makeFunction(name: "zebra") else { throw RenderGraphError.shaderMissing }
        pipeline = try gpu.device.makeComputePipelineState(function: function)
    }

    /// `picture`: the developed frame, the screen's size. `screen`: the drawable. Encodes and returns; the caller commits.
    func encode(_ picture: MTLTexture, into screen: MTLTexture, on commandBuffer: MTLCommandBuffer) throws {
        guard let encoder = commandBuffer.makeComputeCommandEncoder() else { throw RenderGraphError.couldNotStart }
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(picture, index: 0)
        encoder.setTexture(screen, index: 1)
        encoder.dispatchThreads(MTLSize(width: screen.width, height: screen.height, depth: 1),
                                threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
        encoder.endEncoding()
    }
}
