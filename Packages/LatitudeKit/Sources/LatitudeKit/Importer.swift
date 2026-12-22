import Foundation
import ImageIO
import CoreImage

/// One picked file: where it is, the picker asset's identifier and creation date when it has them.
public struct ImportItem: Sendable {
    public let file: URL
    public let assetID: String?
    public let created: Date?
    public init(file: URL, assetID: String?, created: Date?) { self.file = file; self.assetID = assetID; self.created = created }
}

public struct ImportResult: Equatable, Sendable {
    public var imported: [UUID]
    public var alreadyHere: Int
    public var unreadable: Int
    /// The import roll; nil when nothing was imported, so no roll was made.
    public var rollID: UUID?
    public init(imported: [UUID], alreadyHere: Int, unreadable: Int, rollID: UUID?) {
        self.imported = imported; self.alreadyHere = alreadyHere; self.unreadable = unreadable; self.rollID = rollID
    }
}

/// Brings picked files into the store as negatives, each all-or-nothing, in one import roll opened on the first success.
public struct Importer: Sendable {
    let store: NegativeStore
    let rolls: RollBook
    let decoder: RawDecoder

    public init(store: NegativeStore, rolls: RollBook, decoder: RawDecoder) {
        self.store = store; self.rolls = rolls; self.decoder = decoder
    }

    /// Imports a list of files already on disk, one session; `progress` hears (i, n) as item i starts.
    public func run(_ items: [ImportItem], now: Date, progress: @Sendable (Int, Int) -> Void) async -> ImportResult {
        let session = session(now: now)
        for (i, item) in items.enumerated() {
            progress(i + 1, items.count)
            await session.add(item)
        }
        return await session.result
    }

    /// One import, fed an item at a time as each file arrives, so a pick streams into the store; all of it goes in one roll.
    public func session(now: Date) -> Session { Session(importer: self, now: now) }

    public actor Session {
        let importer: Importer, now: Date
        /// The roll's id, so the first frame can name it before the roll exists.
        let reserved = UUID()
        public private(set) var result = ImportResult(imported: [], alreadyHere: 0, unreadable: 0, rollID: nil)
        private var seen: Set<String>?

        init(importer: Importer, now: Date) { self.importer = importer; self.now = now }

        /// Brings one file in, all or nothing; the roll opens on the first success. `nil` is a file that never arrived: unreadable.
        public func add(_ item: ImportItem?) async {
            guard let item else { result.unreadable += 1; return }
            let store = importer.store
            if seen == nil { seen = Set(await store.allNegatives().compactMap { $0.imported?.assetID }) }
            if let a = item.assetID, seen?.contains(a) == true { result.alreadyHere += 1; return }
            guard let layer = try? Importer.layer(for: item.file, decoder: importer.decoder) else { result.unreadable += 1; return }
            var recipe = Recipe.neutral
            recipe.film = .picking(FilmStock.neutral200)
            var n = Negative(id: UUID(), rollID: reserved, shotAt: Importer.shotDate(item.file, created: item.created, now: now),
                             recipe: recipe, layers: [layer], processed: layer == .processed, photosAssetID: nil)
            n.imported = ImportedFrom(assetID: item.assetID, at: now)
            n.place = Place(file: item.file, at: n.shotAt)
            do {
                try await store.add(n, files: [layer: item.file], moving: false, keepingExtensions: true)
                if result.rollID == nil { result.rollID = try await importer.rolls.startImport(at: now, id: reserved).id }
            } catch {
                try? await store.delete(n.id)      // a frame must not outlive a roll that failed to open
                result.unreadable += 1; return
            }
            result.imported.append(n.id)
            if let a = item.assetID { seen?.insert(a) }
        }
    }

    /// A non-RAW image is `.processed`; a RAW the decoder opens is `.proRAW` or `.sensorRAW`; anything else is unreadable.
    static func layer(for url: URL, decoder: RawDecoder) throws -> Layer {
        if RawDecoder.isProcessed(url) {
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(src) > 0,
                  CGImageSourceCreateImageAtIndex(src, 0, nil) != nil else { throw RawError.unreadable }
            return .processed
        }
        let f = try decoder.open(url)
        return CameraProfiles.guessedKind(of: f) == .proRAW ? .proRAW : .sensorRAW
    }

    /// The file's EXIF DateTimeOriginal (with its offset when it has one, else read in the device's zone), else the picker's
    /// creation date, else `now`.
    static func shotDate(_ url: URL, created: Date?, now: Date) -> Date {
        if let src = CGImageSourceCreateWithURL(url as CFURL, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
           let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any],
           let text = exif[kCGImagePropertyExifDateTimeOriginal] as? String {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy:MM:dd HH:mm:ss"
            f.timeZone = (exif[kCGImagePropertyExifOffsetTimeOriginal] as? String).flatMap(zone) ?? .current
            if let d = f.date(from: text) { return d }
        }
        return created ?? now
    }

    /// "+05:30" or "-08:00".
    private static func zone(_ offset: String) -> TimeZone? {
        let p = offset.split(separator: ":")
        guard offset.count >= 5, let sign = offset.first, sign == "+" || sign == "-", p.count == 2,
              let h = Int(p[0].dropFirst()), let m = Int(p[1]) else { return nil }
        return TimeZone(secondsFromGMT: (sign == "-" ? -1 : 1) * (h * 3600 + m * 60))
    }
}
