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

    /// Reads the file and saves it on the shelf under a free name; returns the notice to show either way.
    @MainActor static func add(_ url: URL, to shelf: RecipeShelf) -> (title: String, message: String) {
        guard let recipe = read(url) else { return ("Can't open this recipe", "This file isn't a Film-Prograph recipe.") }
        let name = name(for: url, taken: shelf.has)
        do { try shelf.save(name, recipe, shared: true); return ("Recipe added", "\(name) is in your recipes.") }
        catch { return ("Can't open this recipe", "It couldn't be saved to your recipes.") }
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

    /// True when the file lies inside `<documents>/Inbox`, where iOS puts a copy of each file opened in the app.
    static func isInInbox(_ url: URL, documents: URL = .documentsDirectory) -> Bool {
        let inbox = documents.appendingPathComponent("Inbox", isDirectory: true).resolvingSymlinksInPath().standardizedFileURL.path
        return url.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(inbox + "/")
    }

    /// Removes the inbox copy once read; a file anywhere else is never touched.
    static func discardCopy(_ url: URL, documents: URL = .documentsDirectory) {
        if isInInbox(url, documents: documents) { try? FileManager.default.removeItem(at: url) }
    }
}
