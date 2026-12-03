import Foundation
import Photos
import os

enum LibraryAccess: Sendable, Equatable { case full, limited, refused, notAsked }
enum LibraryError: Error, Equatable { case refused, couldNotSave(String) }

@MainActor protocol PhotoLibrary: AnyObject {
    var access: LibraryAccess { get }
    func requestAccess() async -> LibraryAccess
    /// Adds one asset: the developed HEIF as the photo and the RAW, when given, as its alternate; into the "Latitude" album.
    /// If the pair is refused, adds the two as separate assets and returns the photo's identifier.
    func save(photo: URL, raw: URL?, shotAt: Date) async throws -> String
    /// Which of these asset identifiers are still in the library.
    func existing(_ ids: [String]) async -> Set<String>
}

/// Apple Photos. Files are read, never moved or deleted: the caller owns them.
@MainActor final class SystemPhotoLibrary: PhotoLibrary {
    nonisolated static let albumName = "Latitude"
    private let queue = OneAtATime()

    init() {}

    // .readWrite rather than .addOnly: the library is where the app reads its photographs back from.
    var access: LibraryAccess { Self.access(PHPhotoLibrary.authorizationStatus(for: .readWrite)) }

    func requestAccess() async -> LibraryAccess {
        Self.access(await PHPhotoLibrary.requestAuthorization(for: .readWrite))
    }

    /// One fetch for all ids. Without read access nothing can be checked, so every id is taken as still there.
    func existing(_ ids: [String]) async -> Set<String> {
        guard !ids.isEmpty, access == .full || access == .limited else { return Set(ids) }
        let found = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        return Set((0..<found.count).map { found.object(at: $0).localIdentifier })
    }

    /// One save at a time: two overlapping saves would each find no album and create one.
    func save(photo: URL, raw: URL?, shotAt: Date) async throws -> String {
        try await queue.run { try await self.store(photo: photo, raw: raw, shotAt: shotAt) }
    }

    private func store(photo: URL, raw: URL?, shotAt: Date) async throws -> String {
        var granted = access
        if granted == .notAsked { granted = await requestAccess() }
        guard granted == .full || granted == .limited else { throw LibraryError.refused }

        // Photos wants RAW on disk under a .dng extension; added as data with a UTI it refused
        // the change with PHPhotosErrorDomain 3300. A copy under that name is ours to remove.
        var temporary: URL?
        if let raw, raw.pathExtension.lowercased() != "dng" {
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent("latitude-\(UUID().uuidString).dng")
            do { try FileManager.default.copyItem(at: raw, to: copy) } catch { throw LibraryError.couldNotSave(Self.describe(error)) }
            temporary = copy
        }
        let dng = temporary ?? raw
        defer { if let temporary { try? FileManager.default.removeItem(at: temporary) } }

        let album = Self.albumIdentifier()
        let id = OSAllocatedUnfairLock<String?>(initialState: nil)
        // The change blocks are @Sendable: PhotoKit runs them on its own queue, and a block that
        // inherited this class's main-actor isolation would trap on Swift 6's executor check.
        do {
            try await PHPhotoLibrary.shared().performChanges { @Sendable in
                let request = Self.add(photo, as: .photo, shotAt: shotAt)
                if let dng { request.addResource(with: .alternatePhoto, fileURL: dng, options: Self.keepFile()) }
                let placeholder = request.placeholderForCreatedAsset?.localIdentifier
                id.withLock { $0 = placeholder }
                Self.file([request], into: album)
            }
        } catch let pairError {
            guard let dng else { throw LibraryError.couldNotSave(Self.describe(pairError)) }
            // Photos refuses an alternate whose frame differs from the photo's (a cropped aspect).
            // Two entries in the roll are better than a lost shot.
            do {
                try await PHPhotoLibrary.shared().performChanges { @Sendable in
                    let request = Self.add(photo, as: .photo, shotAt: shotAt)
                    let placeholder = request.placeholderForCreatedAsset?.localIdentifier
                    id.withLock { $0 = placeholder }
                    Self.file([request, Self.add(dng, as: .photo, shotAt: shotAt)], into: album)
                }
            } catch {
                throw LibraryError.couldNotSave("\(Self.describe(pairError)); apart: \(Self.describe(error))")
            }
        }
        guard let identifier = id.withLock({ $0 }) else { throw LibraryError.couldNotSave("Photos returned no identifier; the photo may have been added") }
        return identifier
    }

