import Foundation

public struct SweepResult: Sendable, Equatable { public let promoted: [UUID]; public let removed: Int }
public enum StoreChange: Sendable, Equatable { case added(UUID), changed(UUID), removed(UUID) }

/// Keeps negatives on disk: `root/<negative id>/record.json` plus one file per layer.
public actor NegativeStore {
    private let root: URL
    private let fm = FileManager.default
    private var listeners: [UUID: AsyncStream<StoreChange>.Continuation] = [:]

    public init(root: URL) throws {
        self.root = root
        do { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
        catch { throw StoreError.cannotWrite }
    }

    private func folder(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    private func recordURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("record.json") }
    private func fileURL(_ layer: Layer, _ id: UUID) -> URL { resolve(layer, in: folder(id)) }

    /// The layer's file in `dir`: the default name if present, else the one file named `<layer>.*` (an imported file keeps
    /// its own extension), else the default name.
    private func resolve(_ layer: Layer, in dir: URL) -> URL {
        // shortcut: fixed default extensions (.dng for RAW, .heic for the processed image, .tiff for depth, .bin otherwise).
        let ext = switch layer { case .sensorRAW, .proRAW: "dng"; case .processed: "heic"; case .depth: "tiff"; default: "bin" }
        let standard = dir.appendingPathComponent("\(layer.rawValue).\(ext)")
        if fm.fileExists(atPath: standard.path) { return standard }
        let found = ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.deletingPathExtension().lastPathComponent == layer.rawValue && !$0.pathExtension.isEmpty }
        return found.count == 1 ? found[0] : standard
    }

    private func flush(_ url: URL) throws { try flushToDisk(url) }

    /// Writes the record's bytes; the caller flushes them with `flushRecord(in:)`.
    private func encode(_ n: Negative, to dir: URL) throws {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]     // with the fixed layer order, an unchanged record writes the same bytes
        try e.encode(n).write(to: dir.appendingPathComponent("record.json"), options: .atomic)
    }

    private func flushRecord(in dir: URL) throws {
        try flush(dir.appendingPathComponent("record.json")); try flush(dir)
    }

    /// Announces `.changed` once the new bytes are written, even if the flush after it throws.
    private func write(_ n: Negative) throws {
        do { try encode(n, to: folder(n.id)) } catch { throw StoreError.cannotWrite }
        announce(.changed(n.id))
        try flushRecord(in: folder(n.id))
    }

    /// All-or-nothing: build the negative in a staging folder (ignored by listings), then rename it into place.
    public func add(_ negative: Negative, files: [Layer: URL]) throws {
        try add(negative, files: files, moving: false)
    }

    /// As `add(_:files:)`, but when `moving` is true the sources (the camera's temporary files) are removed once the negative is
    /// durably in place. The files are always copied in (an APFS clone on the same volume), so until then the sources stay the
    /// only copy a crash cannot take: a leftover temp file is harmless, a lost RAW is not.
    /// If the final flush throws, the folder is in place but may not be durable; the sources are still there and a retry
    /// gets `alreadyExists`.
    public func add(_ negative: Negative, files: [Layer: URL], moving: Bool) throws {
        try add(negative, files: files, moving: moving, keepingExtensions: false)
    }

    /// With `keepingExtensions` each file is stored as `<layer>.<its own extension>` (an import: `CIRAWFilter` and the processed
    /// check read the extension); camera frames pass false and keep the fixed names.
    func add(_ negative: Negative, files: [Layer: URL], moving: Bool, keepingExtensions: Bool) throws {
        guard Set(files.keys) == negative.layers else { throw StoreError.mismatchedLayers }
        guard !fm.fileExists(atPath: folder(negative.id).path) else { throw StoreError.alreadyExists(negative.id) }
        let staging = root.appendingPathComponent(".staging-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            for (layer, source) in files {
                let name = keepingExtensions && !source.pathExtension.isEmpty
                    ? "\(layer.rawValue).\(source.pathExtension.lowercased())" : fileURL(layer, negative.id).lastPathComponent
                let target = staging.appendingPathComponent(name)
                try fm.copyItem(at: source, to: target)
                try flush(target)
            }
            try encode(negative, to: staging)
            try flushRecord(in: staging)
            try fm.moveItem(at: staging, to: folder(negative.id))
        } catch {
            try? fm.removeItem(at: staging)
            throw StoreError.cannotWrite
        }
        try flush(root)
        announce(.added(negative.id))
        if moving { for s in files.values { try? fm.removeItem(at: s) } }
    }

    /// Run once at launch. A `.staging-` folder holding a decodable record whose layer files are all present is moved into place
    /// (it may be the only copy of a shot); any other `.staging-` or `.trash-` folder is removed. Folders already in place are untouched.
    /// Promotions come first, then removals; a folder that fails is skipped and `cannotWrite` is thrown after the rest are done.
    /// Assumes one store per root: an add running in another store could have its staging folder removed.
    public func sweep() throws -> SweepResult {
        let entries: [URL]
        do { entries = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) } catch { throw StoreError.cannotWrite }
        var promoted: [UUID] = [], removed = 0, failed = false, leftovers: [URL] = []
        for dir in entries {
            let name = dir.lastPathComponent
            if name.hasPrefix(".trash-") { leftovers.append(dir); continue }
            guard name.hasPrefix(".staging-") else { continue }
            guard let data = try? Data(contentsOf: dir.appendingPathComponent("record.json")),
                  let n = try? JSONDecoder().decode(Negative.self, from: data),
                  n.layers.allSatisfy({ fm.fileExists(atPath: resolve($0, in: dir).path) }),
                  !fm.fileExists(atPath: folder(n.id).path) else { leftovers.append(dir); continue }
            do { try fm.moveItem(at: dir, to: folder(n.id)); try flush(root) } catch { failed = true; continue }
            promoted.append(n.id)
            announce(.added(n.id))
        }
        for dir in leftovers {
            do { try fm.removeItem(at: dir); removed += 1 } catch { failed = true }
        }
        if failed { throw StoreError.cannotWrite }
        return SweepResult(promoted: promoted, removed: removed)
    }

    /// A new stream per call; every add, record change and delete after the call is delivered to every open stream.
    public func changes() -> AsyncStream<StoreChange> {
        let (stream, continuation) = AsyncStream<StoreChange>.makeStream()
        let key = UUID()
        listeners[key] = continuation
        continuation.onTermination = { [weak self] _ in Task { await self?.dropListener(key) } }
        return stream
    }

    private func dropListener(_ key: UUID) { listeners[key] = nil }

    private func announce(_ change: StoreChange) {
        for c in listeners.values { c.yield(change) }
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

    public func setPhotosRecipeDigest(_ digest: String?, for id: UUID) throws {
        var n = try negative(id); n.photosRecipeDigest = digest; try write(n)
    }

    public func setLost(_ lost: Double?, for id: UUID) throws {
        var n = try negative(id); n.lost = lost; try write(n)
    }

    public func setLight(_ light: Double?, for id: UUID) throws {
        var n = try negative(id); n.light = light; try write(n)
    }

    public func setMatch(_ match: Double?, for id: UUID) throws {
        var n = try negative(id); n.match = match; try write(n)
    }

    public func setSource(_ source: Source?, for id: UUID) throws {
        var n = try negative(id)
        if let source, !n.layers.contains(source.layer) { throw StoreError.layerMissing(source.layer) }
        n.source = source; try write(n)
    }

    public func setProcessed(_ processed: Bool, of id: UUID) throws {
        var n = try negative(id); n.processed = processed; try write(n)
    }

    public func move(_ id: UUID, toRoll roll: UUID) throws {
        var n = try negative(id); n.rollID = roll; try write(n)
    }

    /// Works on damaged negatives too. Renames first so an interruption cannot leave a half-deleted negative.
    /// Not flushed: a crash may bring a deleted negative back, never lose one.
    public func delete(_ id: UUID) throws {
        guard fm.fileExists(atPath: folder(id).path) else { throw StoreError.unknownNegative(id) }
        let trash = root.appendingPathComponent(".trash-\(UUID().uuidString)", isDirectory: true)
        do { try fm.moveItem(at: folder(id), to: trash) } catch { throw StoreError.cannotWrite }
        announce(.removed(id))
        try? fm.removeItem(at: trash)
    }

    /// Record first, then the file: a leftover file is harmless, a wrong record is not.
    /// A frame keeps at least one picture: depth and the gain map are not pictures.
    public func delete(layer: Layer, of id: UUID) throws {
        var n = try negative(id)
        if n.layers.subtracting([layer]).isDisjoint(with: [.sensorRAW, .proRAW, .processed]) { throw StoreError.lastLayer }
        n.layers.remove(layer)
        if n.source?.layer == layer { n.source = nil }
        try write(n)
        try? fm.removeItem(at: fileURL(layer, id))
    }

    /// The size of each listed layer's file; a missing file counts 0.
    public func bytes(of id: UUID) throws -> [Layer: Int64] {
        Dictionary(uniqueKeysWithValues: try negative(id).layers.map { l in
            (l, (try? fm.attributesOfItem(atPath: fileURL(l, id).path)[.size] as? NSNumber)?.int64Value ?? 0)
        })
    }

    public func bytes(inRoll rollID: UUID) -> Int64 { bytes(of: negatives(inRoll: rollID)) }

    /// For negatives already read: `bytes(inRoll:)` reads every record of the store again.
    public func bytes(of negatives: [Negative]) -> Int64 {
        negatives.reduce(0) { sum, n in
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

/// Forces a file's or folder's contents to the disk itself, not just the drive's cache.
func flushToDisk(_ url: URL) throws {
    let fd = open(url.path, O_RDONLY)
    guard fd >= 0 else { throw StoreError.cannotWrite }
    defer { close(fd) }
    if fcntl(fd, F_FULLFSYNC) == -1, fsync(fd) == -1 { throw StoreError.cannotWrite }
}
