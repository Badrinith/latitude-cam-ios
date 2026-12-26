import Foundation
import ImageIO
import LatitudeKit
import Observation

/// One roll as the gallery shows it: its frames oldest first, and what they take up.
struct GalleryRoll: Identifiable, Equatable {
    let roll: Roll
    /// Counts rolls from the first started, 1-based.
    let number: Int
    var frames: [Negative]
    var bytes: Int64
    /// The start date as "14 NOV", made by the model so the locale and time zone are its own.
    let dateText: String
    /// "Imported 13 Dec" for an import roll, which has no number; nil for a camera roll.
    var importTitle: String?

    var id: UUID { roll.id }
    var title: String { importTitle ?? "Roll \(String(format: "%02d", number))" }
    /// The roll's film.
    var film: String { FilmStock.stock(id: roll.stockID).name }
    var subtitle: String {
        "\(film), \(countLine)"
    }
    /// The film with its latitude: "Harvest 200, 11 stops".
    var filmLine: String { "\(film), \(bracket) stops" }
    /// The frame count and start date: "12 frames, 14 Nov".
    var countLine: String { "\(frames.count) \(frames.count == 1 ? "frame" : "frames"), \(dateText)" }
    /// The film's latitude in whole stops, the meter's bracket figure: 11 for "[11]".
    var bracket: Int {
        let r = FilmStock.stock(id: roll.stockID).latitude()
        return Int((r.upperBound - r.lowerBound).rounded())
    }
}

/// The rolls and frames of the store, kept in step with it while `follow()` runs.
@MainActor @Observable final class GalleryModel {
    private(set) var rolls: [GalleryRoll] = []
    private(set) var loaded = false
    /// The roll the camera is shooting: the book's newest camera roll.
    private(set) var inCamera: UUID?
    private let darkroom: Darkroom, images: FrameImages
    private let dates = DateFormatter(), yearDates = DateFormatter()
    private let timeZone: TimeZone
    private var inPhotosIDs: Set<String> = []
    private var generation = 0
    /// Deletes under way, their pictures perhaps still running into the bin: the rolls stay as they are until the last is over.
    private var leaving = 0
    private var going: Set<UUID> = []
    /// The camera profiles the colour figures read; the shipped list unless a test injects one.
    private let profiles: [CameraProfile]

    init(darkroom: Darkroom, images: FrameImages, profiles: [CameraProfile] = CameraProfiles.shipped, locale: Locale = .current, timeZone: TimeZone = .current) {
        self.darkroom = darkroom; self.images = images; self.profiles = profiles
        self.timeZone = timeZone
        dates.dateFormat = "d MMM"; dates.locale = locale; dates.timeZone = timeZone
        yearDates.dateFormat = "d MMM yyyy"; yearDates.locale = locale; yearDates.timeZone = timeZone
    }

    // MARK: Clips

    /// The page the gallery is on: the clips, or the rolls.
    var showsClips = false
    /// The videos in the album, newest first.
    private(set) var clips: [Clip] = []
    private(set) var clipsLoaded = false
    /// The pictures the grid has drawn, so a page can grow with one already in it.
    @ObservationIgnored var stills: [String: CGImage] = [:]
    var library: PhotoLibrary { darkroom.library }
    var luts: LUTShelf { darkroom.luts }
    func loadClips() async { clips = await library.movies(); clipsLoaded = true }

    // MARK: Rolls

