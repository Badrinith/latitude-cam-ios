import Foundation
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
    /// Enough for a 48 MP develop's scratch raster (about 290 MB) plus the RAW.
    nonisolated static let leastFreeSpace: Int64 = 300_000_000

    var size: StillSize {
        didSet { UserDefaults.standard.set(size == .proRAW48 ? "48" : "12", forKey: Self.sizeKey) }
    }
    private(set) var roll: Roll?
    private(set) var frame = 0
    private(set) var developing = 0
    private(set) var lastResult: CaptureResult?
    private(set) var refusal: String?
    var canShoot: Bool { refusal == nil }

    @ObservationIgnored private let camera: StillCamera
    @ObservationIgnored private let store: NegativeStore
    @ObservationIgnored private let rolls: RollBook
    @ObservationIgnored private let library: PhotoLibrary
    @ObservationIgnored private let exporter: Exporter
    @ObservationIgnored private let freeSpace: @Sendable () -> Int64
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private var queue: Task<Void, Never>?     // the last develop; each waits for the one before it
    @ObservationIgnored private var queued: Set<UUID> = []        // queued this launch, so none is queued twice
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
        refreshSpace()
        let all = await store.allNegatives()       // oldest first
        for n in all where n.photosAssetID == nil {
            let number = (all.filter { $0.rollID == n.rollID }.firstIndex { $0.id == n.id } ?? 0) + 1
            develop(n, frame: number, metadata: nil)
        }
    }

    func fire() async -> CaptureResult {
        refreshSpace()
        if let refusal { return finish(.notSaved(refusal)) }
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
            // The camera's file is removed only once the negative is durably in place; on failure it is left where it is.
            try await store.add(n, files: [still.layer: still.file], moving: true)
            frame = await store.negatives(inRoll: roll.id).count
        } catch {
            log.error("the shot could not be kept: \(error, privacy: .public)")
            return finish(.notSaved("The photograph could not be kept."))
        }
        let shot = frame
        develop(n, frame: shot, metadata: still.metadata)
        return finish(.saved(frame: shot))
    }

    private func finish(_ result: CaptureResult) -> CaptureResult {
        lastResult = result
        refreshSpace()
        return result
    }

    private func refreshSpace() {
        refusal = freeSpace() < Self.leastFreeSpace ? "Storage is full." : nil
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
        let previous = queue
        queue = Task {
            await previous?.value
            await self.developNow(n, frame: frame, metadata: metadata)
            self.developing -= 1
        }
    }

    /// A develop failure leaves the shot without a Photos asset, so the next launch queues it again; a library failure sets `lastResult`.
    private func developNow(_ n: Negative, frame: Int, metadata: CaptureMetadata?) async {
        let source: Source = n.layers.contains(.sensorRAW) ? .sensorRAW : n.layers.contains(.proRAW) ? .proRAW : .processed
        let heif = FileManager.default.temporaryDirectory.appendingPathComponent("latitude-develop-\(UUID().uuidString).heic")
        defer { try? FileManager.default.removeItem(at: heif) }
        do {
            try await exporter.export(n.id, recipe: n.recipe, source: source, format: .heif10, to: heif, metadata: metadata)
        } catch {
            return log.error("develop failed for \(n.id, privacy: .public): \(error, privacy: .public)")
        }
        // The store's own RAW: the library only reads it.
        let raw: URL? = switch source {
        case .sensorRAW: try? await store.url(for: .sensorRAW, of: n.id)
        case .proRAW: try? await store.url(for: .proRAW, of: n.id)
        case .processed: nil
        }
        let asset: String
        do { asset = try await library.save(photo: heif, raw: raw, shotAt: n.shotAt) }
        catch {
            log.error("Photos did not take \(n.id, privacy: .public): \(error, privacy: .public)")
            return lastResult = .savedNotInPhotos(frame: frame, why: whyNotInPhotos(error))
        }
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
}
