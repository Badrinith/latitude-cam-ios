import CoreGraphics
import Foundation
import Metal
import simd

/// Draws a brush mask's strokes into an r8Unorm texture over the whole uncropped source, every render: there is no cache.
/// shortcut: 2048 texels makes a feather-0 edge about 12 px soft at 48 MP; rasterise per tile when hard brush edges are needed.
public struct MaskRaster: Sendable {
    /// Dabs fall every `dabSpacing × radius` (at least one texel) along a stroke. The editor spaces stroke points by it too.
    public static let dabSpacing = 0.25
    static let longEdge = 2048
    static let maxDabs = 65_536

    /// One dab, in texels. Must match Dab in Mask.metal.
    struct Dab: Equatable {
        var centre: SIMD2<Float>
        var radius, hardness, flow: Float
        var erase: Bool
    }

    private let gpu: GPU
    private let paint, erase: MTLRenderPipelineState

    /// Compiles Mask.metal once.
    init(gpu: GPU) throws {
        guard let url = Bundle.module.url(forResource: "Mask", withExtension: "metal", subdirectory: "Shaders") else { throw RenderGraphError.shaderMissing }
        let options = MTLCompileOptions()
        options.mathMode = .safe
        let library = try gpu.device.makeLibrary(source: try String(contentsOf: url, encoding: .utf8), options: options)
        func make(_ source: MTLBlendFactor, _ destination: MTLBlendFactor) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: "brushDabVertex")
            d.fragmentFunction = library.makeFunction(name: "brushDabFragment")
            guard d.vertexFunction != nil, d.fragmentFunction != nil else { throw RenderGraphError.shaderMissing }
            let c = d.colorAttachments[0]!
            c.pixelFormat = .r8Unorm
            c.isBlendingEnabled = true
            c.sourceRGBBlendFactor = source; c.sourceAlphaBlendFactor = source
            c.destinationRGBBlendFactor = destination; c.destinationAlphaBlendFactor = destination
            return try gpu.device.makeRenderPipelineState(descriptor: d)
        }
        self.gpu = gpu
        paint = try make(.oneMinusDestinationColor, .one)       // dst + a(1 - dst)
        erase = try make(.zero, .oneMinusSourceColor)           // dst(1 - a)
    }

    /// 2048 on the long edge, the short edge in proportion; square for a non-finite or empty size.
    static func size(for fullSize: CGSize) -> (width: Int, height: Int) {
        let w = fullSize.width, h = fullSize.height
        guard w.isFinite, h.isFinite, w > 0, h > 0 else { return (longEdge, longEdge) }
        let short = max(1, Int((Double(longEdge) * Double(min(w, h) / max(w, h))).rounded()))
        return w >= h ? (longEdge, short) : (short, longEdge)
    }

    /// The dabs of the clamped strokes, in order, at most `maxDabs`.
    static func dabs(_ strokes: [BrushStroke], size: (width: Int, height: Int)) -> [Dab] {
        let scale = SIMD2(Double(size.width), Double(size.height)), long = Double(max(size.width, size.height))
        var out: [Dab] = []
        for s in strokes.map({ $0.clamped() }) where out.count < maxDabs {
            let r = s.radius * long, step = max(dabSpacing * r, 1)
            // Points far off the picture draw nothing; bounding them keeps the step count finite.
            let points = stride(from: 0, to: s.points.count, by: 2).map {
                SIMD2(min(max(s.points[$0], -1), 2), min(max(s.points[$0 + 1], -1), 2)) * scale
            }
            func dab(_ p: SIMD2<Double>) {
                out.append(Dab(centre: SIMD2<Float>(p), radius: Float(r), hardness: Float(min(1 - s.feather, 1 - 1 / r)),
                               flow: Float(s.flow), erase: s.erase))
            }
            guard let first = points.first else { continue }
            dab(first)
            for (a, b) in zip(points, points.dropFirst()) {
                let n = Int((simd_distance(a, b) / step).rounded(.up))
                for k in stride(from: 1, through: n, by: 1) {
                    guard out.count < maxDabs else { return out }
                    dab(a + (b - a) * Double(k) / Double(n))
                }
            }
        }
        return out
    }

    /// A fresh mask cleared to 0, the dabs drawn in order with paint or erase blending.
    func encode(_ strokes: [BrushStroke], fullSize: CGSize, on cb: MTLCommandBuffer) throws -> MTLTexture {
        let size = Self.size(for: fullSize)
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: size.width, height: size.height, mipmapped: false)
        td.usage = [.shaderRead, .renderTarget]
        td.storageMode = .shared
        guard let texture = gpu.device.makeTexture(descriptor: td) else { throw GPUError.outOfMemory }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = cb.makeRenderCommandEncoder(descriptor: pass) else { throw GPUError.outOfMemory }
        defer { encoder.endEncoding() }
        let dabs = Self.dabs(strokes, size: size)
        guard !dabs.isEmpty else { return texture }
        guard let buffer = gpu.device.makeBuffer(bytes: dabs, length: MemoryLayout<Dab>.stride * dabs.count, options: .storageModeShared)
        else { throw GPUError.outOfMemory }
        var extent = SIMD2<Float>(Float(size.width), Float(size.height))
        encoder.setVertexBuffer(buffer, offset: 0, index: 0)
        encoder.setVertexBytes(&extent, length: MemoryLayout<SIMD2<Float>>.size, index: 1)
        var start = 0
        while start < dabs.count {
            let erasing = dabs[start].erase
            let end = dabs[start...].firstIndex { $0.erase != erasing } ?? dabs.count
            encoder.setRenderPipelineState(erasing ? erase : paint)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: end - start, baseInstance: start)
            start = end
        }
        return texture
    }
}
