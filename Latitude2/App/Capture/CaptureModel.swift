import CoreGraphics
import Foundation
import ImageIO
import LatitudeKit
import Observation
import os

extension CaptureMetadata {
    /// The first bit of EXIF's Flash.
    var flashFired: Bool { numbers["Flash"].map { Int($0) & 1 == 1 } == true }
}

/// What the pill says after a firing. The reasons are plain sentences.
enum CaptureResult: Equatable { case saved(frame: Int), savedNotInPhotos(frame: Int, why: String), notSaved(String) }

/// Runs each shot: check space, shoot, keep the negative in the store, count the frame; then, in the background and one at a time
/// in shot order, develop a HEIF and save it to Photos. The negative is in the store before anything else happens to it.
@MainActor @Observable final class CaptureModel {
    nonisolated static let firstStock = "neutral-200"
    /// Enough for a 48 MP develop's scratch raster (about 290 MB) and its output, plus the RAW: about 365 MB.
    nonisolated static let leastFreeSpace: Int64 = 400_000_000
    /// The free-space figure is read at most this often: the lens asks many times a second, and the query can take 400 ms.
    nonisolated static let spaceInterval: TimeInterval = 3

    nonisolated static let storageFull = "Storage is full."
    nonisolated static let notKept = "The photograph could not be kept."
    nonisolated static let photosOff = "Photos access is off."
    nonisolated static let photosFailed = "Photos could not take the photograph."
    nonisolated static let notDeveloped = "The photograph could not be developed."
    /// The sentences CameraFeed and SyntheticFeed throw as StillError.failed, and this model's own for an unknown error.
    /// Every other refusal from the camera (not ready, interrupted) is the camera being busy.
    nonisolated static let cameraFailures: Set<String> = ["The camera cannot take photographs.", "The photograph could not be written.",
                                                          "The camera returned no photograph.", "The camera could not take the photograph."]

    var size: StillSize {
        didSet { Preferences.size = size; askDepth() }
    }
    var format: StillFormat {
        didSet { Preferences.format = format; askDepth() }
    }
    var keepDepth: Bool {
        didSet { Preferences.keepDepth = keepDepth; askDepth() }
    }
    private(set) var roll: Roll?
    private(set) var frame = 0
    private(set) var developing = 0
    /// Photographs that have reached Photos since launch.
    private(set) var delivered = 0
    /// Photographs taken in from the locked camera this launch, for what shows the newest ones.
    private(set) var takenIn = 0
    /// A shot is between the shutter and the store: the roll must not change under it.
    var firing: Bool { taking > 0 }
    private var taking = 0                     // a quick second shot starts before the first is kept
    /// `start()` has counted the current roll's frames; until then `frame` is not known.
    private(set) var counted = false
    /// The last result, from a shot or from the develop queue.
    private(set) var lastResult: CaptureResult?
    private(set) var refusal: String?
    var canShoot: Bool { refusal == nil }

