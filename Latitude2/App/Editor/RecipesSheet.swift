import LatitudeKit
import SwiftUI

/// The named recipes: a tap puts one on the frame and closes; the frame's own recipe can be saved under a name.
struct RecipesSheet: View {
    let shelf: RecipeShelf
    let model: EditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var naming = false
    @State private var name = ""
    @State private var replacing: String?
    /// A name that exists, held until the Name alert has gone, then asked about.
    @State private var pendingReplace: String?
    @State private var failure: String?

    static func replaceTitle(_ name: String) -> String { "Replace \u{201C}\(name)\u{201D}?" }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { name = ""; naming = true } label: {
                        Label("Save This Recipe", systemImage: "plus.circle.fill").foregroundStyle(Color.amber)
                    }
                    .frame(minHeight: 44)
                }
                Section {
                    if shelf.recipes.isEmpty {
                        Text("No recipes yet. Save one to use it on other frames.").foregroundStyle(GalleryStyle.labelColour)
                    }
                    ForEach(shelf.recipes) { r in
                        Button { model.apply(r); dismiss() } label: {
                            HStack {
                                Text(r.name).foregroundStyle(.white)
                                Spacer()
                                Text(FilmStock.stock(id: r.recipe.film.stockID).name.uppercased()).galleryLabel()
                            }
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                        }
                        .accessibilityLabel(r.name)
                        .accessibilityHint("Puts this recipe on the frame.")
                    }
                    .onDelete { rows in
                        let names = rows.map { shelf.recipes[$0].name }
                        do { for n in names { try shelf.remove(n) } } catch { failure = "The recipe could not be deleted." }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("Recipes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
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
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
        .tint(.amber)
    }

    private func save(_ n: String) {
        do { try shelf.save(n, model.recipe) } catch ShelfError.noName {
            failure = "A recipe needs a name."
        } catch {
            failure = "The recipe could not be saved."
        }
    }
}
