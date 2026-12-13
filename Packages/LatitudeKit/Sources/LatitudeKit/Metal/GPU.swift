import Metal
import Synchronization

public enum GPUError: Error { case noMetal, outOfMemory }

/// The one Metal device for the process, its queues, and the only place working textures are made.
public final class GPU: Sendable {
    private static let instance: GPU? = MTLCreateSystemDefaultDevice().flatMap(GPU.init)

    public static func shared() throws -> GPU {
        guard let instance else { throw GPUError.noMetal }
        return instance
    }

    public let device: MTLDevice
    /// The live viewfinder's queue: nothing slow may be committed here.
    public let queue: MTLCommandQueue
    /// Developing and exporting stills, so a 48 MP develop never makes a viewfinder frame wait behind its tiles.
    public let developQueue: MTLCommandQueue
    private let largestEdge = Mutex(0)
    private let made = Mutex(0)

    private init?(device: MTLDevice) {
        guard let queue = device.makeCommandQueue(), let developQueue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
        self.developQueue = developQueue
    }

    /// rgba16Float, shared storage (free on unified memory, and lets the CPU fill and read it), shader read and write, render target.
    public func texture(width: Int, height: Int) throws -> MTLTexture {
        largestEdge.withLock { $0 = max($0, width, height) }
        made.withLock { $0 += width * height * 8 }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: width, height: height, mipmapped: false)
        d.usage = [.shaderRead, .shaderWrite, .renderTarget]
        d.storageMode = .shared
        guard width > 0, height > 0, let t = device.makeTexture(descriptor: d) else { throw GPUError.outOfMemory }
        return t
    }

    /// Test hook: the largest texture edge asked for since the last reset.
    var largestEdgeRequested: Int { largestEdge.withLock { $0 } }

    func resetLargestEdge() { largestEdge.withLock { $0 = 0 } }

    /// Test hook: bytes of working texture made since the last reset.
    var bytesMade: Int { made.withLock { $0 } }

    func resetBytesMade() { made.withLock { $0 = 0 } }

    /// RGBA, row-major, top row first. The texture must be CPU-readable, as every `texture(width:height:)` is.
    public func read(_ texture: MTLTexture) -> [Float] {
        let count = texture.width * texture.height * 4
        guard count > 0 else { return [] }
        var halves = [Float16](repeating: 0, count: count)
        halves.withUnsafeMutableBytes {             // count > 0, so the buffer is non-empty and its baseAddress is not nil
            texture.getBytes($0.baseAddress!, bytesPerRow: texture.width * 8,
                             from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
        }
        return halves.map(Float.init)
    }
}
