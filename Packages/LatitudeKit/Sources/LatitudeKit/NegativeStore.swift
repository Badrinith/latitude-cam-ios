import Foundation

/// Keeps negatives on disk: `root/<negative id>/record.json` plus one file per layer.
public actor NegativeStore {
    private let root: URL
    private let fm = FileManager.default

    public init(root: URL) throws {
        self.root = root
        do { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
        catch { throw StoreError.cannotWrite }
    }

    private func folder(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    private func recordURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("record.json") }
    private func fileURL(_ layer: Layer, _ id: UUID) -> URL {
        // shortcut: fixed extensions (.dng for RAW, .bin otherwise); the caller's extension is not kept.
        let ext = (layer == .sensorRAW || layer == .proRAW) ? "dng" : "bin"
        return folder(id).appendingPathComponent("\(layer.rawValue).\(ext)")
    }

    private func encode(_ n: Negative, to dir: URL) throws {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]     // with the fixed layer order, an unchanged record writes the same bytes
        try e.encode(n).write(to: dir.appendingPathComponent("record.json"), options: .atomic)
    }

    private func write(_ n: Negative) throws {
        do { try encode(n, to: folder(n.id)) } catch { throw StoreError.cannotWrite }
    }

    /// All-or-nothing: build the negative in a staging folder (ignored by listings), then rename it into place.
    public func add(_ negative: Negative, files: [Layer: URL]) throws {
        guard Set(files.keys) == negative.layers else { throw StoreError.mismatchedLayers }
        guard !fm.fileExists(atPath: folder(negative.id).path) else { throw StoreError.alreadyExists(negative.id) }
        let staging = root.appendingPathComponent(".staging-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            for (layer, source) in files {
                try fm.copyItem(at: source, to: staging.appendingPathComponent(fileURL(layer, negative.id).lastPathComponent))
            }
            try encode(negative, to: staging)
            try fm.moveItem(at: staging, to: folder(negative.id))
        } catch {
            try? fm.removeItem(at: staging)
            throw StoreError.cannotWrite
        }
    }

    public func negative(_ id: UUID) throws -> Negative {
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: folder(id).path, isDirectory: &isDir), isDir.boolValue else { throw StoreError.unknownNegative(id) }
        guard let data = try? Data(contentsOf: recordURL(id)),
              let n = try? JSONDecoder().decode(Negative.self, from: data), n.id == id else { throw StoreError.damagedRecord(id) }
        return n
    }

    private func folderIDs() -> [UUID] {
        let dirs = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return dirs.compactMap { UUID(uuidString: $0.lastPathComponent) }
    }

    /// Ids whose folder exists but whose record cannot be read. Their files are never touched except by `delete(_:)`.
    public func damagedNegatives() -> [UUID] {
        folderIDs().filter { (try? negative($0)) == nil }
    }

    private func all() -> [Negative] {
        folderIDs().compactMap { try? negative($0) }
    }

    public func negatives(inRoll rollID: UUID) -> [Negative] {
        allNegatives().filter { $0.rollID == rollID }
    }

    /// Every readable negative, oldest first, whatever its roll: a negative whose roll is gone is still found here.
    public func allNegatives() -> [Negative] {
        all().sorted { $0.shotAt < $1.shotAt }
    }

    /// The roll of every readable negative.
    public func rollIDs() -> Set<UUID> {
        Set(all().map(\.rollID))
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

    /// Works on damaged negatives too. Renames first so an interruption cannot leave a half-deleted negative.
    public func delete(_ id: UUID) throws {
        guard fm.fileExists(atPath: folder(id).path) else { throw StoreError.unknownNegative(id) }
        let trash = root.appendingPathComponent(".trash-\(UUID().uuidString)", isDirectory: true)
        do { try fm.moveItem(at: folder(id), to: trash) } catch { throw StoreError.cannotWrite }
        try? fm.removeItem(at: trash)
    }

    /// Record first, then the file: a leftover file is harmless, a wrong record is not.
    public func delete(layer: Layer, of id: UUID) throws {
        var n = try negative(id)
        if n.layers == [layer] { throw StoreError.lastLayer }
        n.layers.remove(layer)
        try write(n)
        try? fm.removeItem(at: fileURL(layer, id))
    }

    public func bytes(inRoll rollID: UUID) -> Int64 {
        negatives(inRoll: rollID).reduce(0) { sum, n in
            sum + n.layers.reduce(0) { s, l in
                let size = (try? fm.attributesOfItem(atPath: fileURL(l, n.id).path)[.size] as? NSNumber)?.int64Value ?? 0
                return s + size
            }
        }
    }

    /// Clears the Photos link of every negative whose asset id is not in `assetsStillInPhotos`.
    /// A failed write is skipped (its asset id stays, so the next run retries it); every id actually cleared is returned.
    ///
    /// The set must be complete: every asset of this app that is still in the library. An id left out is taken as deleted
    /// and its link is cleared for good; nothing brings it back. Under limited Photos access the app sees only some assets,
    /// so a caller that cannot list them all must not call this.
    public func reconcile(assetsStillInPhotos: Set<String>) throws -> [UUID] {
        var cleared: [UUID] = []
        for n in all() {
            guard let a = n.photosAssetID, !assetsStillInPhotos.contains(a) else { continue }
            if (try? setPhotosAssetID(nil, for: n.id)) != nil { cleared.append(n.id) }
        }
        return cleared
    }
}
