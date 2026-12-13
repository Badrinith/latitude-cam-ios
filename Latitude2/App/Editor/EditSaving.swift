import Foundation
import LatitudeKit
import os

/// Where a saved edit reached: always Latitude's store; Apple Photos too, or a sentence saying why not.
enum EditSaved: Equatable { case inPhotos, inLatitudeOnly(String) }

extension Darkroom {
    nonisolated static let editPhotosOff = "Saved in Film-Prograph. Photos is off, so the photo there is unchanged."
    nonisolated static let editPhotosFailed = "Saved in Film-Prograph. The photo in Photos could not be updated."

    /// Writes the recipe to the store (the only step that throws; nothing else is touched if it fails), then starts the Photos update.
    /// The editor waits only for the store: the update runs in a task the Darkroom starts, so it finishes even if the editor closes.
    func saveEdit(_ id: UUID, recipe: Recipe) async throws -> Task<EditSaved, Never> {
        try await store.setRecipe(recipe, for: id)
        return updatePhotos(id)
    }

    /// In the queue shared with the shutter's develops, replaces the frame's photo in Apple Photos, or adds one when it has none there.
    @discardableResult func updatePhotos(_ id: UUID) -> Task<EditSaved, Never> {
        Task {
            let log = Logger(subsystem: "com.latitude.cam.two", category: "edit")
            do {
                try await photos.run { try await self.sendToPhotos(id) }
                log.info("the edit of \(id, privacy: .public) reached Photos")
                return .inPhotos
            } catch LibraryError.refused {
                log.info("the edit of \(id, privacy: .public) stays in Film-Prograph: Photos is off")
                return .inLatitudeOnly(Self.editPhotosOff)
            } catch {
                log.error("the edit of \(id, privacy: .public) did not reach Photos: \(error, privacy: .public)")
                return .inLatitudeOnly(Self.editPhotosFailed)
            }
        }
    }

    /// Gives every frame of the roll the stock's film (its id and grain; strength, fade, push and every other edit stay), then starts each
    /// frame's Photos update. A failed store write stops the run and throws; frames already written stay changed.
    /// shortcut: the update starts for unlinked frames too (the queue adds them, as a saved edit does), so a frame whose develop is
    /// under way, with the old film already read, still ends as one photo with the new film.
    /// An imported frame never saved to Photos is not sent: a film change is not a save of that frame.
    @discardableResult func changeFilm(of roll: UUID, to stock: FilmStock, forgetting: (UUID) async -> Void = { _ in }) async throws -> Int {
        _ = try await rolls.setStock(stock.id, for: roll)
        var changed = 0
        for n in await store.negatives(inRoll: roll) {
            var recipe = n.recipe
            recipe.film.stockID = stock.id; recipe.film.grain = stock.grain
            try await store.setRecipe(recipe, for: n.id)
            await forgetting(n.id)
            if n.photosAssetID != nil || n.imported == nil { updatePhotos(n.id) }
            changed += 1
        }
        return changed
    }

    /// The update's result if it comes within `limit`, else nil; the update runs on either way.
    static func result(of update: Task<EditSaved, Never>, within limit: Duration) async -> EditSaved? {
        let (first, answer) = AsyncStream.makeStream(of: EditSaved?.self)
        Task { answer.yield(await update.value) }
        Task { try? await Task.sleep(for: limit); answer.yield(nil) }
        for await r in first { answer.finish(); return r }
        return nil
    }

    /// Re-reads the negative, so a later save or a develop that ran first is seen.
    private func sendToPhotos(_ id: UUID) async throws {
        guard library.access != .refused else { throw LibraryError.refused }
        let n = try await store.negative(id)
        let source = Source.chosen(for: n)
        let file = try? await store.url(for: source.layer, of: id)
        let heif = FileManager.default.temporaryDirectory.appendingPathComponent("latitude-develop-\(UUID().uuidString).heic")
        defer { try? FileManager.default.removeItem(at: heif) }
        try await exporter.export(id, recipe: n.recipe, source: source, format: .heif10, to: heif,
                                  metadata: file.flatMap { CaptureModel.metadata(of: $0, shotAt: n.shotAt) },
                                  mattes: await matteMaker.mattes(for: n, recipe: n.recipe))
        if let asset = n.photosAssetID {
            do {
                // The version written is the recipe's own (at least 2, as its encoded bytes say).
                try await library.replace(asset, photo: heif, adjustment: try n.recipe.encoded(), version: String(n.recipe.version))
                // Unwritten, the next launch sends the same look again: one extra replace, nothing lost.
                try? await store.setPhotosRecipeDigest(FrameImages.sentDigest(n), for: id)
                return
            } catch LibraryError.assetGone {}   // deleted in Photos: added again below, and the link moves to the new photo
        }
        let added = try await library.save(photo: heif, raw: source == .processed || n.imported != nil ? nil : file, shotAt: n.shotAt)
        // The photo is in Photos either way; an unwritten link means a later save adds it again (a duplicate), as at the shutter.
        do { try await store.setPhotosAssetID(added, for: id); try await store.setPhotosRecipeDigest(FrameImages.sentDigest(n), for: id) }
        catch { Logger(subsystem: "com.latitude.cam.two", category: "edit").error("the Photos link of \(id, privacy: .public) was not written: \(error, privacy: .public)") }
    }
}
