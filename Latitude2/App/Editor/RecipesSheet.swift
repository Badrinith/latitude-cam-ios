import LatitudeKit
import SwiftUI
import UniformTypeIdentifiers

/// The named recipes, as the one-look board: a smoked sheet with Copy this edit and Paste as capsule keys, Mine / Shared / Built in
/// chips, the chosen kind's recipes as rows on one plate, each with a small picture of this frame in its look (a tap puts one on the frame and closes; More or a long press offers Delete; the look on the frame has the red edge
/// and check), Import as a plus key and Save this look, the lit capsule, beside it.
struct RecipesSheet: View {
    let shelf: RecipeShelf
    let model: EditorModel
    /// Renders this frame in each look, for the rows' pictures; nil (previews, tests) shows the film's swatch instead.
    var ready = false                    // the frame is open, so `preview` can draw it
    var preview: (@MainActor ([Recipe]) async -> [CGImage?])? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.closePane) private var closePane     // set when it is shown in the open Duo's right pane

    private func close() { if let closePane { closePane() } else { dismiss() } }
    @Environment(RecipeNotice.self) private var notice: RecipeNotice?   // absent in previews and tests
    @State private var importing = false
    @State private var naming = false
    @State private var name = ""
    @State private var replacing: String?
    /// A name that exists, held until the Name alert has gone, then asked about.
    @State private var pendingReplace: String?
    @State private var failure: String?
    @State private var kind: Kind?
    @State private var previews: [String: CGImage] = [:]   // by recipe id, for the kind shown

    enum Kind: CaseIterable {
        case mine, shared, builtIn
        var title: String { switch self { case .mine: "Mine"; case .shared: "Shared"; case .builtIn: "Built in" } }
        var empty: String {
            switch self {
            case .mine: "No recipes yet. Save one to use it on other frames."
            case .shared: "Recipes sent to you show here. Open a .latrecipe file, or add one with the plus key."
            case .builtIn: ""
            }
        }
    }

    /// The kind first shown: your own when you have any, then ones shared with you, else the built-in looks.
    static func firstKind(_ recipes: [NamedRecipe]) -> Kind {
        recipes.contains { !$0.isShared } ? .mine : recipes.contains(where: \.isShared) ? .shared : .builtIn
    }

    static func recipes(_ kind: Kind, from shelf: [NamedRecipe]) -> [NamedRecipe] {
        switch kind {
        case .mine: shelf.filter { !$0.isShared }
        case .shared: shelf.filter(\.isShared)
        case .builtIn: NamedRecipe.builtIn
        }
    }

    private var shown: Kind { kind ?? Self.firstKind(shelf.recipes) }
    private var listed: [NamedRecipe] { Self.recipes(shown, from: shelf.recipes) }

    static func replaceTitle(_ name: String) -> String { "Replace \u{201C}\(name)\u{201D}?" }

    /// A recipe's line under its name: its film and strength, then what else it changes.
    static func summary(_ r: Recipe) -> String {
        var parts = ["\(FilmStock.stock(id: r.film.stockID).name)", "\(Int((min(max(r.film.strength, 0), 1) * 100).rounded()))%"]
        if r.exposure != 0 { parts.append(Tool.readout(r.exposure, Tool.tools(.light)[0]) + " EV") }
        if r.film.push != 0 { parts.append("push " + Tool.readout(r.film.push, Tool.tools(.film)[1])) }
        return parts.joined(separator: ", ")
    }

    /// True when `named` is the look on the frame: putting it on keeps the frame's crop, so the crop is not compared.
    static func applied(_ named: Recipe, on recipe: Recipe) -> Bool {
        var r = named; r.crop = recipe.crop
        return r == recipe
    }

    static func caption(count n: Int, shared: Int = 0) -> String {
        n == 0 ? "Film and edits" : "\(n) \(n == 1 ? "look" : "looks"), " + (shared > 0 ? "\(shared) shared with you" : "film and edits")
    }

    var body: some View { page }

    @ViewBuilder private var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetRail(title: "Recipes", caption: Self.caption(count: shelf.recipes.count, shared: shelf.recipes.filter(\.isShared).count), close: close)
            HStack(spacing: 8) {
                CapsuleKey(title: "Copy this edit") { model.copy() }
                CapsuleKey(title: "Paste") { model.paste(); close() }.opacity(model.canPaste ? 1 : 0.38).disabled(!model.canPaste)
            }
            .padding(.horizontal, 16).padding(.top, 14)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(Kind.allCases, id: \.self) { k in
                        CapsuleKey(title: k.title, lit: k == shown) { kind = k }
                            .accessibilityAddTraits(k == shown ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
            .padding(.top, 10)
            ScrollView {
                Group {
                    if listed.isEmpty {
                        Text(shown.empty).font(.system(size: 15))
                            .foregroundStyle(ControlStyle.muted).frame(maxWidth: .infinity, alignment: .leading).padding(16)
                            .plate(.rect(cornerRadius: 22))
                    } else {
                        VStack(spacing: 0) {
                            ForEach(listed) { r in
                                if r.id != listed.first?.id { Rectangle().fill(ControlStyle.hairline).frame(height: 1).padding(.horizontal, 2) }
                                row(r)
                            }
                        }
                        .plate(.rect(cornerRadius: 22))
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
            .padding(.top, 12)
            HStack(spacing: 12) {
                RoundKey(symbol: .plus, label: "Import a recipe", hint: "Adds a .latrecipe file from Files.") { importing = true }
                CapsuleKey(title: "Save this look", lit: true, fill: true) { name = ""; naming = true }
            }
            .padding(.horizontal, 16).padding(.vertical, 16)
        }
        .foregroundStyle(ControlStyle.text)
        .animation(Motion.of(Motion.slide, reduceMotion), value: listed.map(\.id))
        .presentationDetents([.fraction(0.72), .large])
        .smokedSheet()
        .fileImporter(isPresented: $importing, allowedContentTypes: [UTType("com.latitude.cam.two.recipe") ?? .data]) { result in
            if case .success(let url) = result { notice?.alert = RecipeImport.add(url, to: shelf) }
        }
        .alert("Name This Recipe", isPresented: $naming) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
                if shelf.has(n) { pendingReplace = n } else { save(n) }
            }
        }
        .onChange(of: naming) { _, open in
            if !open, let n = pendingReplace { pendingReplace = nil; replacing = n }
        }
        // The title names the recipe as it was saved; the new one takes the name as typed.
        .alert(replacing.map { n in Self.replaceTitle(shelf.recipes.first { $0.id == n.lowercased() }?.name ?? n) } ?? "",
               isPresented: Binding(get: { replacing != nil }, set: { if !$0 { replacing = nil } })) {
            Button("Cancel", role: .cancel) {}
            Button("Replace", role: .destructive) { if let n = replacing { save(n) } }
        } message: {
            Text("A recipe with this name is already saved.")
        }
        .task(id: listed.map(\.id) + [ready ? "ready" : ""]) { await render() }
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {}
        .tint(.accent)
    }

    /// A 64 pt row: the look's swatch (its film, drawn: the sheet has no renderer of the frame), the name over its Mono summary,
    /// and More (Delete) at the trailing edge; the look on the frame is the selected plate, with its check in More's place.
    private func row(_ r: NamedRecipe) -> some View {
        let on = Self.applied(r.recipe, on: model.recipe)
        return HStack(spacing: 0) {
            Button { model.apply(r); close() } label: {
                HStack(spacing: 12) {
                    ZStack {
                        if let image = previews[r.id] { Image(decorative: image, scale: 1).resizable().scaledToFill() }
                        else { FilmSwatch(stock: FilmStock.stock(id: r.recipe.film.stockID)) }
                    }
                    .frame(width: 44, height: 44).clipShape(.rect(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(r.name).font(.body.weight(on ? .semibold : .regular)).lineLimit(1)
                        Text(Self.summary(r.recipe)).font(.footnote)
                            .foregroundStyle(ControlStyle.muted).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.leading, 14).padding(.vertical, 8)
                .frame(minHeight: 64)
                .contentShape(.rect)
            }
            .buttonStyle(PressStyle(click: .keyClick))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(r.name)
            .accessibilityValue(Self.summary(r.recipe))
            .accessibilityHint("Puts this recipe on the frame.")
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityActions { if shown != .builtIn { Button("Delete") { delete(r.name) } } }
            if on || shown == .builtIn {
                Color.clear.frame(width: 48, height: 1)     // the plate's check sits here
            } else {
                Menu {
                    Button(role: .destructive) { delete(r.name) } label: { Label { Text("Delete") } icon: { Mark.bin.image } }
                } label: {
                    CameraMark(.more, size: CameraMark.cell).foregroundStyle(ControlStyle.muted)
                        .frame(width: 48, height: 48).contentShape(.rect)
                }
                .accessibilityLabel("More for \(r.name)")
            }
        }
        .contextMenu { if shown != .builtIn { Button(role: .destructive) { delete(r.name) } label: { Label { Text("Delete") } icon: { Mark.bin.image } } } }
        .selectedPlate(on, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
    /// This frame in each listed look, as putting the look on keeps the frame's own crop, spots and brushes.
    private func render() async {
        guard ready, let preview else { return }
        let list = listed
        let images = await preview(list.map { model.look($0.recipe) })
        guard !Task.isCancelled else { return }
        previews = Dictionary(zip(list.map(\.id), images).compactMap { id, i in i.map { (id, $0) } }) { a, _ in a }
    }

    private func delete(_ n: String) {
        do { try shelf.remove(n); ControlHaptics.shared.play(.lockBump) } catch { ControlHaptics.shared.play(.refused); failure = "The recipe could not be deleted." }
    }

    private func save(_ n: String) {
        do { try shelf.save(n, model.recipe); ControlHaptics.shared.play(.shutterSnap) } catch ShelfError.noName {
            ControlHaptics.shared.play(.refused); failure = "A recipe needs a name."
        } catch {
            ControlHaptics.shared.play(.refused); failure = "The recipe could not be saved."
        }
    }
}