    /// The manual white a shot is taken with, asked for as it fires; nil for automatic. Set by the screen.
    @ObservationIgnored var white: (@MainActor () -> CapturedWhite?)?
    /// Whether the front camera is taking it, asked for as it fires; set by the screen.
    @ObservationIgnored var isSelfie: (@MainActor () -> Bool)?
    /// The live meter's bins (quarter stops from `MeterReading.lowestStop`), asked for as it fires, to learn the meter's limit from; set by the screen.
    @ObservationIgnored var bins: (@MainActor () -> [Float])?
    /// The viewfinder as it is at the shutter, taken as it fires, to compare with the developed still; set by the screen.
    /// Returns at once with a way to wait for the picture, which may come later or never (nil): the shutter never waits for it.
    @ObservationIgnored var snapshot: (@MainActor () -> (@Sendable () async -> CGImage?))?
    /// Like `snapshot`, but in the neutral recipe: what a RAW's brightness is set from, as its file does not say how bright the viewfinder was.
    @ObservationIgnored var lightSnapshot: (@MainActor () -> (@Sendable () async -> CGImage?))?
    /// A shot's `light` was written after it was kept: a picture of it developed before that is stale.
    @ObservationIgnored var onLight: (@MainActor (UUID) async -> Void)?
    /// The newest shot's picture as the viewfinder showed it at the shutter, for the quick preview; nil at each fire, until (and unless) the
    /// snapshot arrives. A shot whose snapshot never comes, or that fails, leaves it nil.
    struct Preview: Identifiable { let id: UUID; let roll: UUID; let image: CGImage }   // id: the shot's negative
    private(set) var quick: Preview?
    /// Like `snapshot`, but sized for the quick preview (about 3 × its point size); when nil the preview uses `snapshot`'s picture.
    @ObservationIgnored var previewSnapshot: (@MainActor () -> (@Sendable () async -> CGImage?))?
    /// How close the last shot's viewfinder was to its developed still (mean ΔE 2000); nil until known, and when it could not be worked out.
    private(set) var lastMatch: Double?
    /// Only results that arrive later, from the develop queue: `fire()` returns its own.
    @ObservationIgnored var onResult: (@MainActor (CaptureResult) -> Void)?
    #if DEBUG
    /// Test hook: the next develop fails, once, as one refused by iOS in the background would.
    @ObservationIgnored var failNextDevelop = false
    #endif

    @ObservationIgnored private let camera: StillCamera
    let darkroom: Darkroom
    private var store: NegativeStore { darkroom.store }
    private var rolls: RollBook { darkroom.rolls }
    private var library: PhotoLibrary { darkroom.library }
    private var exporter: Exporter { darkroom.exporter }
    /// Where the phone is, for the frame's record: nil unless location is on.
    @ObservationIgnored var whereabouts: @MainActor () -> Place? = { Whereabouts.shared.place }
    @ObservationIgnored let freeSpace: @Sendable () -> Int64
    @ObservationIgnored private let now: @Sendable () -> Date
    /// The share of a RAW's pixels that clipped; nil when it cannot be read.
    @ObservationIgnored private let measureLost: @Sendable (URL) async -> Double?
    /// What brings a RAW to the viewfinder's brightness; nil when either cannot be read.
    @ObservationIgnored private let measureLight: @Sendable (URL, Source, CGImage) async -> Light?
    /// The shot's negative developed at a long edge of 32 with the given look; nil when it cannot be.
    @ObservationIgnored private let develop32: @Sendable (UUID, Recipe) async -> CGImage?
    @ObservationIgnored private var newestMatch: UUID?   // the shot whose match may be shown; an older shot finishing late is not
    @ObservationIgnored private var matchTail: Task<Void, Never>?   // the last queued match
    @ObservationIgnored private var pending: [(Negative, Int, CaptureMetadata?)] = []   // shots waiting to develop, in shot order
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var measureTail: Task<Void, Never>?   // the last queued measurement
    /// Queued or finished this launch, so none is queued twice. A failed develop is taken out, so `resume()` can queue it again.
    @ObservationIgnored private var queued: Set<UUID> = []
    @ObservationIgnored private var developFailures: [UUID: Int] = [:]   // a shot that fails twice waits for the next launch
    @ObservationIgnored private var toldPhotosOff = false                 // "Photos access is off." is said once a launch
    @ObservationIgnored private var spaceReadAt: Date?
    @ObservationIgnored private let log = Logger(subsystem: "com.latitude.cam.two", category: "capture")

    init(camera: StillCamera, darkroom: Darkroom,
         freeSpace: @escaping @Sendable () -> Int64, now: @escaping @Sendable () -> Date = Date.init,
         measureLost: (@Sendable (URL) async -> Double?)? = nil,
         measureLight: @escaping @Sendable (URL, Source, CGImage) async -> Light? = { try? decoder?.light(of: $0, kind: $1, shown: $2) },
         develop: (@Sendable (UUID, Recipe) async -> CGImage?)? = nil) {
        self.camera = camera; self.darkroom = darkroom
        self.freeSpace = freeSpace; self.now = now
        self.measureLost = measureLost ?? Self.decodeLost; self.measureLight = measureLight
        if let develop { develop32 = develop } else {
            let images = FrameImages(developer: darkroom.developer, store: darkroom.store,
                                     cacheFolder: URL.cachesDirectory.appendingPathComponent("Match", isDirectory: true))
            // The 32-pixel picture is not kept: its cache files are removed as soon as it is read.
            develop32 = { id, look in
                let image = await images.image(id, recipe: look, longEdge: 32)
                await images.forget(id)
                return image
            }
        }
        size = Preferences.size
        format = Preferences.format
        keepDepth = Preferences.keepDepth
        askDepth()
    }

