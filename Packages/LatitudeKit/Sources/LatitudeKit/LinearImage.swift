import Metal
import CoreGraphics

/// An upright, linear, scene-referred picture on the GPU.
public struct LinearImage: @unchecked Sendable {        // MTLTexture is not Sendable; the texture is never written after creation
    public let texture: MTLTexture                      // rgba16Float, extended linear Display P3, upright
    public var width: Int { texture.width }
    public var height: Int { texture.height }
    public let fullSize: CGSize                         // the file's full upright size, even when decoded smaller

    public init(texture: MTLTexture, fullSize: CGSize) {
        self.texture = texture
        self.fullSize = fullSize
    }
}
