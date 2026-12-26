import LatitudeKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// The owner's own LUTs: each table in a file of its own, their names in one list. They are films like the rest once they are here.
@MainActor @Observable final class LUTShelf {
    struct Entry: Codable, Equatable, Identifiable {
        let id: String
        var name: String
        /// Taken off the list. The table stays, for the photos made with it.
        /// shortcut: such a file, 0.3 MB at most, is never deleted; sweep the ones no photo uses if anyone ever fills their phone.
        var isAway: Bool
    }
    private let folder: URL
    private(set) var entries: [Entry] = []
    var shown: [Entry] { entries.filter { !$0.isAway } }
    private var list: URL { folder.appendingPathComponent("luts.json") }
    static let longest = 20

    init(folder: URL) {
        self.folder = folder
        if let data = try? Data(contentsOf: list) {
            if let read = try? JSONDecoder().decode([Entry].self, from: data) { entries = read }
            else { try? FileManager.default.moveItem(at: list, to: list.appendingPathExtension("damaged-\(UUID().uuidString.prefix(6))")) }
        }
        bring()
    }

    private func file(_ id: String) -> URL { folder.appendingPathComponent(id + ".lut") }
    private func bring() {
        func films(_ away: Bool) -> [FilmStock] {
            entries.filter { $0.isAway == away }.map { e in
                let from = file(e.id)
                return .own(id: e.id, name: e.name) { (try? Data(contentsOf: from)).flatMap { Cube(data: $0) } }
            }
        }
        FilmStock.bring(films(false), away: films(true))
    }
    private func keep(_ next: [Entry]) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(next).write(to: list, options: .atomic)
        entries = next
        bring()
    }

    /// Reads the file and lists it; returns what to say either way.
    func add(_ url: URL) async -> (title: String, message: String) {
        let failed = "Can't add this LUT"
        let cube: Cube
        do { cube = try await Task.detached(priority: .userInitiated) { try Self.read(url) }.value }
        catch Cube.Refusal.oneDimensional { return (failed, "It is a 1D LUT. Film-Prograph needs a 3D one.") }
        catch Cube.Refusal.tooLarge { return (failed, "It is larger than 65 steps a side.") }
        catch { return (failed, "This file isn't a .cube LUT.") }
        let id = cube.id
        if let there = shown.first(where: { $0.id == id }) { return ("Already here", "\(there.name) is with your films.") }
        var next = entries
        let entry = Entry(id: id, name: name(for: url), isAway: false)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try cube.data.write(to: file(id), options: .atomic)          // before the list that names it
            if let i = next.firstIndex(where: { $0.id == id }) { next[i] = entry } else { next.append(entry) }
            try keep(next)
        } catch { return (failed, "It couldn't be saved.") }
        return ("LUT added", "\(entry.name) is with your films.")
    }
    func remove(_ id: String) throws {
        try keep(entries.map { var e = $0; if e.id == id { e.isAway = true }; return e })
    }

    /// The file's own name, short enough for the film's edge, and unlike any film's.
    private func name(for url: URL) -> String {
        let plain = url.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        let base = plain.isEmpty ? "LUT" : String(plain.prefix(Self.longest)).trimmingCharacters(in: .whitespaces), taken = Set(FilmStock.every.map { $0.name.lowercased() })
        var name = base, n = 2
        while taken.contains(name.lowercased()) { let end = " \(n)"; name = base.prefix(Self.longest - end.count).trimmingCharacters(in: .whitespaces) + end; n += 1 }
        return name
    }
    nonisolated private static func read(_ url: URL) throws -> Cube {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        // 65 steps a side are about 8 MB of text; anything much larger is refused before it is read.
        guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 25_000_000 else { throw Cube.Refusal.tooLarge }
        return try Cube(text: try Data(contentsOf: url))
    }

    nonisolated static func isLUT(_ url: URL) -> Bool { url.pathExtension.lowercased() == "cube" }
    nonisolated static let type = UTType(filenameExtension: "cube") ?? .data
}

extension FilmStock {
    /// Every film as it is offered: the favourites first, then the rest. `kept` is there too, though it was taken off the list.
    static func offered(keeping kept: String? = nil) -> [FilmStock] {
        let liked = Set(Preferences.favouriteFilms), gone = kept.map { stock(id: $0) }
        let all = every + (gone.map { g in every.contains { $0.id == g.id } ? [] : [g] } ?? [])
        return all.filter { liked.contains($0.id) } + all.filter { !liked.contains($0.id) }
    }
}

/// Settings → LUTs: the owner's own, with the ways in and out.
struct LUTPage: View {
    let shelf: LUTShelf
    @State private var picks = false
    @State private var said: String?
    @State private var busy = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsGroup {
                ForEach(shelf.shown) { e in
                    HStack(spacing: 14) {
                        FilmSwatch(stock: FilmStock.stock(id: e.id)).frame(width: 44, height: 44).clipShape(.rect(cornerRadius: 10))
                        Text(e.name).frame(maxWidth: .infinity, alignment: .leading)
                        Button { remove(e) } label: { CameraMark(.bin, size: CameraMark.cell).frame(width: 44, height: 44).contentShape(.rect) }
                            .buttonStyle(PressStyle(click: .tick)).accessibilityLabel("Take \(e.name) off the list")
                    }
                    .padding(.vertical, 6).frame(minHeight: ControlStyle.rowHeight)
                }
                Button { picks = true } label: {
                    HStack(spacing: 12) {
                        Text(busy ? "Reading…" : "Add a LUT").font(.body.weight(.semibold))
                        Spacer(minLength: 8)
                        CameraMark(.plus, size: CameraMark.cell)
                    }
                    .padding(.vertical, 8).frame(minHeight: ControlStyle.rowHeight).contentShape(.rect)
                }
                .buttonStyle(PressStyle(click: .tick)).disabled(busy).accessibilityHint("Opens Files.")
            }
            .animation(Motion.of(Motion.slide, reduceMotion), value: shelf.shown)
            Text(said ?? "Choose .cube files made for normal pictures (Rec. 709). They join your films, for photos and video, with a strength of their own in the editor. One you take off the list stays on the photos made with it.")
                .font(.footnote).foregroundStyle(GalleryStyle.labelColour).padding(.horizontal, 16).padding(.top, 8)
        }
        .fileImporter(isPresented: $picks, allowedContentTypes: [LUTShelf.type], allowsMultipleSelection: true) { result in
            guard case .success(let files) = result, !files.isEmpty else { return }
            busy = true
            Task {
                var lines: [String] = [], added = false
                for f in files { let r = await shelf.add(f); added = added || r.title == "LUT added"; lines.append(files.count == 1 ? r.title + ". " + r.message : f.lastPathComponent + ": " + r.message) }
                busy = false; said = lines.joined(separator: "\n")
                ControlHaptics.shared.play(added ? .lockBump : .refused)
                AccessibilityNotification.Announcement(said ?? "").post()
            }
        }
    }

    private func remove(_ e: LUTShelf.Entry) {
        do { try shelf.remove(e.id); said = nil; ControlHaptics.shared.play(.lockBump) } catch { said = "It couldn't be taken off the list."; ControlHaptics.shared.play(.refused) }
    }
}
