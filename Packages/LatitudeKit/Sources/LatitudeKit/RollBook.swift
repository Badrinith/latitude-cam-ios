import Foundation

/// One roll of film: the stock it was started with and, if the photographer chose one, its length.
public struct Roll: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var stockID: String
    public let startedAt: Date
    public var length: Int?                      // nil: no length (the default, §9.5)
    /// True for a roll made by an import; the camera never takes it as its current roll.
    public var imported: Bool
    public init(id: UUID = UUID(), stockID: String, startedAt: Date, length: Int? = nil, imported: Bool = false) {
        self.id = id; self.stockID = stockID; self.startedAt = startedAt; self.length = length; self.imported = imported
    }

    private enum CodingKeys: String, CodingKey { case id, stockID, startedAt, length, imported }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        stockID = try c.decode(String.self, forKey: .stockID)
        startedAt = try c.decode(Date.self, forKey: .startedAt)
        length = try c.decodeIfPresent(Int.self, forKey: .length)
        imported = try c.decodeIfPresent(Bool.self, forKey: .imported) ?? false
    }
    /// `imported` is written only when true, so a camera roll's bytes are unchanged.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(stockID, forKey: .stockID); try c.encode(startedAt, forKey: .startedAt)
        try c.encodeIfPresent(length, forKey: .length)
        if imported { try c.encode(true, forKey: .imported) }
    }

    /// "07", or "07/36" with a length; two digits at least.
    public func frameLabel(_ frame: Int) -> String {
        String(format: "%02d", frame) + (length.map { String(format: "/%02d", $0) } ?? "")
    }
}

/// The rolls, kept in `rolls.json` beside the store's folders (written atomically and flushed).
/// The store lists only folders named by a UUID, so this file and any damaged copy are never taken for a negative.
/// The current roll is the newest camera roll (import rolls are never current).
public actor RollBook {
    private let root: URL
    private var file: URL { root.appendingPathComponent("rolls.json") }
    private var rolls: [Roll]

    /// A `rolls.json` that cannot be read is renamed `rolls.json.damaged-<date>` and a fresh book started;
    /// it is never deleted, and if it cannot be set aside this throws rather than overwrite it.
    public init(root: URL) throws {
        self.root = root
        let fm = FileManager.default, file = root.appendingPathComponent("rolls.json")
        do { try fm.createDirectory(at: root, withIntermediateDirectories: true) } catch { throw StoreError.cannotWrite }
        guard fm.fileExists(atPath: file.path) else { rolls = []; return }
        if let data = try? Data(contentsOf: file), let read = try? JSONDecoder().decode([Roll].self, from: data) {
            rolls = read; return
        }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyyMMdd-HHmmss.SSS"
        do { try fm.moveItem(at: file, to: root.appendingPathComponent("rolls.json.damaged-\(f.string(from: Date()))")) }
        catch { throw StoreError.cannotWrite }
        rolls = []
    }

    /// The current roll, starting one with `stockID` if there is none.
    public func current(startingWith stockID: String, at now: Date) throws -> Roll {
        if let last = rolls.last(where: { !$0.imported }) { return last }
        return try startNew(stockID: stockID, length: nil, at: now)
    }

    /// A new import roll on neutral-200. `id` lets the importer name the roll before its first frame is stored.
    public func startImport(at now: Date, id: UUID = UUID()) throws -> Roll {
        let roll = Roll(id: id, stockID: "neutral-200", startedAt: now, imported: true)
        try save(rolls + [roll])
        return roll
    }

    public func startNew(stockID: String, length: Int?, at now: Date) throws -> Roll {
        let roll = Roll(stockID: stockID, startedAt: now, length: length)
        try save(rolls + [roll])
        return roll
    }

    /// Changes the film of a roll; for a roll with no frames yet (the caller checks). Throws if there is no such roll.
    public func setStock(_ stockID: String, for roll: UUID) throws -> Roll {
        // shortcut: an unknown roll reports cannotWrite, the book's one failure; give it its own case if a caller must tell them apart.
        guard let i = rolls.firstIndex(where: { $0.id == roll }) else { throw StoreError.cannotWrite }
        var new = rolls
        new[i].stockID = stockID
        try save(new)
        return new[i]
    }

    /// Oldest first.
    public func all() -> [Roll] { rolls }

    /// Memory follows the file once the new bytes are written, even if the flush after it throws, so the two never disagree.
    private func save(_ new: [Roll]) throws {
        do { try JSONEncoder().encode(new).write(to: file, options: .atomic) } catch { throw StoreError.cannotWrite }
        rolls = new
        try flushToDisk(file); try flushToDisk(root)
    }
}
