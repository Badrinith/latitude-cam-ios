import CoreImage
import Foundation
import Metal
import simd

/// The colour space the camera says its frames are in. The two Logs share one curve; the second has Apple's wider gamut.
public enum FrameColour: Sendable {
    case sRGB, displayP3, appleLog, appleLog2
    public var isLog: Bool { self == .appleLog || self == .appleLog2 }
}

/// Must match LineariseParams in Linearise.metal.
private struct LineariseParams {
    var toWorking: simd_float3x3
    var white: Float
}

/// Turns camera frames into linear light in the working space, so the viewfinder can run the develop pass.
public struct FrameLineariser: Sendable {
    private let pipeline: MTLComputePipelineState, logPipeline: MTLComputePipelineState

    /// Linear sRGB to linear Display P3 (both D65), columns are sRGB red, green and blue.
    private static let sRGBToP3 = simd_float3x3(
        SIMD3(0.8225, 0.0332, 0.0171),
        SIMD3(0.1774, 0.9669, 0.0724),
        SIMD3(0.0000, 0.0000, 0.9108))
    /// The same for Rec. 2020 (Apple Log) and Apple Wide Gamut (Apple Log 2; its primaries are in Apple's white paper).
    private static let rec2020ToP3 = simd_float3x3(SIMD3(1.3436, -0.0653, 0.0028), SIMD3(-0.2822, 1.0758, -0.0196), SIMD3(-0.0614, -0.0105, 1.0168))
    private static let appleWideToP3 = simd_float3x3(SIMD3(1.3820, -0.0642, -0.0196), SIMD3(-0.1935, 1.2538, -0.0878), SIMD3(-0.1885, -0.1896, 1.1074))

    /// The neutral stock's shoulder white, scene linear: the white whose stage 6 curve the camera's frames are taken to carry.
    static let white = Float(FilmStock.neutral200.shoulder * 0.18)

    /// Compiles Linearise.metal once.
    public init(gpu: GPU) throws {
        pipeline = try Self.pipeline("linearise", on: gpu.device)
        logPipeline = try Self.pipeline("lineariseLog", on: gpu.device)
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
        try dispatch(pipeline, [frame, target], &params, on: commandBuffer)
    }

    /// The same for an Apple Log frame: 10-bit video-range Y′CbCr in two planes, `luma` r16Unorm and `chroma` rg16Unorm at any size.
    /// Log keeps the scene's own light, so there is no display curve to undo, and highlights run past 1.
    public func encodeLog(luma: MTLTexture, chroma: MTLTexture, colour: FrameColour, into target: MTLTexture, on commandBuffer: MTLCommandBuffer) throws {
        guard colour.isLog, luma.width > 0, luma.height > 0, target.width > 0, target.height > 0 else { throw RenderGraphError.couldNotStart }
        var params = LineariseParams(toWorking: colour == .appleLog2 ? Self.appleWideToP3 : Self.rec2020ToP3, white: Self.white)
        try dispatch(logPipeline, [luma, target, chroma], &params, on: commandBuffer)
    }

    private func dispatch(_ pipeline: MTLComputePipelineState, _ textures: [MTLTexture], _ params: inout LineariseParams, on commandBuffer: MTLCommandBuffer) throws {
        guard let encoder = commandBuffer.makeComputeCommandEncoder() else { throw RenderGraphError.couldNotStart }
        encoder.setComputePipelineState(pipeline)
        encoder.setTextures(textures, range: 0..<textures.count)
        encoder.setBytes(&params, length: MemoryLayout<LineariseParams>.stride, index: 0)
        encoder.dispatchThreads(MTLSize(width: textures[1].width, height: textures[1].height, depth: 1),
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
