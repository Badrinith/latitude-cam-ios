import Foundation
import LatitudeKit
import os

/// Where a saved edit reached: always Latitude's store; Apple Photos too, or a sentence saying why not.
enum EditSaved: Equatable { case inPhotos, inLatitudeOnly(String) }

extension Darkroom {
    nonisolated static let editPhotosOff = "Saved in Latitude. Photos is off, so the photo there is unchanged."
    nonisolated static let editPhotosFailed = "Saved in Latitude. The photo in Photos could not be updated."

    /// Writes the recipe to the store (the only step that throws; nothing else is touched if it fails), then, in the queue shared
    /// with the shutter's develops, replaces the frame's photo in Apple Photos, or adds one when the frame has none there.
    func saveEdit(_ id: UUID, recipe: Recipe) async throws -> EditSaved {
        try await store.setRecipe(recipe, for: id)
        do {
            try await photos.run { try await self.sendToPhotos(id) }
            return .inPhotos
        } catch LibraryError.refused {
            return .inLatitudeOnly(Self.editPhotosOff)
        } catch {
            Logger(subsystem: "com.latitude.cam.two", category: "edit").error("the edit of \(id, privacy: .public) did not reach Photos: \(error, privacy: .public)")
            return .inLatitudeOnly(Self.editPhotosFailed)
        }
    }

    /// Re-reads the negative, so a later save or a develop that ran first is seen.
    private func sendToPhotos(_ id: UUID) async throws {
        guard library.access != .refused else { throw LibraryError.refused }
        let n = try await store.negative(id)
        let source = Source.best(for: n)
        let file = try? await store.url(for: source.layer, of: id)
        let heif = FileManager.default.temporaryDirectory.appendingPathComponent("latitude-develop-\(UUID().uuidString).heic")
        defer { try? FileManager.default.removeItem(at: heif) }
        try await exporter.export(id, recipe: n.recipe, source: source, format: .heif10, to: heif,
                                  metadata: file.flatMap { CaptureModel.metadata(of: $0, shotAt: n.shotAt) })
        if let asset = n.photosAssetID {
            do {
                // The version written is the recipe's own (at least 2, as its encoded bytes say).
                return try await library.replace(asset, photo: heif, adjustment: try n.recipe.encoded(), version: String(n.recipe.version))
            } catch LibraryError.assetGone {}   // deleted in Photos: added again below, and the link moves to the new photo
        }
        let added = try await library.save(photo: heif, raw: source == .processed ? nil : file, shotAt: n.shotAt)
        // The photo is in Photos either way; an unwritten link means a later save adds it again (a duplicate), as at the shutter.
        do { try await store.setPhotosAssetID(added, for: id) }
        catch { Logger(subsystem: "com.latitude.cam.two", category: "edit").error("the Photos link of \(id, privacy: .public) was not written: \(error, privacy: .public)") }
    }
}
