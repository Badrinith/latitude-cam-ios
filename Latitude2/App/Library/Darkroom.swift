import Foundation
import Observation
import LatitudeKit

/// The negatives and what develops them, made once and shared by the camera and the gallery.
@MainActor @Observable final class Darkroom {
    let store: NegativeStore, rolls: RollBook, developer: Developer, exporter: Exporter, library: PhotoLibrary
    let shelf: RecipeShelf
    /// The one recipe Copy holds, for this launch only.
    var copied: Recipe?

    init(root: URL, library: PhotoLibrary) throws {
        let gpu = try GPU.shared()
        store = try NegativeStore(root: root)
        rolls = try RollBook(root: root)
        developer = try Developer(gpu: gpu, store: store)
        exporter = Exporter(developer: developer, gpu: gpu)
        self.library = library
        shelf = RecipeShelf(file: root.appendingPathComponent("recipes.json"))
    }
}
