import Foundation
import ImageIO
import LatitudeKit
import Observation
import os

/// What the pill says after a firing. The reasons are plain sentences.
enum CaptureResult: Equatable { case saved(frame: Int), savedNotInPhotos(frame: Int, why: String), notSaved(String) }

/// Runs each shot: check space, shoot, keep the negative in the store, count the frame; then, in the background and one at a time
/// in shot order, develop a HEIF and save it to Photos. The negative is in the store before anything else happens to it.
@MainActor @Observable final class CaptureModel {
    nonisolated static let sizeKey = "latitude2.size"
    nonisolated static let firstStock = "neutral-200"
    /// Enough for a 48 MP develop's scratch raster (about 290 MB) and its output, plus the RAW: about 365 MB.
    nonisolated static let leastFreeSpace: Int64 = 400_000_000

    var size: StillSize {
        didSet { UserDefaults.standard.set(size == .proRAW48 ? "48" : "12", forKey: Self.sizeKey) }
    }
    private(set) var roll: Roll?
    private(set) var frame = 0
    private(set) var developing = 0
    /// Every new result is passed to `onResult`, including one from a background save to Photos.
    private(set) var lastResult: CaptureResult? {
        didSet { if let lastResult { onResult?(lastResult) } }
    }
    private(set) var refusal: String?
    var canShoot: Bool { refusal == nil }

    @ObservationIgnored var onResult: (@MainActor (CaptureResult) -> Void)?
    /// Test hook: the next develop fails, once, as one refused by iOS in the background would.
    @ObservationIgnored var failNextDevelop = false

    @ObservationIgnored private let camera: StillCamera
    @ObservationIgnored private let store: NegativeStore
    @ObservationIgnored private let rolls: RollBook
    @ObservationIgnored private let library: PhotoLibrary
    @ObservationIgnored private let exporter: Exporter
    @ObservationIgnored private let freeSpace: @Sendable () -> Int64
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private var pending: [(Negative, Int, CaptureMetadata?)] = []   // shots waiting to develop, in shot order
    @ObservationIgnored private var worker: Task<Void, Never>?
    /// Queued or finished this launch, so none is queued twice. A failed develop is taken out, so `resume()` can queue it again.
    @ObservationIgnored private var queued: Set<UUID> = []
    @ObservationIgnored private let log = Logger(subsystem: "com.latitude.cam.two", category: "capture")

    init(camera: StillCamera, store: NegativeStore, rolls: RollBook, library: PhotoLibrary, exporter: Exporter,
         freeSpace: @escaping @Sendable () -> Int64, now: @escaping @Sendable () -> Date = Date.init) {
        self.camera = camera; self.store = store; self.rolls = rolls; self.library = library; self.exporter = exporter
        self.freeSpace = freeSpace; self.now = now
        size = UserDefaults.standard.string(forKey: Self.sizeKey) == "48" ? .proRAW48 : .sensor12
    }

    /// At launch: finish interrupted adds, find the current roll and its count, and queue every shot not yet in Photos again.
    func start() async {
        do { _ = try await store.sweep() } catch { log.error("store sweep failed: \(error, privacy: .public)") }
        if let roll = try? await currentRoll() { frame = await store.negatives(inRoll: roll.id).count }
        checkSpace()
        await resume()
    }

    /// Queues again every shot not in Photos that is not queued already: one try per call, never a loop.
    func resume() async {
        let all = await store.allNegatives()       // oldest first
        for n in all where n.photosAssetID == nil && !queued.contains(n.id) {
            let number = (all.filter { $0.rollID == n.rollID }.firstIndex { $0.id == n.id } ?? 0) + 1
            develop(n, frame: number, metadata: nil)
        }
    }

    /// Reads the free space again; returns the refusal, if any. Writes only on a change, so it is safe to call while a view reads it.
    @discardableResult func checkSpace() -> String? {
        let new: String? = freeSpace() < Self.leastFreeSpace ? "Storage is full." : nil
        if new != refusal { refusal = new }
        return new
    }

    func fire() async -> CaptureResult {
        if let refusal = checkSpace() { return finish(.notSaved(refusal)) }
        let still: CapturedStill
        do { still = try await camera.capture(size) }
        catch { return finish(.notSaved(Self.sentence(error))) }

        let n: Negative
        do {
            let roll = try await currentRoll()
            var recipe = Recipe.neutral
            recipe.film.stockID = roll.stockID
            n = Negative(id: UUID(), rollID: roll.id, shotAt: still.metadata.shotAt, recipe: recipe, layers: [still.layer],
                         processed: still.layer == .processed, photosAssetID: nil)
            try await store.add(n, files: [still.layer: still.file], moving: true)
        } catch {
            // The camera's temporary file is left where it is: it may be the only copy of the shot.
            log.error("the shot could not be kept: \(error, privacy: .public)")
            return finish(.notSaved("The photograph could not be kept."))
        }
        frame += 1                                 // fires are serial: the camera takes one still at a time
        let shot = frame
        develop(n, frame: shot, metadata: still.metadata)
        return finish(.saved(frame: shot))
    }

