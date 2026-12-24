import AVFoundation
import Photos
import UIKit
import os

enum LibraryAccess: Sendable, Equatable { case full, limited, refused, notAsked }
enum LibraryError: Error, Equatable { case refused, couldNotSave(String), assetGone }

@MainActor protocol PhotoLibrary: AnyObject {
    var access: LibraryAccess { get }
    func requestAccess() async -> LibraryAccess
    /// Adds one asset: the developed HEIF as the photo and the RAW, when given, as its alternate; into the "Film-Prograph" album.
    /// If the pair is refused, adds the two as separate assets and returns the photo's identifier.
    func save(photo: URL, raw: URL?, shotAt: Date) async throws -> String
    /// Adds a clip to the album, dated as its file is. Photos takes the file over: a copy of an hour of 4K would need its room twice.
    func save(video: URL) async throws
    /// Which of these asset identifiers are still in the library.
    func existing(_ ids: [String]) async -> Set<String>
    /// Replaces the asset's photo in place with `photo` (a HEIF), keeping `adjustment` as its edit's data.
    /// Throws `assetGone` when the asset is no longer in the library.
    func replace(_ assetID: String, photo: URL, adjustment: Data, version: String) async throws

    // Clips live in Photos alone: these read them from the album and keep an edit there, over the clip as it was filmed.
    /// The album's videos, newest first; none without access.
    func movies() async -> [Clip]
    func poster(of clip: String, longEdge: Int) async -> CGImage?
    /// The clip as it is now, its edit in it.
    func movie(_ clip: String) async throws -> AVAsset
    /// What an edit starts from: the clip as filmed with this app's last edit of it, or as another app left it.
    func original(_ clip: String) async throws -> (asset: AVAsset, edit: Data?)
    /// Puts the edited movie in the clip's place; Photos keeps what was filmed. The file is moved.
    func replace(clip: String, movie: URL, edit: Data) async throws
    /// Back to what was filmed.
    func revert(clip: String) async throws
    /// A photo or a clip. False when the person, asked by Photos, keeps it.
    func delete(_ assetID: String) async throws -> Bool
}

/// A video in the album.
struct Clip: Identifiable, Hashable, Sendable {
    let id: String, made: Date, seconds: Double, size: CGSize
    /// A saved edit changes it, so a picture of the clip is asked for again.
    var changed: Date?
}

/// Apple Photos. Files are read, never moved or deleted: the caller owns them.
@MainActor final class SystemPhotoLibrary: PhotoLibrary {
    nonisolated static let albumName = "Film-Prograph"
    nonisolated static let recipeFormat = "com.latitude.cam.two.recipe"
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

    func save(video: URL) async throws {
        try await queue.run {
            try await self.allowed()
            let album = Self.albumIdentifier(), shotAt = ClipModel.made(video)
            do {
                try await PHPhotoLibrary.shared().performChanges { @Sendable in
                    let request = PHAssetCreationRequest.forAsset(), options = PHAssetResourceCreationOptions()
                    request.creationDate = shotAt
                    options.shouldMoveFile = true
                    request.addResource(with: .video, fileURL: video, options: options)
                    Self.file([request], into: album)
                }
            } catch { throw LibraryError.couldNotSave(Self.describe(error)) }
        }
    }

    func replace(_ assetID: String, photo: URL, adjustment: Data, version: String) async throws {
        try await queue.run { try await self.edit(assetID, photo: photo, adjustment: adjustment, version: version) }
    }

    nonisolated static let clipFormat = "com.latitude.cam.two.clip"

    func movies() async -> [Clip] {
        guard access == .full || access == .limited, let id = Self.albumIdentifier(),
              let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject else { return [] }
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType = %d", PHAssetMediaType.video.rawValue)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let found = PHAsset.fetchAssets(in: album, options: options)
        return (0..<found.count).map { i in
            let a = found.object(at: i)
            return Clip(id: a.localIdentifier, made: a.creationDate ?? .distantPast, seconds: a.duration, size: CGSize(width: a.pixelWidth, height: a.pixelHeight), changed: a.modificationDate)
        }
    }

