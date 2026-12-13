import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import LatitudeKit

/// Apple's out-of-process photo picker (no library permission asked). Hands back each pick's file, copied into a fresh temporary
/// folder, with the folder so the caller can remove it after the run.
struct PhotoPicker: UIViewControllerRepresentable {
    /// Called as the picker closes, before any copying; the presenter clears its sheet flag here.
    let onFinish: () -> Void
    /// Called at once when something was picked, so the caller can mark itself busy through the copy.
    let onPicking: () -> Void
    /// The copied picks, how many could not be copied, and the temporary folder to remove after the run.
    let onPicked: ([ImportItem], Int, URL) -> Void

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
            let finish = parent.onFinish, picking = parent.onPicking
            finish()
            guard !results.isEmpty else { return }
            picking()
            let picks = results.map { Pick(provider: $0.itemProvider, assetID: $0.assetIdentifier) }
            let done = parent.onPicked
            Task { @MainActor in
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                var items: [ImportItem] = []
                if (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil {
                    for p in picks { if let i = await p.copy(into: folder) { items.append(i) } }
                }
                // A pick that could not be copied is counted, not lost; the rest still import.
                done(items, picks.count - items.count, folder)
            }
        }
    }

    /// NSItemProvider is not Sendable; it is only read by one task here.
    private struct Pick: @unchecked Sendable {
        let provider: NSItemProvider, assetID: String?

        func copy(into folder: URL) async -> ImportItem? {
            guard let type = PhotoPicker.preferredType(provider.registeredTypeIdentifiers) else { return nil }
            let created = assetID.flatMap { PHAsset.fetchAssets(withLocalIdentifiers: [$0], options: nil).firstObject?.creationDate }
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
