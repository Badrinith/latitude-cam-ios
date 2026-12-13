import Metal

/// The frame's mattes for Subject and Depth masks: one each, r16Float or r8Unorm, values 0...1, in the upright uncropped
/// source's frame at any size (normalised like a brush raster). Every Subject mask reads `subject`, every Depth mask `depth`.
/// A nil matte reads as empty: the mask selects nothing, or everything when inverted.
public struct MaskMattes: @unchecked Sendable, Equatable {     // MTLTexture is not Sendable; a matte is never written after it is made
    public var subject: MTLTexture?
    public var depth: MTLTexture?

    public init(subject: MTLTexture? = nil, depth: MTLTexture? = nil) { self.subject = subject; self.depth = depth }

    public static let none = MaskMattes()

    /// The same textures, by identity.
    public static func == (a: MaskMattes, b: MaskMattes) -> Bool { a.subject === b.subject && a.depth === b.depth }
}