    /// Tells the camera whether depth is wanted, so a change of format or of the switch opens the 1× lens again before the next shot.
    private func askDepth() { camera.wantDepth(DepthCamera.wanted(format: format, size: size, keep: keepDepth)) }

    /// At launch: finish interrupted adds, find the current roll and its count, and queue every shot not yet in Photos again.
    func start() async {
        Self.clearTemporaryFiles()
        do { _ = try await store.sweep() } catch { log.error("store sweep failed: \(error, privacy: .public)") }
        if let roll = try? await currentRoll() { frame = await store.negatives(inRoll: roll.id).count }
        counted = true
        checkSpace()
        await resume()
    }

    /// Queues again every shot not in Photos that is not queued already: one try per call, never a loop.
    /// Called at launch and on coming back to the app. A shot parked after two failed develops gets two fresh tries:
    /// iOS refuses the GPU to an app in the background, so leaving mid-develop (for Photos, say) fails both tries.
    func resume() async {
        for (id, failures) in developFailures where failures >= 2 { queued.remove(id); developFailures[id] = nil }
        let all = await store.allNegatives()       // oldest first
        for n in all where n.photosAssetID == nil && n.imported == nil && !queued.contains(n.id) {   // an import goes to Photos only when saved
            let number = (all.filter { $0.rollID == n.rollID }.firstIndex { $0.id == n.id } ?? 0) + 1
            develop(n, frame: number, metadata: nil)
        }
        // An edit whose Photos update failed or was cut off: Photos holds an older look. Nil means not known (an older record).
        for n in all where n.photosAssetID != nil {
            if let sent = n.photosRecipeDigest, sent != FrameImages.sentDigest(n) { darkroom.updatePhotos(n.id) }
        }
    }

    /// Leftovers of an earlier launch: the camera's temporary files and unfinished develops. Called before the camera can shoot.
    nonisolated static func clearTemporaryFiles() {
        let fm = FileManager.default, tmp = fm.temporaryDirectory
        try? fm.removeItem(at: tmp.appendingPathComponent("Captures", isDirectory: true))
        for name in (try? fm.contentsOfDirectory(atPath: tmp.path)) ?? []
        where (name.hasPrefix("latitude-develop-") || name.hasPrefix(".export-")) && name.hasSuffix(".heic") {
            try? fm.removeItem(at: tmp.appendingPathComponent(name))
        }
    }

    /// Returns the refusal, if any, reading the free space again at most every `spaceInterval` seconds.
    /// The first reading is waited for; a later one is taken aside, and the last known stands until it is in: the shutter and the screen
    /// never wait for the disk. Writes only on a change, so it is safe to call while a view reads it.
    @discardableResult func checkSpace() -> String? {
        let t = now()
        if let at = spaceReadAt, t >= at, t.timeIntervalSince(at) < Self.spaceInterval { return refusal }
        let first = spaceReadAt == nil
        spaceReadAt = t
        if first { note(space: freeSpace()) }
        else { Task { [freeSpace] in note(space: await Task.detached { freeSpace() }.value) } }
        return refusal
    }

    private func note(space: Int64) {
        let new: String? = space < Self.leastFreeSpace ? Self.storageFull : nil
        if new != refusal { refusal = new }
    }

