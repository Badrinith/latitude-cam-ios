import LatitudeKit
import SwiftUI
import UniformTypeIdentifiers

/// The named recipes, as the one-look board: a smoked sheet with Copy this edit and Paste as capsule keys, the recipes as rows on
/// one plate (a tap puts one on the frame and closes; More or a long press offers Delete; the look on the frame has the amber edge
/// and check), Import as a plus key and Save this look, the lit capsule, beside it.
struct RecipesSheet: View {
    let shelf: RecipeShelf
    let model: EditorModel
    @Environment(\.dismiss) private var dismiss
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

    static func replaceTitle(_ name: String) -> String { "Replace \u{201C}\(name)\u{201D}?" }

    /// A recipe's line under its name: its film and strength, then what else it changes.
    static func summary(_ r: Recipe) -> String {
        var parts = ["\(FilmStock.stock(id: r.film.stockID).name)", "\(Int((min(max(r.film.strength, 0), 1) * 100).rounded()))%"]
        if r.exposure != 0 { parts.append(Tool.readout(r.exposure, Tool.tools(.light)[0]) + " EV") }
        if r.film.push != 0 { parts.append("push " + Tool.readout(r.film.push, Tool.tools(.film)[4])) }
        return parts.joined(separator: " · ")
    }

    /// True when `named` is the look on the frame: putting it on keeps the frame's crop, so the crop is not compared.
    static func applied(_ named: Recipe, on recipe: Recipe) -> Bool {
        var r = named; r.crop = recipe.crop
        return r == recipe
    }

    static func caption(count n: Int) -> String { "\(n) \(n == 1 ? "look" : "looks") · every edit and the film, as one value" }

    var body: some View { page }

    @ViewBuilder private var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetRail(title: "Recipes", caption: Self.caption(count: shelf.recipes.count), close: close)
            HStack(spacing: 8) {
                CapsuleKey(title: "Copy this edit") { model.copy() }
                CapsuleKey(title: "Paste") { model.paste(); close() }.opacity(model.canPaste ? 1 : 0.38).disabled(!model.canPaste)
            }
            .padding(.horizontal, 16).padding(.top, 14)
            ScrollView {
                Group {
                    if shelf.recipes.isEmpty {
                        Text("No recipes yet. Save one to use it on other frames.").font(.system(size: 15))
                            .foregroundStyle(ControlStyle.muted).frame(maxWidth: .infinity, alignment: .leading).padding(16)
                            .plate(.rect(cornerRadius: 22))
                    } else {
                        VStack(spacing: 0) {
                            ForEach(shelf.recipes) { r in
                                if r.id != shelf.recipes.first?.id { Rectangle().fill(ControlStyle.hairline).frame(height: 1).padding(.horizontal, 2) }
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
                RoundKey(symbol: "plus", label: "Import a recipe", hint: "Adds a .latrecipe file from Files.") { importing = true }
                CapsuleKey(title: "Save this look", lit: true, fill: true) { name = ""; naming = true }
            }
            .padding(.horizontal, 16).padding(.vertical, 16)
        }
        .foregroundStyle(ControlStyle.text)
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
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {}
        .tint(.amber)
    }

    /// A 64 pt row: the look's swatch (its film, drawn: the sheet has no renderer of the frame), the name over its Mono summary,
    /// and More (Delete) at the trailing edge; the look on the frame is the selected plate, with its check in More's place.
    private func row(_ r: NamedRecipe) -> some View {
        let on = Self.applied(r.recipe, on: model.recipe)
        return HStack(spacing: 0) {
            Button { model.apply(r); close() } label: {
                HStack(spacing: 12) {
                    FilmSwatch(stock: FilmStock.stock(id: r.recipe.film.stockID)).frame(width: 40, height: 40).clipShape(.rect(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(r.name).font(.body.weight(on ? .semibold : .regular)).lineLimit(1)
                        Text(Self.summary(r.recipe).uppercased()).font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(0.5)
                            .foregroundStyle(ControlStyle.muted).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.leading, 14).padding(.vertical, 8)
                .frame(minHeight: 64)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(r.name)
            .accessibilityValue(Self.summary(r.recipe))
            .accessibilityHint("Puts this recipe on the frame.")
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityAction(named: "Delete") { delete(r.name) }
            if on {
                Color.clear.frame(width: 48, height: 1)     // the plate's check sits here
            } else {
                Menu {
                    Button("Delete", systemImage: "trash", role: .destructive) { delete(r.name) }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 15, weight: .bold)).foregroundStyle(ControlStyle.muted)
                        .frame(width: 48, height: 48).contentShape(.rect)
                }
                .accessibilityLabel("More for \(r.name)")
            }
        }
        .contextMenu { Button("Delete", systemImage: "trash", role: .destructive) { delete(r.name) } }
        .selectedPlate(on, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
    private func delete(_ n: String) {
        do { try shelf.remove(n) } catch { failure = "The recipe could not be deleted." }
    }

    private func save(_ n: String) {
        do { try shelf.save(n, model.recipe) } catch ShelfError.noName {
            failure = "A recipe needs a name."
        } catch {
            failure = "The recipe could not be saved."
        }
    }
}
