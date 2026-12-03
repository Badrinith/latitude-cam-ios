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

    init(file: URL) {
        self.file = file
        guard let data = try? Data(contentsOf: file) else { return }
        if let list = try? JSONDecoder().decode([NamedRecipe].self, from: data) { recipes = list; return }
        // Unreadable: keep it for the owner instead of overwriting it.
        let aside = file.appendingPathExtension("damaged")
        try? FileManager.default.removeItem(at: aside)
        try? FileManager.default.moveItem(at: file, to: aside)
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
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(list).write(to: file, options: .atomic)
        } catch { throw ShelfError.cannotWrite }
        recipes = list
    }
}