    func fire() async -> CaptureResult {
        if let refusal = checkSpace() { return finish(.notSaved(refusal)) }
        taking += 1
        defer { taking -= 1 }
        let white = self.white?()
        let isMirrored = isSelfie?() == true && Preferences.mirrorSelfies
        let liveBins = bins?()
        // One request, waited on by the match and the preview alike: a request keeps only one waiter.
        let asked = snapshot?()
        let live = asked.map { request -> @Sendable () async -> CGImage? in
            let picture = Task { await request() }
            return { await picture.value }
        }
        let bigger = previewSnapshot?(), lit = lightSnapshot?()
        lastMatch = nil; newestMatch = nil; quick = nil
        let still: CapturedStill
        do { still = try await camera.capture(size, format) }
        catch { return finish(.notSaved(Self.sentence(error))) }

        let n: Negative
        do {
            let roll = try await currentRoll()
            var recipe = Recipe.neutral
            recipe.film = .picking(FilmStock.stock(id: roll.stockID))
            recipe.crop.flipped = isMirrored      // the editor's own Flip, so the file is untouched and it can be undone
            var made = Negative(id: UUID(), rollID: roll.id, shotAt: still.metadata.shotAt, recipe: recipe, layers: Set(still.files.keys),
                         processed: Set(still.files.keys).isDisjoint(with: [.sensorRAW, .proRAW]), photosAssetID: nil)
            made.white = white
            made.place = whereabouts()
            n = made
            try await store.add(n, files: still.files, moving: true)
        } catch {
            // The camera's temporary file is left where it is: it may be the only copy of the shot.
            log.error("the shot could not be kept: \(error, privacy: .public)")
            return finish(.notSaved(Self.notKept))
        }
        frame += 1                                 // fires are serial: the camera takes one still at a time
        let shot = frame
        // The flash lit the photograph and not the viewfinder: neither its brightness nor the meter is learnt from the other.
        let flashed = still.metadata.flashFired
        if !n.processed { measure(n.id, source: Source.best(for: n), bins: flashed ? nil : liveBins, lit: flashed ? nil : lit) }   // whatever Photos says
        if let live { if flashed { newestMatch = n.id } else { match(n, live: live) } }
        if let picture = bigger ?? live { showQuick(n, live: picture) }
        // With Photos refused the shot is kept but not queued: resume() queues it once access is given. Said once a launch.
        if library.access == .refused, !toldPhotosOff {
            toldPhotosOff = true
            return finish(.savedNotInPhotos(frame: shot, why: Self.photosOff))
        }
        develop(n, frame: shot, metadata: still.metadata)
        return finish(.saved(frame: shot))
    }

    /// Puts the photographs taken on a locked phone (LockedCamera) on the current roll with its film, or the one chosen there, oldest first, and queues them for
    /// Photos like any other shot. True when nothing is left behind, so the folder may be thrown away: a file that could not be kept
    /// stays where it is for the next launch, as it is the only copy.
    func takeIn(_ folder: URL) async -> Bool {
        guard let all = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return false }
        let files = all.filter { $0.pathExtension == "heic" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        var keptAll = true
        for file in files {
            do {
                let roll = try await currentRoll()
                var recipe = Recipe.neutral
                let told = LockedShot.read(file), at = told.at ?? now()
                recipe.film = .picking(FilmStock.stock(id: told.film ?? roll.stockID))
                var n = Negative(id: UUID(), rollID: roll.id, shotAt: at, recipe: recipe, layers: [.processed], processed: true, photosAssetID: nil)
                n.place = Place(file: file, at: at)
                try await store.add(n, files: [.processed: file], moving: true)
                frame += 1; takenIn += 1
            } catch {
                log.error("a photograph from the locked camera could not be kept: \(error, privacy: .public)")
                keptAll = false
            }
        }
        if !files.isEmpty { await resume() }
        return keptAll
    }

