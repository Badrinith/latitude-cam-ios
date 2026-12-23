import LatitudeKit
import SwiftUI

/// The films for a roll already taken: the same rack of cartridges as the camera's. A pick asks `confirmation` first where it must, then
/// changes every frame; the roll's own film just closes.
struct FilmSheet: View {
    let rollFilm: String
    /// The question asked before a pick applies; a nil question applies it at once.
    let confirmation: (FilmStock) -> String?
    let pick: (FilmStock) async throws -> Void
    let onClose: () -> Void
    @State private var picked: String
    @State private var pending: FilmStock?
    @State private var failure: String?

    init(rollFilm: String, confirmation: @escaping (FilmStock) -> String?, pick: @escaping (FilmStock) async throws -> Void, onClose: @escaping () -> Void) {
        self.rollFilm = rollFilm; self.confirmation = confirmation; self.pick = pick; self.onClose = onClose
        _picked = State(initialValue: rollFilm)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetRail(title: "Films", caption: "One film for the whole roll", close: onClose)
            ScrollViewReader { proxy in
                ScrollView { FilmRack(loaded: rollFilm, picked: $picked).padding(.horizontal, 16) }
                    .scrollIndicators(.hidden)
                    .environment(\.panelScroll, proxy)
            }
            CapsuleKey(title: "Use for this roll", lit: true, fill: true, action: use)
                .accessibilityHint("Develops the roll as \(FilmStock.stock(id: picked).name).")
                .padding(.horizontal, 16).padding(.bottom, 16)
        }
        .foregroundStyle(ControlStyle.text)
        .presentationDetents([.fraction(0.72), .large])
        .smokedSheet()
        .confirmationDialog(pending.flatMap(confirmation) ?? "", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible) {
            Button("Change film") { if let stock = pending { choose(stock) } }
            Button("Cancel", role: .cancel) {}
        }
        #if DEBUG
        .task { if let id = ProcessInfo.processInfo.environment["LAT2_CONFIRM_STOCK"] { pending = FilmStock.stock(id: id) } }
        #endif
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {}
    }

    private func choose(_ stock: FilmStock) {
        Task {
            do { try await pick(stock); ControlHaptics.shared.play(.shutterSnap); onClose() } catch { ControlHaptics.shared.play(.refused); failure = "The film could not be changed. Try again." }
        }
    }

    private func use() {
        let stock = FilmStock.stock(id: picked)
        if stock.id == rollFilm { onClose() } else if confirmation(stock) != nil { pending = stock } else { choose(stock) }
    }

    /// At the camera, a roll with frames ends when another film is loaded: asked first. An empty roll just changes.
    static func cameraQuestion(_ stock: FilmStock, frame: Int) -> String? {
        frame > 0 ? "Start a new roll on \(stock.name)? This roll keeps its film." : nil
    }
}
