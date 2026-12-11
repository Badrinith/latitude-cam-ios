import CoreImage
import Foundation
import Metal
import simd

/// The colour space the camera says its frames are in.
public enum FrameColour: Sendable { case sRGB, displayP3 }

/// Must match LineariseParams in Linearise.metal.
private struct LineariseParams {
    var toWorking: simd_float3x3
    var white: Float
}

/// Turns 8-bit camera preview frames into linear light in the working space, so the viewfinder can run the develop pass.
public struct FrameLineariser: Sendable {
    private let pipeline: MTLComputePipelineState

    /// Linear sRGB to linear Display P3 (both D65), columns are sRGB red, green and blue.
    private static let sRGBToP3 = simd_float3x3(
        SIMD3(0.8225, 0.0332, 0.0171),
        SIMD3(0.1774, 0.9669, 0.0724),
        SIMD3(0.0000, 0.0000, 0.9108))

    /// The neutral stock's shoulder white, scene linear: the white whose stage 6 curve the camera's frames are taken to carry.
    static let white = Float(FilmStock.neutral200.shoulder * 0.18)

    /// Compiles Linearise.metal once.
    public init(gpu: GPU) throws {
        pipeline = try Self.pipeline("linearise", on: gpu.device)
    }

    /// One kernel of Linearise.metal, compiled.
    static func pipeline(_ name: String, on device: MTLDevice) throws -> MTLComputePipelineState {
        let options = MTLCompileOptions()
        options.mathMode = .safe                         // mid grey is held to a hundredth
        let library = try device.makeLibrary(source: try shader("DisplayCurve") + shader("Linearise"), options: options)
        guard let function = library.makeFunction(name: name) else { throw RenderGraphError.shaderMissing }
        return try device.makeComputePipelineState(function: function)
    }

    /// `frame`: an 8-bit BGRA camera frame, display-encoded, already upright. `target`: rgba16Float, any size.
    /// Writes linear light in the working space (extended linear Display P3), with mid grey at 0.18.
    /// Encodes onto `commandBuffer` and returns at once; the caller commits.
    public func encode(_ frame: MTLTexture, colour: FrameColour, into target: MTLTexture, on commandBuffer: MTLCommandBuffer) throws {
        guard frame.width > 0, frame.height > 0, target.width > 0, target.height > 0 else { throw RenderGraphError.couldNotStart }
        var params = LineariseParams(toWorking: colour == .sRGB ? Self.sRGBToP3 : matrix_identity_float3x3,
                                     white: Self.white)
        guard let encoder = commandBuffer.makeComputeCommandEncoder() else { throw RenderGraphError.couldNotStart }
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(frame, index: 0)
        encoder.setTexture(target, index: 1)
        encoder.setBytes(&params, length: MemoryLayout<LineariseParams>.stride, index: 0)
        encoder.dispatchThreads(MTLSize(width: target.width, height: target.height, depth: 1),
                                threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
        encoder.endEncoding()
    }
}

/// The text of one file in Shaders.
func shader(_ name: String) throws -> String {
    guard let url = Bundle.module.url(forResource: name, withExtension: "metal", subdirectory: "Shaders") else { throw RenderGraphError.shaderMissing }
    return try String(contentsOf: url, encoding: .utf8)
}

/// Undoes the develop pass's tone curve on a processed still (the camera's HEIF or JPEG) inside a Core Image graph, with
/// DisplayCurve.metal's inverse, so a processed still is developed the way the viewfinder's frames are. A colour kernel, so
/// Core Image fuses it with the scaling after it and renders only the pixels a region needs.
enum DisplayCurveUndo {
    /// Compiled once from text bundled with the app; no device is involved, so a failure here is a broken shader, not a passing state.
    private static let kernel: CIColorKernel? = try? {
        let source = "#include <CoreImage/CoreImage.h>\n" + (try shader("DisplayCurve")) + """

            [[stitchable]] float4 undoCurve(coreimage::sample_t s, float white) { return float4(undoDisplayCurve(s.rgb, white), s.a); }
            """
        return try CIKernel.kernels(withMetalString: source).first as? CIColorKernel
    }()

    /// `image` in linear light in the working space.
    static func apply(to image: CIImage) throws -> CIImage {
        guard let out = kernel?.apply(extent: image.extent, arguments: [image, FrameLineariser.white]) else { throw RenderGraphError.couldNotStart }
        return out
    }
}