    private func finish(_ result: CaptureResult) -> CaptureResult {
        lastResult = result
        checkSpace()
        return result
    }

    private func currentRoll() async throws -> Roll {
        if let roll { return roll }
        let current = try await rolls.current(startingWith: Self.firstStock, at: now())
        roll = current
        return current
    }

    /// Queues one shot behind the others. Never waited on by `fire()`.
    private func develop(_ n: Negative, frame: Int, metadata: CaptureMetadata?) {
        guard queued.insert(n.id).inserted else { return }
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

    /// A develop failure takes the shot off the queue's list, so `resume()` or the next launch tries it again;
    /// a library failure sets `lastResult` and is not tried again this launch.
    private func developNow(_ n: Negative, frame: Int, metadata: CaptureMetadata?) async {
        let source: Source = n.layers.contains(.sensorRAW) ? .sensorRAW : n.layers.contains(.proRAW) ? .proRAW : .processed
        let layer: Layer = switch source { case .sensorRAW: .sensorRAW; case .proRAW: .proRAW; case .processed: .processed }
        // Nil if the file cannot be found or read; the export below then fails and is logged.
        let file = try? await store.url(for: layer, of: n.id)
        let metadata = metadata ?? file.flatMap { Self.metadata(of: $0, shotAt: n.shotAt) }
        let heif = FileManager.default.temporaryDirectory.appendingPathComponent("latitude-develop-\(UUID().uuidString).heic")
        defer { try? FileManager.default.removeItem(at: heif) }
        do {
            if failNextDevelop { failNextDevelop = false; throw ExportError.couldNotWrite }
            try await exporter.export(n.id, recipe: n.recipe, source: source, format: .heif10, to: heif, metadata: metadata)
        } catch {
            queued.remove(n.id)
            return log.error("develop failed for \(n.id, privacy: .public): \(error, privacy: .public)")
        }
        // The store's own RAW, which the library only reads. Had its URL not been found (nil), the photo would go in without it.
        let raw = source == .processed ? nil : file
        let asset: String
        do { asset = try await library.save(photo: heif, raw: raw, shotAt: n.shotAt) }
        catch {
            log.error("Photos did not take \(n.id, privacy: .public): \(error, privacy: .public)")
            return lastResult = .savedNotInPhotos(frame: frame, why: whyNotInPhotos(error))
        }
        // If this write fails the asset is in Photos but the record does not say so: the next launch saves it again (a duplicate).
        do { try await store.setPhotosAssetID(asset, for: n.id) }
        catch { log.error("the Photos link of \(n.id, privacy: .public) was not written: \(error, privacy: .public)") }
    }

    private func whyNotInPhotos(_ error: Error) -> String {
        switch error as? LibraryError {
        case .refused?: "Photos access is off."
        case .couldNotSave?: library.access == .limited ? "Photos access is off." : "Photos could not take the photograph."
        case nil: "Photos could not take the photograph."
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
    /// Nil when the file has neither dictionary. The date is the file's, with its offset, else `shotAt`.
    nonisolated static func metadata(of url: URL, shotAt: Date) -> CaptureMetadata? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        guard exif != nil || tiff != nil else { return nil }
        func number(_ key: CFString) -> Double? { (exif?[key] as? NSNumber)?.doubleValue }

        var zone = TimeZone.current, date = shotAt
        if let offset = exif?[kCGImagePropertyExifOffsetTimeOriginal] as? String, let parsed = Self.zone(offset) { zone = parsed }
        if let text = exif?[kCGImagePropertyExifDateTimeOriginal] as? String {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian)
            f.timeZone = zone; f.dateFormat = "yyyy:MM:dd HH:mm:ss"
            date = f.date(from: text) ?? shotAt
        }
        let iso = (exif?[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber])?.first?.doubleValue
        return CaptureMetadata(shotAt: date, timeZone: zone, exposureSeconds: number(kCGImagePropertyExifExposureTime), iso: iso,
                               fNumber: number(kCGImagePropertyExifFNumber), focalLengthMM: number(kCGImagePropertyExifFocalLength),
                               lensModel: exif?[kCGImagePropertyExifLensModel] as? String,
                               make: tiff?[kCGImagePropertyTIFFMake] as? String ?? "Apple",
                               // shortcut: CaptureMetadata needs a model; a file without one gets an empty model tag.
                               model: tiff?[kCGImagePropertyTIFFModel] as? String ?? "")
    }

    /// "+05:30" or "-08:00" as a time zone.
    private nonisolated static func zone(_ offset: String) -> TimeZone? {
        let parts = offset.dropFirst().split(separator: ":").compactMap { Int($0) }
        guard let sign = offset.first, sign == "+" || sign == "-", parts.count == 2 else { return nil }
        return TimeZone(secondsFromGMT: (sign == "-" ? -1 : 1) * (parts[0] * 3600 + parts[1] * 60))
    }
}
