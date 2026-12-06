import LatitudeKit
import SwiftUI

/// The named recipes, as the mockup: a glass sheet with Copy this edit and Paste, the recipes on a plate (a tap puts one on the
/// frame and closes; a long press offers Delete) and a lit key that saves the frame's own recipe under a name.
struct RecipesSheet: View {
    let shelf: RecipeShelf
    let model: EditorModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.closePane) private var closePane     // set when it is shown in the open Duo's right pane

    private func close() { if let closePane { closePane() } else { dismiss() } }
    @Environment(\.colorScheme) private var scheme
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

    var body: some View { page.sideStripHost() }

    @ViewBuilder private var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Recipes").font(GalleryStyle.title).accessibilityAddTraits(.isHeader)
                    Text("EVERY EDIT AND THE FILM, AS ONE VALUE").galleryLabel()
                }
                Spacer(minLength: 8)
                BarGlyph(symbol: "xmark", label: "Close", action: close)
            }
            .padding(.top, 20)
            HStack(spacing: 12) {
                secondary("Copy this edit") { model.copy() }
                secondary("Paste") { model.paste(); close() }.opacity(model.canPaste ? 1 : 0.38).disabled(!model.canPaste)
            }
            .padding(.top, 18)
            ScrollView {
                if shelf.recipes.isEmpty {
                    Text("No recipes yet. Save one to use it on other frames.").font(.system(size: 15))
                        .foregroundStyle(ControlStyle.muted).frame(maxWidth: .infinity, alignment: .leading).padding(16)
                        .plate(.rect(cornerRadius: 22))
                } else {
                    VStack(spacing: 0) {
                        ForEach(shelf.recipes) { r in
                            if r.id != shelf.recipes.first?.id { Rectangle().fill(ControlStyle.hairline).frame(height: 1) }
                            row(r)
                        }
                    }
                    .plate(.rect(cornerRadius: 22))
                    .clipShape(.rect(cornerRadius: 22))
                }
            }
            .scrollIndicators(.hidden)
            .padding(.top, 16)
            Button { name = ""; naming = true } label: {
                Text("Save this edit as a recipe").font(.system(size: 17, weight: .semibold)).foregroundStyle(SettingsStyle.onAmber)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background { SettingsStyle.lit(.rect(cornerRadius: 22)) }
                    .overlay { if scheme == .light { RoundedRectangle(cornerRadius: 22).strokeBorder(ControlStyle.text, lineWidth: ControlStyle.edge) } }
                    .contentShape(.rect(cornerRadius: 22))
            }
            .buttonStyle(.plain)
            .padding(.vertical, 16)
        }
        .padding(.horizontal, 20)
        .foregroundStyle(ControlStyle.text)
        .presentationDetents([.fraction(0.72), .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(32)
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

    private func secondary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(ControlStyle.text)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(RoundedRectangle(cornerRadius: 22).fill(ControlStyle.plateRaised))
                .contentShape(.rect(cornerRadius: 22))
        }
        .buttonStyle(.plain)
    }

    private func row(_ r: NamedRecipe) -> some View {
        Button { model.apply(r); close() } label: {
            HStack(spacing: 14) {
                FilmSwatch(stock: FilmStock.stock(id: r.recipe.film.stockID)).frame(width: 62, height: 46).clipShape(.rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 3) {
                    Text(r.name).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                    Text(Self.summary(r.recipe)).font(.system(size: 13, weight: .medium, design: .monospaced))
                        .foregroundStyle(ControlStyle.muted).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(ControlStyle.muted)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .frame(minHeight: 66)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu { Button("Delete", systemImage: "trash", role: .destructive) { delete(r.name) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(r.name)
        .accessibilityValue(Self.summary(r.recipe))
        .accessibilityHint("Puts this recipe on the frame.")
        .accessibilityAction(named: "Delete") { delete(r.name) }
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
