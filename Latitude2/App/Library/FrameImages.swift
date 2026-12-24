import CoreImage
import CoreGraphics
import Foundation
import ImageIO
import LatitudeKit
import Metal
import UniformTypeIdentifiers

/// Developed pictures of stored negatives for the screen: one develop at a time, the largest first, kept in memory (about 200 MB at most) and on disk.
actor FrameImages {
    private let developer: Developer, store: NegativeStore, folder: URL, memoryLimit: Int, matteMaker: MatteMaker?
    private let profileKey: String
    // The texture already holds display-encoded P3, so Core Image must not convert or re-encode it.
    private let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
    private var memory: [String: CGImage] = [:], order: [String] = [], held = 0
    /// Those waiting to develop. The page being looked at asks for the largest picture, so it goes before the small ones round it.
    private var developing = false, waiting: [(edge: Int, go: CheckedContinuation<Void, Never>)] = []
    /// The names of the pictures on disk, without their extension, by frame; read once, at the first need.
    private lazy var onDisk: [String: Set<String>] = Dictionary(grouping: ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        .filter { $0.hasSuffix(".heic") }.map { String($0.dropLast(5)) }) { String($0.prefix(36)) }.mapValues { Set($0) }
    /// Test hook: how many develops have run.
    private(set) var developsRun = 0
    /// Test hook: images held in memory.
    var memoryCount: Int { memory.count }
    /// Test hook: bytes of the images held in memory.
    var memoryBytes: Int { held }

    /// `matteMaker` makes a look's Subject and Depth mattes; nil reads them as empty (a look without those masks needs none).
    init(developer: Developer, store: NegativeStore, cacheFolder: URL, memoryLimit: Int = 200 << 20, matteMaker: MatteMaker? = nil,
         profiles: [CameraProfile] = CameraProfiles.shipped, models: [FilmModel] = FilmModels.shipped) {
        profileKey = Self.fingerprint(profiles) + Self.fingerprint(models, tag: "-m")
        self.developer = developer; self.store = store; folder = cacheFolder; self.memoryLimit = memoryLimit; self.matteMaker = matteMaker
        try? FileManager.default.createDirectory(at: cacheFolder, withIntermediateDirectories: true)
    }

    // shortcut: the disk cache has no size cap; cap it if old looks pile up.
    /// Nil when the recipe cannot be encoded: such a look is developed every time and never cached.
    /// The source is in the key, so a develop that began before a change of source can only write under the old source's key.
    /// (Entries from before the source was keyed have no source suffix and are never read.)
    /// `developVersion` is in the key too: bump it when the develop itself changes, so stale pictures are never shown.
    /// The shipped profiles are in the key too (when there are any): shipping one changes the decode without changing anything else.
    /// So are the shipped film models (when there are any): shipping one changes a stock's render without changing the recipe.
    /// Photos is not re-sent for either (`sentDigest` is the recipe's alone): a new build would otherwise rewrite every sent photo.
    func key(_ id: UUID, _ longEdge: Int, _ recipe: Recipe, _ source: Source) -> String? {
        Self.digest(recipe).map { "\(id.uuidString)-\(longEdge)-\($0)-d\(Self.developVersion)-\(source.rawValue)\(profileKey)" }
    }

    /// The largest picture of this look already made, in memory or else on disk: something to show at once while a finer one is made.
    func inHand(_ id: UUID, recipe: Recipe, source: Source) -> CGImage? {
        guard let k = key(id, 0, recipe, source) else { return nil }
        if let k = same(k, in: memory.keys).last { return memory[k.name] }
        return same(k, in: onDisk[id.uuidString] ?? []).last.flatMap { read($0.name) }
    }

    /// The names that differ from `key` only in the size, smallest first.
    private func same(_ key: String, in names: some Sequence<String>) -> [(edge: Int, name: String)] {
        let id = key.prefix(37), look = key.dropFirst(37).drop { $0 != "-" }
        return names.compactMap { n in
            guard n.hasPrefix(id), n.hasSuffix(look), let edge = Int(n.dropFirst(37).dropLast(look.count)) else { return nil }
            return (edge, n)
        }.sorted { $0.edge < $1.edge }
    }

    /// `edge`: made smaller, to that long edge at most.
    private func read(_ k: String, edge: Int? = nil) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(file(k) as CFURL, nil) else { return nil }
        guard let edge else { return CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) }
        return CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: edge,
                                                            kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    /// The picture without developing: as it was made before, or from a larger one of the same look.
    private func made(_ k: String, _ id: UUID, _ longEdge: Int, _ inMemory: Bool) -> CGImage? {
        if let hit = memory[k] { return hit }
        guard let names = onDisk[id.uuidString] else { return nil }
        if names.contains(k), let img = read(k) {
            if inMemory { remember(img, k) }
            return img
        }
        guard let larger = same(k, in: names).first(where: { $0.edge > longEdge }), let img = read(larger.name, edge: longEdge) else { return nil }
        write(img, k)
        if inMemory { remember(img, k) }
        return img
    }

    private func write(_ img: CGImage, _ k: String) {
        guard let dest = CGImageDestinationCreateWithURL(file(k) as CFURL, UTType.heic.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        if CGImageDestinationFinalize(dest) { onDisk[String(k.prefix(36)), default: []].insert(k) } else { try? FileManager.default.removeItem(at: file(k)) }
    }

    /// "" for an empty list (keys stay as they were); else `tag` and the FNV-1a 64 of the list's sorted-keys JSON (never `hashValue`, which is seeded per launch).
    static func fingerprint<T: Encodable>(_ list: [T], tag: String = "-p") -> String {
        guard !list.isEmpty else { return "" }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let bytes = try? encoder.encode(list) else { return "" }
        var h: UInt64 = 0xcbf29ce484222325
        for b in bytes { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return tag + String(h, radix: 16)
    }

    /// 2: stills keep the camera's own exposure and undo its tone curve once. 3: RAW keeps its local tone map. 4: Bayer RAW keeps its +0.7.
    /// 5: Subject and Depth masks read their mattes (before, they were drawn as empty).
    /// 6: bright colours hold their hue, and each film moves each hue on its own.
    /// 7: a front camera's Bayer RAW is as bright as its viewfinder was.
    static let developVersion = 7

    /// What Photos was last sent for a frame: the recipe's digest, plus the layer when it is not the best one. A frame on its best
    /// layer keeps the plain digest it was stored with, so adding the layer does not make every sent frame look changed.
    static func sentDigest(_ n: Negative) -> String? {
        let source = Source.chosen(for: n)
        return digest(n.recipe).map { source == Source.best(for: n) ? $0 : "\($0)+\(source.rawValue)" }
    }

    /// FNV-1a 64 of the recipe's encoded bytes, as 16 hex digits: a picture is kept per look. Nil when the recipe cannot be encoded.
    /// The one digest of a look: the caches and the Photos link (`resume()`) all compare this.
    static func digest(_ r: Recipe) -> String? {
        guard var bytes = try? r.encoded() else { return nil }
        // Format 11 only added tools it writes when they are set, so a look without one hashes as format 10 did.
        if !r.usesFormat11 { bytes = lowerVersion(bytes, from: 11, to: 10) ?? bytes }
        // Format 10 only added retouch spots, so a look without one hashes as format 9 did, and then as below.
        if r.spots.isEmpty { bytes = lowerVersion(bytes, from: 10, to: 9) ?? bytes }
        // Format 9 only added the Subject and Depth mask kinds, so a look without one hashes as format 8 did.
        // A neutral one changes nothing, as the renderer drops it, so it lowers too.
        if r.masks.allSatisfy({ ($0.kind != .subject && $0.kind != .depth) || $0.isNeutral }) { bytes = lowerVersion(bytes, from: 9, to: 8) ?? bytes }
        // A look an older format could hold hashes that format's bytes, so a format bump does not look like an edit to the digests
        // already stored (resume() would re-send every photo to Photos).
        // A grade with no wheel amount above 0 is the picture without it (a leftover hue or a balance moves nothing), so it
        // drops to format 3 like the renderer drops it: same picture, same digest. Neutral effects drop first, to format 6; then a
        // neutral crop, to format 5; then detail and optics, to format 4. Neutral masks drop before all of them, to format 7.
        let noMasks = r.masks.allSatisfy(\.isNeutral)
        let noEffects = r.effects.isNeutral
        let noCrop = noEffects && r.crop.isNeutral
        let noDetailOptics = noCrop && r.detail.isNeutral && r.optics.isNeutral
        let noMixerGrade = noDetailOptics && r.mixer.isNeutral && r.grade.isNeutral
        let noFilmExtras = noMixerGrade && r.film.fade == 0 && r.film.push == 0
        if noMasks, let old = oldest(bytes, dropEffects: noEffects, dropCrop: noCrop, dropDetailOptics: noDetailOptics, dropMixerGrade: noMixerGrade, dropFilmExtras: noFilmExtras) {
            bytes = old
        }
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in bytes { h = (h ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return String(format: "%016llx", h)
    }
    private static func lowerVersion(_ bytes: Data, from: Double, to: Double) -> Data? {
        guard case .object(var r)? = try? JSONDecoder().decode(JSONValue.self, from: bytes), case .number(from)? = r["version"] else { return nil }
        r["version"] = .number(to)
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]
        return try? e.encode(JSONValue.object(r))
    }
    /// Format 8's bytes as format 7 wrote them (no `masks`, version 7); with `dropEffects` as format 6 wrote them (no `effects`,
    /// version 6); with `dropCrop` as format 5 wrote them (no `crop`, version
    /// 5); with `dropDetailOptics` as format 4 wrote them (no `detail`
    /// or `optics`, version 4); with `dropMixerGrade` as format 3 wrote them (no `mixer` or `grade`, version 3); and with
    /// `dropFilmExtras` as format 2 wrote them (no film `fade` or `push`, version 2).
    /// Keys stay sorted. Each step applies only when the ones before it did.
    private static func oldest(_ bytes: Data, dropEffects: Bool, dropCrop: Bool, dropDetailOptics: Bool, dropMixerGrade: Bool, dropFilmExtras: Bool) -> Data? {
        guard case .object(var r)? = try? JSONDecoder().decode(JSONValue.self, from: bytes),
              case .object(var film)? = r["film"], case .number(let version)? = r["version"] else { return nil }
        r["masks"] = nil
        var v = version == 8 ? 7 : version
        if dropEffects {
            r["effects"] = nil
            if v == 7 { v = 6 }
        }
        if dropCrop {
            r["crop"] = nil
            if v == 6 { v = 5 }
        }
        if dropCrop, dropDetailOptics {
            r["detail"] = nil; r["optics"] = nil
            if v == 5 { v = 4 }
            if dropMixerGrade {
                r["mixer"] = nil; r["grade"] = nil
                if v == 4 { v = 3 }
                if dropFilmExtras {
                    film["fade"] = nil; film["push"] = nil
                    r["film"] = .object(film)
                    if v == 3 { v = 2 }
                }
            }
        }
        r["version"] = .number(v)
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]
        return try? e.encode(JSONValue.object(r))
    }
    private func file(_ key: String) -> URL { folder.appendingPathComponent(key + ".heic") }

    /// The picture developed with `recipe`, or nil when it cannot be developed. Never throws.
    /// `inMemory: false` (a zoomed frame's large develop) keeps it on disk only, so a few of them cannot fill the memory cache.
    /// `source` is the layer to develop from; nil reads the frame's chosen one from the store.
    func image(_ id: UUID, recipe: Recipe, source: Source? = nil, longEdge: Int, inMemory: Bool = true) async -> CGImage? {
        guard let source = await resolve(source, id) else { return nil }
        let k = key(id, longEdge, recipe, source)
        if let k, let img = made(k, id, longEdge, inMemory) { return img }
        if developing { await withCheckedContinuation { waiting.append((longEdge, $0)) } }
        developing = true
        defer {
            if let next = waiting.indices.max(by: { waiting[$0].edge < waiting[$1].edge }) { waiting.remove(at: next).go.resume() } else { developing = false }
        }
        // A ProRAW takes most of a second at any size, so it is developed once, for a page, and the smaller ones are made from that.
        if source == .proRAW, longEdge > 32, longEdge < Self.page { _ = await load(id, recipe, source, Self.page, key(id, Self.page, recipe, source), false) }
        // A cell scrolled away cancels its wait; its develop is then skipped if it has not started.
        return await load(id, recipe, source, longEdge, k, inMemory)
    }

    /// The long edge of a page filling the largest iPhone.
    static let page = 2880

    /// Makes a photo's page ahead of need, so that opening it, or the roll it is in, waits for no develop.
    func prepare(_ id: UUID) async {
        guard let n = try? await store.negative(id), let k = key(id, Self.page, n.recipe, Source.chosen(for: n)), onDisk[id.uuidString]?.contains(k) != true else { return }
        _ = await image(id, recipe: n.recipe, source: Source.chosen(for: n), longEdge: Self.page, inMemory: false)
    }

    private func resolve(_ source: Source?, _ id: UUID) async -> Source? {
        if let source { return source }
        return (try? await store.negative(id)).map { Source.chosen(for: $0) }
    }

    func forget(_ id: UUID) {
        let prefix = id.uuidString + "-"
        for k in memory.keys where k.hasPrefix(prefix) { drop(k) }
        for k in onDisk.removeValue(forKey: id.uuidString) ?? [] { try? FileManager.default.removeItem(at: file(k)) }
    }

    /// The long edge, in pixels, of the picture the frame develops to, its saved crop applied; nil when it cannot be read.
    func fullLongEdge(_ id: UUID) async -> Int? {
        guard let n = try? await store.negative(id), let size = try? await developer.fullSize(id, source: Source.chosen(for: n), lensCorrection: n.recipe.optics.lensCorrection) else { return nil }
        return Int(max(size.width, size.height))
    }

    private func load(_ id: UUID, _ recipe: Recipe, _ source: Source, _ longEdge: Int, _ k: String?, _ inMemory: Bool) async -> CGImage? {
        if let k, let img = made(k, id, longEdge, inMemory) { return img }     // another wait may have made it
        guard !Task.isCancelled, let n = try? await store.negative(id) else { return nil }
        developsRun += 1
        // Free for a look without Subject or Depth masks; with one, Vision runs once per look, long edge and source, as the picture is then cached on disk.
        let mattes = await matteMaker?.mattes(for: n, recipe: recipe) ?? .none
        guard !Task.isCancelled else { return nil }     // a cancelled search reads as no subject: that picture must not be kept
        guard let texture = try? await developer.preview(id, recipe: recipe, source: source, longEdge: longEdge, mattes: mattes),
              let img = Self.cgImage(texture, context) else { return nil }
        // A frame deleted during its develop must not come back into the cache.
        // Nor may one whose light was written meanwhile keep the picture made without it.
        guard let k, let now = try? await store.negative(id), now.light == n.light else { return img }
        write(img, k)
        if inMemory { remember(img, k) }
        return img
    }

    /// `context` must leave colours alone: the texture already holds display-encoded P3.
    static func cgImage(_ texture: MTLTexture, _ context: CIContext) -> CGImage? {
        let displayP3 = CGColorSpace(name: CGColorSpace.displayP3)!
        guard let ci = CIImage(mtlTexture: texture, options: [.colorSpace: displayP3]) else { return nil }
        let upright = ci.oriented(.downMirrored)    // texture rows run top first, Core Image's run bottom first
        return context.createCGImage(upright, from: upright.extent, format: .RGBA8, colorSpace: displayP3)
    }

    private func remember(_ img: CGImage, _ k: String) {
        drop(k)
        order.append(k); memory[k] = img; held += img.bytesPerRow * img.height
        while held > memoryLimit, order.count > 1 { drop(order[0]) }
    }

    private func drop(_ k: String) {
        guard let img = memory.removeValue(forKey: k) else { return }
        held -= img.bytesPerRow * img.height
        order.removeAll { $0 == k }
    }
}
