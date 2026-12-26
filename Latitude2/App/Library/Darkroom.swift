import Foundation
import Observation
import LatitudeKit

/// The negatives and what develops them, made once and shared by the camera and the gallery.
@MainActor @Observable final class Darkroom {
    let store: NegativeStore, rolls: RollBook, developer: Developer, exporter: Exporter, library: PhotoLibrary
    let shelf: RecipeShelf
    let luts: LUTShelf
    /// Brings photos picked from Apple Photos into the store as negatives.
    let importer: Importer
    /// Subject and Depth mattes, for the editor and every export.
    let matteMaker: MatteMaker
    /// The one recipe Copy holds, for this launch only.
    var copied: Recipe?
    /// Every write to Apple Photos, the shutter's develops and the editor's saves alike, one at a time in call order.
    let photos = OneAtATime()

    init(root: URL, library: PhotoLibrary) throws {
        let gpu = try GPU.shared()
        store = try NegativeStore(root: root)
        rolls = try RollBook(root: root)
        developer = try Developer(gpu: gpu, store: store)
        exporter = Exporter(developer: developer, gpu: gpu)
        importer = Importer(store: store, rolls: rolls, decoder: RawDecoder(gpu: gpu))
        matteMaker = MatteMaker(gpu: gpu, store: store, developer: developer)
        self.library = library
        shelf = RecipeShelf(file: root.appendingPathComponent("recipes.json"))
        luts = LUTShelf(folder: root.appendingPathComponent("LUTs", isDirectory: true))
    }
}
