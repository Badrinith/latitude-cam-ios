import Foundation
import Observation
import LatitudeKit

struct NamedRecipe: Codable, Equatable, Identifiable {
    var name: String
    var recipe: Recipe
    var id: String { name.lowercased() }
}

enum ShelfError: Error { case noName, cannotWrite }

/// The owner's named recipes, one JSON array on disk.
@MainActor @Observable final class RecipeShelf {
    private let file: URL
    private(set) var recipes: [NamedRecipe] = []

    /// True when the file exists but could not be read or moved aside; nothing is written then.
    private var unwritable = false

    init(file: URL) {
        self.file = file
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        guard let data = try? Data(contentsOf: file) else { unwritable = true; return }
        if let list = try? JSONDecoder().decode([NamedRecipe].self, from: data) { recipes = list; return }
        // Unreadable content: keep it for the owner, under a name no earlier copy has.
        let aside = file.appendingPathExtension("damaged-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(6))")
        do { try FileManager.default.moveItem(at: file, to: aside) } catch { unwritable = true }
    }

    func has(_ name: String) -> Bool { recipes.contains { $0.id == name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() } }

    func save(_ name: String, _ recipe: Recipe) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw ShelfError.noName }
        let entry = NamedRecipe(name: name, recipe: recipe)
        var next = recipes
        if let i = next.firstIndex(where: { $0.id == entry.id }) { next[i] = entry } else { next.append(entry) }
        try write(next)
    }

    func remove(_ name: String) throws {
        let id = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        try write(recipes.filter { $0.id != id })
    }

    private func write(_ list: [NamedRecipe]) throws {
        if unwritable { throw ShelfError.cannotWrite }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(list).write(to: file, options: .atomic)
        } catch { throw ShelfError.cannotWrite }
        recipes = list
    }
}
