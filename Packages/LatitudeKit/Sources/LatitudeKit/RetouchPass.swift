import CoreGraphics
import Foundation
import Metal
import Synchronization

/// Reads the un-retouched picture for a rect in full-size upright source pixels. Returns a texture covering at least the rect's
/// part of the picture, at the source's scale, and where its (0, 0) sits, in full-size pixels times that scale.
public typealias PatchReader = (CGRect) throws -> (texture: MTLTexture, origin: CGPoint)

/// Heal and clone spots, on the linear source before anything else (plan 7C, builder's calls 4 to 6).
/// Every spot reads the un-retouched picture through `patches`; they composite in recipe order into a copy of `source`.
struct RetouchPass: Sendable {
    static let k = 32           // boundary angles; must match K in Retouch.metal

    /// Test hook: compute dispatches since the last reset.
    static let dispatches = Mutex(0)

    /// Must match SpotParams in Retouch.metal.
    private struct SpotParams {
        var centre, source, dstOrigin, srcOrigin, copyOrigin: SIMD2<Float>
        var gridOrigin: SIMD2<Int32>
        var radius: Float
        var clone: UInt32
        var base: UInt32
        var opacity: Float
    }

    private let gpu: GPU
    private let ring, spot: MTLComputePipelineState

    init(gpu: GPU) throws {
        guard let url = Bundle.module.url(forResource: "Retouch", withExtension: "metal", subdirectory: "Shaders") else { throw RenderGraphError.shaderMissing }
        let options = MTLCompileOptions()
        options.mathMode = .safe
        let library = try gpu.device.makeLibrary(source: try String(contentsOf: url, encoding: .utf8), options: options)
        func make(_ name: String) throws -> MTLComputePipelineState {
            guard let f = library.makeFunction(name: name) else { throw RenderGraphError.shaderMissing }
            return try gpu.device.makeComputePipelineState(function: f)
        }
        self.gpu = gpu
        ring = try make("retouchRing"); spot = try make("retouchSpot")
    }

    /// `source` covers `sourceFrame` (full-size pixels of the upright picture, `fullSize`). Returns `source` itself when no spot's
    /// disc touches `sourceFrame`; otherwise a retouched copy. A nil `patches` reads from `source`, clamped to its edge.
    func encode(_ spots: [RetouchSpot], source: MTLTexture, sourceFrame: CGRect, fullSize: CGSize, patches: PatchReader?,
                on cb: MTLCommandBuffer) throws -> MTLTexture {
        guard !spots.isEmpty, sourceFrame.width > 0, sourceFrame.height > 0, fullSize.width > 0, fullSize.height > 0 else { return source }
        let kx = Double(source.width) / sourceFrame.width, ky = Double(source.height) / sourceFrame.height
        let long = Double(max(fullSize.width, fullSize.height)), picture = CGRect(origin: .zero, size: fullSize)
        let copyOrigin = SIMD2(Float(sourceFrame.minX * kx), Float(sourceFrame.minY * ky))
        let read = patches ?? { _ in (source, CGPoint(x: sourceFrame.minX * kx, y: sourceFrame.minY * ky)) }

        struct Work { var params: SpotParams; var dst, src: MTLTexture; var grid: MTLSize }
        var work: [Work] = []
        for s in spots {
            let r = s.radius * long, c = CGPoint(x: s.x * fullSize.width, y: s.y * fullSize.height)
            let from = CGPoint(x: s.sx * fullSize.width, y: s.sy * fullSize.height)
            let disc = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
            guard disc.intersects(sourceFrame) else { continue }
            // The copy's pixels under the disc.
            let lo = SIMD2(max(0, Int(floor(disc.minX * kx - Double(copyOrigin.x)))), max(0, Int(floor(disc.minY * ky - Double(copyOrigin.y)))))
            let hi = SIMD2(min(source.width, Int(ceil(disc.maxX * kx - Double(copyOrigin.x)))), min(source.height, Int(ceil(disc.maxY * ky - Double(copyOrigin.y)))))
            guard hi.x > lo.x, hi.y > lo.y else { continue }
            let half = 1.1 * r + 2
            func patch(_ p: CGPoint) throws -> (MTLTexture, SIMD2<Float>) {
                let (t, o) = try read(CGRect(x: p.x - half, y: p.y - half, width: 2 * half, height: 2 * half).intersection(picture))
                return (t, SIMD2(Float(o.x), Float(o.y)))
            }
            let (dst, dstOrigin) = try patch(c), (src, srcOrigin) = try patch(from)
            work.append(Work(params: SpotParams(centre: SIMD2(Float(c.x * kx), Float(c.y * ky)), source: SIMD2(Float(from.x * kx), Float(from.y * ky)),
                                                dstOrigin: dstOrigin, srcOrigin: srcOrigin, copyOrigin: copyOrigin,
                                                gridOrigin: SIMD2(Int32(lo.x), Int32(lo.y)), radius: Float(r * kx),
                                                clone: s.kind == .clone ? 1 : 0, base: UInt32(work.count * Self.k), opacity: Float(s.opacity)),
                             dst: dst, src: src, grid: MTLSize(width: hi.x - lo.x, height: hi.y - lo.y, depth: 1)))
        }
        guard !work.isEmpty else { return source }

        let copy = try gpu.texture(width: source.width, height: source.height)
        guard let blit = cb.makeBlitCommandEncoder() else { throw RenderGraphError.couldNotStart }
        blit.copy(from: source, to: copy)
        blit.endEncoding()
        guard let d = gpu.device.makeBuffer(length: work.count * Self.k * MemoryLayout<SIMD4<Float>>.stride, options: .storageModePrivate),
              let e = cb.makeComputeCommandEncoder() else { throw GPUError.outOfMemory }
        defer { e.endEncoding() }
        e.setBuffer(d, offset: 0, index: 1)
        e.setComputePipelineState(ring)
        for var w in work {
            e.setTextures([w.dst, w.src], range: 0..<2)
            e.setBytes(&w.params, length: MemoryLayout<SpotParams>.stride, index: 0)
            e.dispatchThreads(MTLSize(width: Self.k, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: Self.k, height: 1, depth: 1))
        }
        e.memoryBarrier(scope: .buffers)
        e.setComputePipelineState(spot)
        for var w in work {
            e.setTextures([w.src, copy], range: 0..<2)
            e.setBytes(&w.params, length: MemoryLayout<SpotParams>.stride, index: 0)
            e.dispatchThreads(w.grid, threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
            e.memoryBarrier(scope: .textures)       // a later spot composites over this one
        }
        Self.dispatches.withLock { $0 += 2 * work.count }
        return copy
    }
}