    /// Reads the RAW's brightness against the viewfinder's and its lost highlights in the background and keeps them on the negative; the live meter's limit moves a third of the way
    /// to what they say. Independent of Photos: a frame the library refuses is measured too.
    private func measure(_ id: UUID, source: Source, bins: [Float]?, lit: (@Sendable () async -> CGImage?)?) {
        let before = measureTail
        // Chained on the one before, so a burst decodes one frame at a time, in shot order.
        measureTail = Task { [store, measureLost, measureLight, log] in
            await before?.value
            guard let url = try? await store.url(for: source.layer, of: id) else { return }
            if let shown = await lit?(), let light = await measureLight(url, source, shown) {
                do { try await store.setLight(light, for: id); await onLight?(id) }
                catch { log.error("the light of \(id, privacy: .public) was not written: \(error, privacy: .public)") }
            }
            guard source == .sensorRAW, let lost = await measureLost(url) else { return }
            do { try await store.setLost(lost, for: id) } catch { log.error("lost highlights of \(id, privacy: .public) were not written: \(error, privacy: .public)") }
            // Bins are centred on their stop, so the lowest bin's lower edge is half a bin below it.
            guard let bins, let measured = Highlights.limit(bins: bins.map(Double.init), lowestStop: MeterReading.lowestStop - 0.125,
                                                            binWidth: 0.25, lost: lost) else { return }
            Preferences.meterLimit = 0.7 * (Preferences.meterLimit ?? LiveMeter.fallbackLimit) + 0.3 * measured
        }
    }

    /// Compares the viewfinder at the shutter with the negative developed small, in the background and one at a time, and keeps the figure.
    /// The look is the film's without grain, as the viewfinder shows it. Any failure leaves no figure.
    private func match(_ n: Negative, live: @escaping @Sendable () async -> CGImage?) {
        newestMatch = n.id
        let before = matchTail, measured = measureTail     // the light is written first: it changes the develop
        var look = n.recipe
        look.film.grain = 0
        matchTail = Task { [store, develop32, log] in
            await before?.value; await measured?.value
            async let picture = live()
            guard let still = await develop32(n.id, look), let live = await picture else { return }
            let figure = await Task.detached { MatchFigure.figure(live: live, still: still) }.value
            guard let figure, figure.isFinite else { return }
            do { try await store.setMatch(figure, for: n.id) } catch { log.error("the match of \(n.id, privacy: .public) was not written: \(error, privacy: .public)"); return }
            if newestMatch == n.id { lastMatch = figure }
        }
    }

    /// Keeps the snapshot as the quick preview once it arrives, unless a later shot has fired meanwhile.
    private func showQuick(_ n: Negative, live: @escaping @Sendable () async -> CGImage?) {
        Task { [weak self] in
            guard let image = await live() else { return }
            guard let self, newestMatch == n.id else { return }
            quick = Preview(id: n.id, roll: n.rollID, image: image)
        }
    }

    /// Test hook: returns when every match queued so far has finished.
    func matchesSettled() async { await matchTail?.value }

    nonisolated private static let decoder: RawDecoder? = (try? GPU.shared()).map { RawDecoder(gpu: $0) }

    /// The sensor RAW at a long edge of 1024, read back and counted.
    nonisolated private static func decodeLost(_ url: URL) async -> Double? {
        guard let decoder, let image = try? decoder.decode(url, .init(longEdge: 1024, kind: .sensorRAW)) else { return nil }
        return Highlights.lost(of: image)
    }

    private func finish(_ result: CaptureResult) -> CaptureResult {
        lastResult = result
        return result
    }

    /// A result from the develop queue, passed on to `onResult`.
    private func report(_ result: CaptureResult) {
        lastResult = result
        onResult?(result)
    }

    private func reportPhotosOff(frame: Int) {
        guard !toldPhotosOff else { return }
        toldPhotosOff = true
        report(.savedNotInPhotos(frame: frame, why: Self.photosOff))
    }

    /// The viewfinder's look: the roll's film, with no grain (grain shimmers when the live picture is scaled down).
    var liveRecipe: Recipe { Self.liveRecipe(FilmStock.stock(id: roll?.stockID ?? Self.firstStock)) }

    /// The viewfinder's recipe for a film: neutral exposure, the film at full strength, without grain.
    nonisolated static func liveRecipe(_ stock: FilmStock) -> Recipe {
        var r = Recipe.neutral
        r.film = .picking(stock)
        r.film.grain = 0
        return r
    }