    func load() async {
        generation += 1
        let mine = generation
        let negatives = await darkroom.store.allNegatives()
        let known = await darkroom.rolls.all()
        var built: [GalleryRoll] = []
        let knownIDs = Set(known.map(\.id))
        let byRoll = Dictionary(grouping: negatives, by: \.rollID)
        // A negative whose roll the book has lost (a damaged rolls.json) is kept in a roll made from its frames.
        let orphans: [Roll] = byRoll.filter { !knownIDs.contains($0.key) }.compactMap { id, frames in
            guard let first = frames.first, let started = frames.map(\.shotAt).min() else { return nil }
            // Frames that were all imported make an import roll, dated by when they came in.
            if let imports = frames.compactMap(\.imported?.at).min(), frames.allSatisfy({ $0.imported != nil }) {
                return Roll(id: id, stockID: first.recipe.film.stockID, startedAt: imports, imported: true)
            }
            return Roll(id: id, stockID: first.recipe.film.stockID, startedAt: started)
        }
        let ordered = known.sorted { $0.startedAt < $1.startedAt } + orphans.sorted { $0.startedAt < $1.startedAt }
        var number = 0
        for roll in ordered {
            let frames = byRoll[roll.id] ?? []
            if !roll.imported { number += 1 }     // import rolls take no camera roll number; an empty camera roll still does
            guard !frames.isEmpty else { continue }
            built.append(GalleryRoll(roll: roll, number: roll.imported ? 0 : number, frames: frames,
                                     bytes: await darkroom.store.bytes(of: frames),
                                     dateText: dates.string(from: roll.startedAt),
                                     importTitle: roll.imported ? importTitle(roll.startedAt) : nil))
        }
        guard mine == generation, leaving == 0 else { return }     // a newer load is under way, or one follows the landing, and wins
        rolls = built.reversed()
        inCamera = known.last { !$0.imported }?.id
        loaded = true
        // Photos may take its time to answer: the rolls are not kept waiting for it.
        let present = await darkroom.library.existing(negatives.compactMap(\.photosAssetID))
        if mine == generation { inPhotosIDs = present }
    }

    /// "Imported 13 Dec", with the year when it is not this one.
    private func importTitle(_ date: Date) -> String {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = timeZone
        let thisYear = cal.component(.year, from: Date()) == cal.component(.year, from: date)
        return "Imported " + (thisYear ? dates : yearDates).string(from: date)
    }

    /// Loads, then reloads on each change of the store until the task is cancelled.
    func follow() async {
        let changes = await darkroom.store.changes()   // subscribed before the first load, so no change falls between
        await load()
        for await _ in changes {
            if Task.isCancelled { break }
            await load()
        }
    }

    /// What Latitude may do in Apple Photos, read fresh each time so a change in iPhone Settings shows on return.
    var photosAccess: LibraryAccess { darkroom.library.access }

    /// The file the frame develops from.
    func file(of n: Negative) async -> URL? { try? await darkroom.store.url(for: Source.chosen(for: n).layer, of: n.id) }
    func inPhotos(_ n: Negative) -> Bool { n.photosAssetID.map(inPhotosIDs.contains) ?? false }

    /// Gives the roll's frames the film, drops their developed pictures, and returns how many changed.
    /// Reloads even when a write fails: the frames written before it, and the roll's film, have changed.
    func changeFilm(of roll: UUID, to stock: FilmStock) async throws -> Int {
        let images = images
        do {
            let changed = try await darkroom.changeFilm(of: roll, to: stock, forgetting: { await images.forget($0) })
            await load()
            return changed
        } catch {
            await load()
            throw error
        }
    }

    /// "/" and ":" are stripped from both parts so a name can't make a path.
    static func recipeFileName(stock: String, title: String) -> String {
        let clean = { (s: String) in s.filter { $0 != "/" && $0 != ":" } }
        return "\(clean(stock)) — \(clean(title)).latrecipe"
    }

    /// The newest frame's recipe as a .latrecipe file in the temporary folder; nil for an empty roll.
    func recipeFile(for rollID: UUID) throws -> URL? {
        guard let roll = rolls.first(where: { $0.id == rollID }), let newest = roll.frames.max(by: { $0.shotAt < $1.shotAt }) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(Self.recipeFileName(stock: FilmStock.stock(id: newest.recipe.film.stockID).name, title: roll.title))
        try newest.recipe.encoded().write(to: url, options: .atomic)
        return url
    }

    /// `gone` runs once it is deleted, before the roll shows it.
    @discardableResult func delete(_ id: UUID, confirmed: Bool = false, gone: () async -> Void = {}) async throws -> Deleted {
        guard going.insert(id).inserted else { return .kept }
        defer { going.remove(id) }
        var result = Deleted.gone
        try await inOneGo {
            // In the queue of develops and edits, so one on its way to Photos lands first and goes too.
            result = try await darkroom.photos.run { [darkroom] in
                if let asset = try await darkroom.store.negative(id).photosAssetID, await darkroom.library.existing([asset]).contains(asset) {
                    guard try await darkroom.library.delete(asset) else { return .kept }
                } else if !confirmed { return .unasked }
                try await darkroom.store.delete(id)
                return .gone
            }
            guard result == .gone else { return }
            await images.forget(id)
            await gone()
        }
        return result
    }
    /// `unasked`: Photos has no copy to ask about, so the app asks and calls again, confirmed.
    enum Deleted { case gone, kept, unasked }
    /// Photos access is off, so its copy of the frame can't be deleted.
    func isOutOfReach(_ n: Negative) -> Bool { n.photosAssetID != nil && photosAccess == .refused }

