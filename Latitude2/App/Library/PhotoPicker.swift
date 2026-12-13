import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import LatitudeKit

/// Apple's out-of-process photo picker (no library permission asked). Hands back, as soon as it closes, one fetch per pick that
/// copies that pick's file into a fresh temporary folder, so each file can be imported as soon as it is copied.
struct PhotoPicker: UIViewControllerRepresentable {
    /// Called as the picker closes, before any copying; the presenter clears its sheet flag here.
    let onFinish: () -> Void
    /// Called at once when something was picked: a fetch per pick, and the temporary folder to remove after the run.
    let onPicked: ([ImportModel.Fetch], URL) -> Void

    /// Of a photo's registered types, a RAW wins (so a RAW+JPEG pair imports its RAW), else the first image type.
    nonisolated static func preferredType(_ ids: [String]) -> String? {
        let types = ids.compactMap { id in UTType(id).map { (id, $0) } }
        return (types.first { $0.1.conforms(to: .rawImage) } ?? types.first { $0.1.conforms(to: .image) })?.0
    }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.filter = .images
        config.selectionLimit = 0
        config.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ vc: PHPickerViewController, context: Context) { context.coordinator.parent = self }
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        var parent: PhotoPicker
        init(_ parent: PhotoPicker) { self.parent = parent }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            let finish = parent.onFinish, picked = parent.onPicked
            finish()
            guard !results.isEmpty else { return }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let made = (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil
            // A pick that cannot be copied fetches nil and is counted as unreadable; the rest still import.
            picked(results.map { r in
                let pick = Pick(provider: r.itemProvider, assetID: r.assetIdentifier)
                return { guard made else { return nil }; return await pick.copy(into: folder) }
            }, folder)
        }
    }

    /// NSItemProvider is not Sendable; it is only read by one task here.
    private struct Pick: @unchecked Sendable {
        let provider: NSItemProvider, assetID: String?

        func copy(into folder: URL) async -> ImportItem? {
            guard let type = PhotoPicker.preferredType(provider.registeredTypeIdentifiers) else { return nil }
            // Fetching an asset without library access would ask for it; import must not, so without access the date comes from the file.
            let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            let created = status == .authorized || status == .limited
                ? assetID.flatMap { PHAsset.fetchAssets(withLocalIdentifiers: [$0], options: nil).firstObject?.creationDate } : nil
            let provider = provider
            return await withCheckedContinuation { cont in
                provider.loadFileRepresentation(forTypeIdentifier: type) { url, _ in
                    guard let url else { return cont.resume(returning: nil) }
                    // The system deletes `url` when this returns, so the copy happens here.
                    let ext = url.pathExtension.isEmpty ? (UTType(type)?.preferredFilenameExtension ?? "") : url.pathExtension
                    let to = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
                    guard (try? FileManager.default.copyItem(at: url, to: to)) != nil else { return cont.resume(returning: nil) }
                    cont.resume(returning: ImportItem(file: to, assetID: assetID, created: created))
                }
            }
        }
    }
}