    /// Loads a film: a roll with no frames yet changes its film; otherwise a new roll starts with it. Frames taken keep theirs.
    /// Refused (nothing changes) before `start()` has counted the frames or while a shot is in flight.
    func load(_ stock: FilmStock) async throws {
        guard counted, !firing else { return }
        let current = try await currentRoll()
        guard stock.id != current.stockID else { return }
        if frame == 0 {
            roll = try await rolls.setStock(stock.id, for: current.id)
        } else {
            roll = try await rolls.startNew(stockID: stock.id, length: current.length, at: now())
            frame = 0
        }
    }

    /// Reads the current roll again from the book: the gallery may have changed its film.
    func refreshRoll() async {
        guard let id = roll?.id, let fresh = await rolls.all().first(where: { $0.id == id }) else { return }
        // A pick or shot that changed the roll during the await wins over this older read.
        guard roll?.id == id, !firing, fresh != roll else { return }
        roll = fresh
    }

    private func currentRoll() async throws -> Roll {
        if let roll { return roll }
        let current = try await rolls.current(startingWith: Self.firstStock, at: now())
        roll = current
        return current
    }

    /// Queues one shot behind the others. Never waited on by `fire()`.
    /// Not while Photos is refused, so SAVING counts only shots that can reach Photos.
    private func develop(_ n: Negative, frame: Int, metadata: CaptureMetadata?) {
        guard library.access != .refused, queued.insert(n.id).inserted else { return }
        developing += 1
        pending.append((n, frame, metadata))
        guard worker == nil else { return }
        // One worker drains the list in shot order. Default priority: developing has its own Metal queue (GPU.developQueue),
        // so it cannot hold up the viewfinder, and a lower priority made the main thread wait on it (a priority inversion).
        worker = Task {
            while !self.pending.isEmpty {
                let (n, frame, metadata) = self.pending.removeFirst()
                await self.developNow(n, frame: frame, metadata: metadata)
                self.developing -= 1
            }
            self.worker = nil
        }
    }

    /// A develop or library failure takes the shot off the queue's list, so `resume()` or the next launch tries it again;
    /// a shot whose develop fails twice stays off until the next `resume()`.
    private func developNow(_ shot: Negative, frame: Int, metadata: CaptureMetadata?) async {
        guard library.access != .refused else {
            queued.remove(shot.id)
            return reportPhotosOff(frame: frame)
        }
        // In the queue the editor's saves share, so a frame edited before its develop ends up as one photo carrying the edit.
        _ = try? await darkroom.photos.run { await self.developQueued(shot, frame: frame, metadata: metadata) }
    }

    private func developQueued(_ shot: Negative, frame: Int, metadata: CaptureMetadata?) async {
        await measureTail?.value      // the light is written first: it changes the develop
        // Read again: an edit saved while this waited changed the recipe, or already put the frame in Photos.
        guard let n = try? await store.negative(shot.id), n.photosAssetID == nil else { return }
        let source = Source.chosen(for: n)
        // Nil if the file cannot be found or read; the export below then fails and is logged.
        let file = try? await store.url(for: source.layer, of: n.id)
        let metadata = metadata.map { Self.adding(n, to: $0) } ?? file.flatMap { Self.metadata(of: $0, for: n) }
        let heif = FileManager.default.temporaryDirectory.appendingPathComponent("latitude-develop-\(UUID().uuidString).heic")
        defer { try? FileManager.default.removeItem(at: heif) }
        do {
            #if DEBUG
            if failNextDevelop { failNextDevelop = false; throw ExportError.couldNotWrite }
            #endif
            // A live recipe has no masks, so this is .none and runs no Vision; an edit saved while the develop waited may have some.
            try await exporter.export(n.id, recipe: n.recipe, source: source, format: .heif10, to: heif, metadata: metadata,
                                      mattes: await darkroom.matteMaker.mattes(for: n, recipe: n.recipe))
        } catch {
            log.error("develop failed for \(n.id, privacy: .public): \(error, privacy: .public)")
            developFailures[n.id, default: 0] += 1
            guard developFailures[n.id, default: 0] >= 2 else { queued.remove(n.id); return }
            return report(.savedNotInPhotos(frame: frame, why: Self.notDeveloped))   // left in `queued` until the next resume()
        }
        // The store's own RAW, which the library only reads. Had its URL not been found (nil), the photo would go in without it.
        let raw = source == .processed ? nil : file
        let asset: String
        do { asset = try await library.save(photo: heif, raw: raw, shotAt: n.shotAt) }
        catch {
            log.error("Photos did not take \(n.id, privacy: .public): \(error, privacy: .public)")
            queued.remove(n.id)
            let why = whyNotInPhotos(error)
            return why == Self.photosOff ? reportPhotosOff(frame: frame) : report(.savedNotInPhotos(frame: frame, why: why))
        }
        delivered += 1
        // If this write fails the asset is in Photos but the record does not say so: the next launch saves it again (a duplicate).
        do { try await store.setPhotosAssetID(asset, for: n.id); try await store.setPhotosRecipeDigest(FrameImages.sentDigest(n), for: n.id) }
        catch { log.error("the Photos link of \(n.id, privacy: .public) was not written: \(error, privacy: .public)") }
    }