    /// The rolls change once `work` is over, not as each frame goes.
    private func inOneGo(_ work: () async throws -> Void) async throws {
        leaving += 1
        do { try await work() } catch { leaving -= 1; await load(); throw error }
        leaving -= 1
        await load()
    }

    /// Removes Latitude's copy of the negatives the owner confirmed. Apple Photos is not touched.
    func deleteRAWs(_ ids: [UUID]) async throws {
        try await inOneGo {
            for id in ids {
                try await darkroom.store.delete(id)
                await images.forget(id)
            }
        }
    }

    /// Drops one layer; the frame stays, and a chosen source that was this layer is cleared by the store.
    /// The picture is forgotten, since the layer it was developed from may be the one that went.
    func deleteLayer(_ layer: Layer, of id: UUID) async throws {
        let wasChosen = (try? await darkroom.store.negative(id)).map { Source.chosen(for: $0).layer == layer && $0.photosAssetID != nil } ?? false
        do { try await darkroom.store.delete(layer: layer, of: id) } catch { await load(); throw error }
        await images.forget(id)
        if wasChosen { darkroom.updatePhotos(id) }     // Photos holds a render of the layer that went
        await load()
    }

    /// The size of each layer's file, 0 for a missing one; empty when the frame is gone.
    func layerBytes(of id: UUID) async -> [Layer: Int64] { (try? await darkroom.store.bytes(of: id)) ?? [:] }

    /// The frame's own meter reading, from its negative opened small, off the main actor; nil when it cannot be opened.
    func reading(of id: UUID) async -> MeterReading? {
        guard let n = try? await darkroom.store.negative(id) else { return nil }
        let developer = darkroom.developer, source = Source.chosen(for: n), lens = n.recipe.optics.lensCorrection, limit = LiveMeter.limit
        return await Task.detached {
            guard let open = try? await developer.open(id, source: source, longEdge: 512, lensCorrection: lens), let gpu = try? GPU.shared()
            else { return nil }
            return Meter(gpu: gpu).read(open.image.texture, limit: limit)
        }.value
    }

    /// The profile of the frame's chosen RAW layer (the one every decode reads), read from the file's metadata off the main actor (no pixels decoded); nil when
    /// none matches or the file cannot be read.
    func colourProfile(of id: UUID) async -> CameraProfile? {
        guard !profiles.isEmpty, let n = try? await darkroom.store.negative(id) else { return nil }
        let kind = Source.chosen(for: n), list = profiles
        guard kind != .processed, let url = try? await darkroom.store.url(for: kind.layer, of: id) else { return nil }
        return await Task.detached { CameraProfiles.profile(for: url, kind: kind, in: list) }.value
    }

    /// What About lists: the profiles for this phone's model (the TIFF Model of the newest RAW negative), each as its lens's
    /// focal length and figure. Empty when there is no profile, no RAW to name the model, or no match.
    func colourAccuracy() async -> [SettingsScreen.ColourRow] {
        guard !profiles.isEmpty else { return [] }
        let raws = await darkroom.store.allNegatives().filter { Source.best(for: $0) != .processed }
        guard let newest = raws.max(by: { $0.shotAt < $1.shotAt }),
              let url = try? await darkroom.store.url(for: Source.best(for: newest).layer, of: newest.id) else { return [] }
        let model = await Task.detached { Self.model(of: url) }.value
        return SettingsScreen.colourRows(profiles, model: model)
    }

    nonisolated private static func model(of url: URL) -> String? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else { return nil }
        return (props[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFModel] as? String
    }

    /// Sets the layer the frame develops from, forgets its pictures, and re-develops it in Photos when it is there.
    func developFrom(_ source: Source, for id: UUID) async throws {
        try await darkroom.store.setSource(source, for: id)
        await images.forget(id)
        if let n = try? await darkroom.store.negative(id), n.photosAssetID != nil { darkroom.updatePhotos(id) }
        await load()
    }
}
