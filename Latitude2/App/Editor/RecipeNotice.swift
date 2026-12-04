import SwiftUI
import Observation

/// The one alert for a shared recipe. Every screen that can be on top carries `.recipeNotice()`; only the topmost shows it,
/// so it is seen over a sheet or cover without closing them (the editor may hold unsaved work), and two never stack.
@MainActor @Observable final class RecipeNotice {
    var alert: (title: String, message: String)?
    fileprivate var up: [UUID] = []       // screens on show, bottom first
}

private struct RecipeNoticeModifier: ViewModifier {
    @Environment(RecipeNotice.self) private var notice: RecipeNotice?   // absent in previews and tests
    @State private var me = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { notice?.up.append(me) }
            .onDisappear { notice?.up.removeAll { $0 == me } }
            .alert(notice?.alert?.title ?? "",
                   isPresented: Binding(get: { notice?.alert != nil && notice?.up.last == me }, set: { if !$0 { notice?.alert = nil } })) {
                Button("OK") {}
            } message: { Text(notice?.alert?.message ?? "") }
    }
}

extension View {
    func recipeNotice() -> some View { modifier(RecipeNoticeModifier()) }
}
