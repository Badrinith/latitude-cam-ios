import Metal
import Synchronization

public enum GPUError: Error { case noMetal, outOfMemory }

/// The one Metal device and queue for the process, and the only place working textures are made.
public final class GPU: Sendable {
    private static let instance: GPU? = MTLCreateSystemDefaultDevice().flatMap(GPU.init)

    public static func shared() throws -> GPU {
        guard let instance else { throw GPUError.noMetal }
        return instance
    }

    public let device: MTLDevice
    public let queue: MTLCommandQueue
    private let largestEdge = Mutex(0)

    private init?(device: MTLDevice) {
        guard let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
    }

    /// rgba16Float, private to the GPU, shader read and write, render target.
    public func texture(width: Int, height: Int) throws -> MTLTexture {
        largestEdge.withLock { $0 = max($0, width, height) }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: width, height: height, mipmapped: false)
        d.usage = [.shaderRead, .shaderWrite, .renderTarget]
        d.storageMode = .private
        guard width > 0, height > 0, let t = device.makeTexture(descriptor: d) else { throw GPUError.outOfMemory }
        return t
    }

    public var largestEdgeRequested: Int { largestEdge.withLock { $0 } }

    public func resetLargestEdge() { largestEdge.withLock { $0 = 0 } }

    /// RGBA, row-major, top row first. Copies through a shared buffer, so it works for any storage mode.
    public func read(_ texture: MTLTexture) -> [Float] {
        let bytesPerRow = texture.width * 8, count = texture.width * texture.height * 4
        guard count > 0,
              let buffer = device.makeBuffer(length: bytesPerRow * texture.height, options: .storageModeShared),
              let cb = queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() else { return [] }
        blit.copy(from: texture, sourceSlice: 0, sourceLevel: 0,
                  sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                  sourceSize: MTLSize(width: texture.width, height: texture.height, depth: 1),
                  to: buffer, destinationOffset: 0,
                  destinationBytesPerRow: bytesPerRow, destinationBytesPerImage: bytesPerRow * texture.height)
        blit.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        let halves = UnsafeBufferPointer(start: buffer.contents().bindMemory(to: Float16.self, capacity: count), count: count)
        return halves.map(Float.init)
    }
}
