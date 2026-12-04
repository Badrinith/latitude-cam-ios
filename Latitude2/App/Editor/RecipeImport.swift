import Foundation
import LatitudeKit

/// Reads a shared .latrecipe file and picks it a free name on the shelf.
enum RecipeImport {
    /// The file name without its extension; " 2", " 3"... is added while the name is taken.
    static func name(for url: URL, taken: (String) -> Bool) -> String {
        var base = url.deletingPathExtension().lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        if base.isEmpty { base = "Recipe" }
        var name = base, n = 2
        while taken(name) { name = "\(base) \(n)"; n += 1 }
        return name
    }

    /// Nil when the file cannot be read or is not a recipe.
    static func read(_ url: URL) -> Recipe? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        // A recipe is a few kilobytes; refuse anything large before reading it.
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 1_000_000,
              let data = try? Data(contentsOf: url) else { return nil }
        return try? Recipe(data: data)
    }
}
