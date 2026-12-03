import CoreImage
import CoreGraphics
import Foundation
import ImageIO
import LatitudeKit
import Metal
import UniformTypeIdentifiers

/// Developed pictures of stored negatives for the screen: one develop at a time, kept in memory (60 at most) and on disk.
actor FrameImages {
    static let memoryLimit = 60
    private let developer: Developer, store: NegativeStore, folder: URL
    private let displayP3 = CGColorSpace(name: CGColorSpace.displayP3)!
    // The texture already holds display-encoded P3, so Core Image must not convert or re-encode it.
    private let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
    private var memory: [String: CGImage] = [:], order: [String] = []
    private var tail: Task<Void, Never>?
    /// Test hook: how many develops have run.
    private(set) var developsRun = 0
    /// Test hook: images held in memory.
    var memoryCount: Int { memory.count }

    init(developer: Developer, store: NegativeStore, cacheFolder: URL) {
        self.developer = developer; self.store = store; folder = cacheFolder
        try? FileManager.default.createDirectory(at: cacheFolder, withIntermediateDirectories: true)
    }

    private func key(_ id: UUID, _ longEdge: Int) -> String { "\(id.uuidString)-\(longEdge)" }
    private func file(_ key: String) -> URL { folder.appendingPathComponent(key + ".heic") }

    /// The developed picture, or nil when it cannot be developed. Never throws.
    /// `inMemory: false` (a zoomed frame's large develop) keeps it on disk only, so a few of them cannot fill the memory cache.
    func image(_ id: UUID, longEdge: Int, inMemory: Bool = true) async -> CGImage? {
        let k = key(id, longEdge)
        if let hit = memory[k] { return hit }
        let previous = tail
        let work = Task { () -> CGImage? in
            await previous?.value
            return await self.load(id, longEdge, k, inMemory)
        }
        tail = Task { _ = await work.value }
        // A cell scrolled away cancels its wait; its develop is then skipped if it has not started.
        return await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
    }

    func forget(_ id: UUID) {
        let prefix = id.uuidString + "-"
        for k in memory.keys where k.hasPrefix(prefix) { memory[k] = nil }
        order.removeAll { $0.hasPrefix(prefix) }
        for f in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where f.hasPrefix(prefix) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(f))
        }
    }

    /// The long edge, in pixels, of the picture the frame is developed from; nil when it cannot be read.
    func fullLongEdge(_ id: UUID) async -> Int? {
        guard let n = try? await store.negative(id), let size = try? await developer.fullSize(id, source: Self.source(n)) else { return nil }
        return Int(max(size.width, size.height))
    }

    private static func source(_ n: Negative) -> Source {
        n.layers.contains(.sensorRAW) ? .sensorRAW : n.layers.contains(.proRAW) ? .proRAW : .processed
    }

    private func load(_ id: UUID, _ longEdge: Int, _ k: String, _ inMemory: Bool) async -> CGImage? {
        if let hit = memory[k] { return hit }
        if let src = CGImageSourceCreateWithURL(file(k) as CFURL, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) {
            if inMemory { remember(img, k) }
            return img
        }
        guard !Task.isCancelled, let n = try? await store.negative(id) else { return nil }
        developsRun += 1
        guard let texture = try? await developer.preview(id, source: Self.source(n), longEdge: longEdge),
              let img = cgImage(texture) else { return nil }
        if let dest = CGImageDestinationCreateWithURL(file(k) as CFURL, UTType.heic.identifier as CFString, 1, nil) {
            CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
            if !CGImageDestinationFinalize(dest) { try? FileManager.default.removeItem(at: file(k)) }
        }
        if inMemory { remember(img, k) }
        return img
    }

    private func cgImage(_ texture: MTLTexture) -> CGImage? {
        guard let ci = CIImage(mtlTexture: texture, options: [.colorSpace: displayP3]) else { return nil }
        let upright = ci.oriented(.downMirrored)    // texture rows run top first, Core Image's run bottom first
        return context.createCGImage(upright, from: upright.extent, format: .RGBA8, colorSpace: displayP3)
    }

    private func remember(_ img: CGImage, _ k: String) {
        if memory[k] == nil { order.append(k) }
        memory[k] = img
        while order.count > Self.memoryLimit { memory[order.removeFirst()] = nil }
    }
}