    private nonisolated static func access(_ status: PHAuthorizationStatus) -> LibraryAccess {
        switch status {
        case .authorized: .full
        case .limited: .limited
        case .notDetermined: .notAsked
        case .denied, .restricted: .refused
        @unknown default: .refused
        }
    }

    private nonisolated static func keepFile() -> PHAssetResourceCreationOptions {
        let options = PHAssetResourceCreationOptions()
        options.shouldMoveFile = false
        return options
    }

    private nonisolated static func add(_ file: URL, as type: PHAssetResourceType, shotAt: Date) -> PHAssetCreationRequest {
        let request = PHAssetCreationRequest.forAsset()
        request.creationDate = shotAt
        request.addResource(with: type, fileURL: file, options: keepFile())
        return request
    }

    private nonisolated static func albumIdentifier() -> String? {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "title = %@", albumName)
        return PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: options)
            .firstObject?.localIdentifier
    }

    /// Files the new assets in the album, creating it in this same change if it is not there,
    /// so a photograph is never in the library but outside the roll.
    private nonisolated static func file(_ requests: [PHAssetCreationRequest], into album: String?) {
        let placeholders = requests.compactMap(\.placeholderForCreatedAsset)
        let change = album
            .flatMap { PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [$0], options: nil).firstObject }
            .flatMap { PHAssetCollectionChangeRequest(for: $0) }
            ?? PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: albumName)
        change.addAssets(placeholders as NSArray)
    }

    /// Carries the domain and code through; "could not save" alone gave nothing to work from.
    private nonisolated static func describe(_ error: Error) -> String {
        let error = error as NSError
        return "Photos \(error.domain) \(error.code): \(error.localizedDescription)"
    }
}

#if DEBUG
/// In memory, for tests and the DEBUG synthetic feed.
@MainActor final class MemoryPhotoLibrary: PhotoLibrary {
    var access: LibraryAccess                        // settable: a test turns access on as Settings would
    private(set) var saved: [(id: String, photo: Data, raw: Data?)] = []
    var failNextSave: LibraryError?
    /// Holds the next save this long before it reads its files, to test that saves run one at a time.
    var holdNextSave: Duration?
    private let queue = OneAtATime()

    init(access: LibraryAccess = .full) { self.access = access }

    func requestAccess() async -> LibraryAccess {
        if access == .notAsked { access = .full }
        return access
    }

    func save(photo: URL, raw: URL?, shotAt: Date) async throws -> String {
        try await queue.run { try await self.store(photo: photo, raw: raw, shotAt: shotAt) }
    }

    private var forgotten: Set<String> = []
    /// Test hook: the asset is gone from Photos.
    func forgetInPhotos(_ id: String) { forgotten.insert(id) }
    func existing(_ ids: [String]) async -> Set<String> {
        Set(saved.map(\.id)).subtracting(forgotten).intersection(ids)
    }

    private func store(photo: URL, raw: URL?, shotAt: Date) async throws -> String {
        if access == .notAsked { _ = await requestAccess() }
        guard access == .full || access == .limited else { throw LibraryError.refused }
        if let failure = failNextSave { failNextSave = nil; throw failure }
        if let hold = holdNextSave { holdNextSave = nil; try? await Task.sleep(for: hold) }
        do {
            let id = UUID().uuidString
            saved.append((id, try Data(contentsOf: photo), try raw.map { try Data(contentsOf: $0) }))
            return id
        } catch {
            throw LibraryError.couldNotSave(error.localizedDescription)
        }
    }
}
#endif
