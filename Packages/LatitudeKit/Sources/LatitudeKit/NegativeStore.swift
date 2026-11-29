import Foundation

/// Keeps negatives on disk: `root/<negative id>/record.json` plus one file per layer.
public actor NegativeStore {
    private let root: URL
    private let fm = FileManager.default

    public init(root: URL) throws {
        self.root = root
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    private func folder(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    private func recordURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("record.json") }
    private func fileURL(_ layer: Layer, _ id: UUID) -> URL {
        // shortcut: fixed extensions (.dng for RAW, .bin otherwise); the caller's extension is not kept.
        let ext = (layer == .sensorRAW || layer == .proRAW) ? "dng" : "bin"
        return folder(id).appendingPathComponent("\(layer.rawValue).\(ext)")
    }

    private func write(_ n: Negative) throws {
        do {
            try fm.createDirectory(at: folder(n.id), withIntermediateDirectories: true)
            try JSONEncoder().encode(n).write(to: recordURL(n.id), options: .atomic)
        } catch { throw StoreError.cannotWrite }
    }

    public func add(_ negative: Negative, files: [Layer: URL]) throws {
        do {
            try fm.createDirectory(at: folder(negative.id), withIntermediateDirectories: true)
            for (layer, source) in files {
                let dest = fileURL(layer, negative.id)
                if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
                try fm.copyItem(at: source, to: dest)
            }
        } catch { throw StoreError.cannotWrite }
        try write(negative)
    }

    public func negative(_ id: UUID) throws -> Negative {
        guard let data = try? Data(contentsOf: recordURL(id)),
              let n = try? JSONDecoder().decode(Negative.self, from: data) else { throw StoreError.unknownNegative(id) }
        return n
    }

    private func all() -> [Negative] {
        let dirs = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return dirs.compactMap { UUID(uuidString: $0.lastPathComponent) }.compactMap { try? negative($0) }
    }

    public func negatives(inRoll rollID: UUID) -> [Negative] {
        all().filter { $0.rollID == rollID }.sorted { $0.shotAt < $1.shotAt }
    }

    public func url(for layer: Layer, of id: UUID) throws -> URL {
        let n = try negative(id)
        let u = fileURL(layer, id)
        guard n.layers.contains(layer), fm.fileExists(atPath: u.path) else { throw StoreError.layerMissing(layer) }
        return u
    }

    public func missingLayers(of id: UUID) throws -> Set<Layer> {
        try negative(id).layers.filter { !fm.fileExists(atPath: fileURL($0, id).path) }
    }

    public func setRecipe(_ recipe: Recipe, for id: UUID) throws {
        var n = try negative(id); n.recipe = recipe; try write(n)
    }

    public func setPhotosAssetID(_ assetID: String?, for id: UUID) throws {
        var n = try negative(id); n.photosAssetID = assetID; try write(n)
    }

    public func delete(_ id: UUID) throws {
        _ = try negative(id)
        do { try fm.removeItem(at: folder(id)) } catch { throw StoreError.cannotWrite }
    }

    public func delete(layer: Layer, of id: UUID) throws {
        var n = try negative(id)
        let u = fileURL(layer, id)
        if fm.fileExists(atPath: u.path) { do { try fm.removeItem(at: u) } catch { throw StoreError.cannotWrite } }
        n.layers.remove(layer)
        try write(n)
    }

    public func bytes(inRoll rollID: UUID) -> Int64 {
        negatives(inRoll: rollID).reduce(0) { sum, n in
            sum + n.layers.reduce(0) { s, l in
                let size = (try? fm.attributesOfItem(atPath: fileURL(l, n.id).path)[.size] as? NSNumber)?.int64Value ?? 0
                return s + size
            }
        }
    }

    public func reconcile(assetsStillInPhotos: Set<String>) throws -> [UUID] {
        var lost: [UUID] = []
        for n in all() {
            guard let a = n.photosAssetID, !assetsStillInPhotos.contains(a) else { continue }
            try setPhotosAssetID(nil, for: n.id); lost.append(n.id)
        }
        return lost
    }
}