    private func whyNotInPhotos(_ error: Error) -> String {
        switch error as? LibraryError {
        case .refused?: Self.photosOff
        case .couldNotSave?: library.access == .limited ? Self.photosOff : Self.photosFailed
        case .assetGone?, nil: Self.photosFailed
        }
    }

    private static func sentence(_ error: Error) -> String {
        switch error as? StillError {
        case .notReady?: "The camera is not ready."
        case .interrupted(let why)?, .failed(let why)?: why
        case nil: "The camera could not take the photograph."
        }
    }

    /// The capture's metadata read back from a kept file's own EXIF and TIFF tags; a tag the file lacks stays nil.
    /// Nil when the file has neither dictionary. The date is the file's, with its offset, else the record's. The film and the place are the record's.
    nonisolated static func metadata(of url: URL, for n: Negative) -> CaptureMetadata? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        guard exif != nil || tiff != nil else { return nil }
        func number(_ key: CFString) -> Double? { (exif?[key] as? NSNumber)?.doubleValue }

        var zone = TimeZone.current, date = n.shotAt
        if let offset = exif?[kCGImagePropertyExifOffsetTimeOriginal] as? String, let parsed = Self.zone(offset) { zone = parsed }
        if let text = exif?[kCGImagePropertyExifDateTimeOriginal] as? String {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian)
            f.timeZone = zone; f.dateFormat = "yyyy:MM:dd HH:mm:ss"
            date = f.date(from: text) ?? n.shotAt
        }
        let iso = (exif?[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber])?.first?.doubleValue
        var made = CaptureMetadata(shotAt: date, timeZone: zone, exposureSeconds: number(kCGImagePropertyExifExposureTime), iso: iso,
                               fNumber: number(kCGImagePropertyExifFNumber), focalLengthMM: number(kCGImagePropertyExifFocalLength),
                               lensModel: exif?[kCGImagePropertyExifLensModel] as? String,
                               make: tiff?[kCGImagePropertyTIFFMake] as? String ?? "Apple",
                               // shortcut: CaptureMetadata needs a model; a file without one gets an empty model tag.
                               model: tiff?[kCGImagePropertyTIFFModel] as? String ?? "")
        made.readTags(properties[kCGImagePropertyExifDictionary] as? [String: Any] ?? [:])
        return adding(n, to: made)
    }
    private nonisolated static func adding(_ n: Negative, to m: CaptureMetadata) -> CaptureMetadata {
        var m = m
        m.film = "\(FilmStock.stock(id: n.recipe.film.stockID).name), \(Int((min(max(n.recipe.film.strength, 0), 1) * 100).rounded()))%"; m.place = n.place
        return m
    }

    /// "+05:30" or "-08:00" as a time zone.
    private nonisolated static func zone(_ offset: String) -> TimeZone? {
        let parts = offset.dropFirst().split(separator: ":").compactMap { Int($0) }
        guard let sign = offset.first, sign == "+" || sign == "-", parts.count == 2 else { return nil }
        return TimeZone(secondsFromGMT: (sign == "-" ? -1 : 1) * (parts[0] * 3600 + parts[1] * 60))
    }
}