    func poster(of clip: String, longEdge: Int) async -> CGImage? {
        guard let asset = try? Self.asset(clip) else { return nil }
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat         // one answer, not a blurred one first
        options.isNetworkAccessAllowed = true
        return await withCheckedContinuation { done in
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: longEdge, height: longEdge), contentMode: .aspectFit, options: options) { @Sendable image, _ in
                done.resume(returning: image?.cgImage)
            }
        }
    }

    func movie(_ clip: String) async throws -> AVAsset {
        let asset = try Self.asset(clip), options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        return try await withCheckedThrowingContinuation { (done: CheckedContinuation<Unchecked<AVAsset>, Error>) in
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { @Sendable movie, _, info in
                if let movie { return done.resume(returning: Unchecked(value: movie)) }
                done.resume(throwing: info?[PHImageErrorKey] as? Error ?? LibraryError.couldNotSave("Photos gave no video"))
            }
        }.value
    }

    func original(_ clip: String) async throws -> (asset: AVAsset, edit: Data?) {
        let input = try await Self.editingInput(try Self.asset(clip), knows: Self.clipFormat)
        guard let movie = input.audiovisualAsset else { throw LibraryError.couldNotSave("Photos gave no video to edit") }
        return (movie, input.adjustmentData.flatMap { Self.isOurs($0) ? $0.data : nil })
    }

    func replace(clip: String, movie: URL, edit: Data) async throws {
        try await queue.run {
            try await self.allowed()
            let asset = try Self.asset(clip)
            do {
                nonisolated(unsafe) let output = PHContentEditingOutput(contentEditingInput: try await Self.editingInput(asset, knows: Self.clipFormat))
                output.adjustmentData = PHAdjustmentData(formatIdentifier: Self.clipFormat, formatVersion: ClipEdit.version, data: edit)
                try FileManager.default.moveItem(at: movie, to: try output.renderedContentURL(for: .quickTimeMovie))
                try await PHPhotoLibrary.shared().performChanges { @Sendable in PHAssetChangeRequest(for: asset).contentEditingOutput = output }
            } catch { throw LibraryError.couldNotSave(Self.describe(error)) }
        }
    }

    func revert(clip: String) async throws {
        try await queue.run {
            try await self.allowed()
            let asset = try Self.asset(clip)
            do { try await PHPhotoLibrary.shared().performChanges { @Sendable in PHAssetChangeRequest(for: asset).revertAssetContentToOriginal() } }
            catch { throw LibraryError.couldNotSave(Self.describe(error)) }
        }
    }

    func delete(_ assetID: String) async throws -> Bool {
        var asked = [try Self.asset(assetID)]
        if let raw = Self.rawsApart[assetID], let asset = try? Self.asset(raw) { asked.append(asset) }
        let assets = asked
        do { try await PHPhotoLibrary.shared().performChanges { @Sendable in PHAssetChangeRequest.deleteAssets(assets as NSArray) } }
        catch let error as PHPhotosError where error.code == .userCancelled { return false }
        Self.rawsApart[assetID] = nil
        return true
    }

    /// The RAWs Photos would not take as their photo's alternate, by the photo's identifier, so that they are deleted with it.
    static var rawsApart: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "latitude2.rawsApart") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "latitude2.rawsApart") }
    }

    private nonisolated static func asset(_ id: String) throws -> PHAsset {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { throw LibraryError.assetGone }
        return asset
    }
    private nonisolated static func isOurs(_ a: PHAdjustmentData) -> Bool { a.formatIdentifier == clipFormat && a.formatVersion == ClipEdit.version }

    private func allowed() async throws {
        var granted = access
        if granted == .notAsked { granted = await requestAccess() }
        guard granted == .full || granted == .limited else { throw LibraryError.refused }
    }

    private func edit(_ assetID: String, photo: URL, adjustment: Data, version: String) async throws {
        try await allowed()
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil).firstObject else { throw LibraryError.assetGone }
        do {
            // Not Sendable, but handed to PhotoKit's queue only after this task is done with it.
            nonisolated(unsafe) let output = PHContentEditingOutput(contentEditingInput: try await Self.editingInput(asset))
            output.adjustmentData = PHAdjustmentData(formatIdentifier: Self.recipeFormat, formatVersion: version, data: adjustment)
            try FileManager.default.copyItem(at: photo, to: try output.renderedContentURL(for: .heic))
            try await PHPhotoLibrary.shared().performChanges { @Sendable in
                PHAssetChangeRequest(for: asset).contentEditingOutput = output
            }
        } catch {
            throw LibraryError.couldNotSave(Self.describe(error))
        }
    }

    /// `knows`: an edit in this format can be taken up again, so Photos gives what is under it instead of its result.
    private nonisolated static func editingInput(_ asset: PHAsset, knows format: String? = nil) async throws -> PHContentEditingInput {
        let options = PHContentEditingInputRequestOptions()
        options.isNetworkAccessAllowed = true
        if format != nil { options.canHandleAdjustmentData = { @Sendable in isOurs($0) } }
        return try await withCheckedThrowingContinuation { (done: CheckedContinuation<Unchecked<PHContentEditingInput>, Error>) in
            asset.requestContentEditingInput(with: options) { @Sendable input, info in
                if let input { return done.resume(returning: Unchecked(value: input)) }
                let error = info[PHContentEditingInputErrorKey] as? Error
                done.resume(throwing: error ?? LibraryError.couldNotSave("Photos gave no editing input"))
            }
        }.value
    }

    private func store(photo: URL, raw: URL?, shotAt: Date) async throws -> String {
        try await allowed()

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
            let rawID = OSAllocatedUnfairLock<String?>(initialState: nil)
            do {
                try await PHPhotoLibrary.shared().performChanges { @Sendable in
                    let request = Self.add(photo, as: .photo, shotAt: shotAt), apart = Self.add(dng, as: .photo, shotAt: shotAt)
                    let placeholder = request.placeholderForCreatedAsset?.localIdentifier, rawPlaceholder = apart.placeholderForCreatedAsset?.localIdentifier
                    id.withLock { $0 = placeholder }
                    rawID.withLock { $0 = rawPlaceholder }
                    Self.file([request, apart], into: album)
                }
                if let photo = id.withLock({ $0 }) { Self.rawsApart[photo] = rawID.withLock { $0 } }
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

/// Carries a PhotoKit object across one hand-off from its callback.
private struct Unchecked<T>: @unchecked Sendable { let value: T }

#if DEBUG
/// In memory, for tests and the DEBUG synthetic feed.
@MainActor final class MemoryPhotoLibrary: PhotoLibrary {
    var access: LibraryAccess                        // settable: a test turns access on as Settings would
    private(set) var saved: [(id: String, photo: Data, raw: Data?)] = []
    private(set) var edits: [String: (photo: Data, adjustment: Data)] = [:]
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

    private(set) var clips = 0
    func save(video: URL) async throws {
        guard access == .full || access == .limited else { throw LibraryError.refused }
        if let failure = failNextSave { failNextSave = nil; throw failure }
        clips += 1
        let asset = AVURLAsset(url: video)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first, let long = try? await asset.load(.duration).seconds, let (size, turn) = try? await track.load(.naturalSize, .preferredTransform) else { return }
        let copy = URL.temporaryDirectory.appendingPathComponent("memory-\(UUID().uuidString).mov"), s = CGRect(origin: .zero, size: size).applying(turn).size
        try FileManager.default.copyItem(at: video, to: copy)
        let clip = Clip(id: UUID().uuidString, made: ClipModel.made(video), seconds: long, size: s)
        filmed.insert((clip, copy, copy, nil), at: 0)
    }

    private var filmed: [(clip: Clip, original: URL, now: URL, edit: Data?)] = []
    private func at(_ id: String) throws -> Int {
        guard let i = filmed.firstIndex(where: { $0.clip.id == id }) else { throw LibraryError.assetGone }
        return i
    }
    func movies() async -> [Clip] { access == .full || access == .limited ? filmed.map(\.clip) : [] }
    func poster(of clip: String, longEdge: Int) async -> CGImage? {
        guard let i = try? at(clip) else { return nil }
        return await ClipStrip.pictures(of: AVURLAsset(url: filmed[i].now), count: 1, longEdge: longEdge).first ?? nil
    }
    func movie(_ clip: String) async throws -> AVAsset { AVURLAsset(url: filmed[try at(clip)].now) }
    func original(_ clip: String) async throws -> (asset: AVAsset, edit: Data?) { let f = filmed[try at(clip)]; return (AVURLAsset(url: f.original), f.edit) }
    func replace(clip: String, movie: URL, edit: Data) async throws {
        if let failure = failNextSave { failNextSave = nil; throw failure }
        let i = try at(clip), kept = URL.temporaryDirectory.appendingPathComponent("memory-\(UUID().uuidString).mov")
        try FileManager.default.moveItem(at: movie, to: kept)
        filmed[i].now = kept; filmed[i].edit = edit; filmed[i].clip.changed = .now
    }
    func revert(clip: String) async throws { let i = try at(clip); filmed[i].now = filmed[i].original; filmed[i].edit = nil; filmed[i].clip.changed = .now }
    /// The next delete is answered with Don't Allow.
    var keepNextDelete = false
    func delete(_ assetID: String) async throws -> Bool {
        if keepNextDelete { keepNextDelete = false; return false }
        if saved.contains(where: { $0.id == assetID }) { forgotten.insert(assetID) } else { filmed.remove(at: try at(assetID)) }
        return true
    }

    private var forgotten: Set<String> = []
    /// Test hook: the asset is gone from Photos.
    func forgetInPhotos(_ id: String) { forgotten.insert(id) }
    func existing(_ ids: [String]) async -> Set<String> {
        Set(saved.map(\.id)).subtracting(forgotten).intersection(ids)
    }

    func replace(_ assetID: String, photo: URL, adjustment: Data, version: String) async throws {
        try await queue.run {
            if self.access == .notAsked { _ = await self.requestAccess() }
            guard self.access == .full || self.access == .limited else { throw LibraryError.refused }
            guard self.saved.contains(where: { $0.id == assetID }), !self.forgotten.contains(assetID) else { throw LibraryError.assetGone }
            do { self.edits[assetID] = (try Data(contentsOf: photo), adjustment) }
            catch { throw LibraryError.couldNotSave(error.localizedDescription) }
        }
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
