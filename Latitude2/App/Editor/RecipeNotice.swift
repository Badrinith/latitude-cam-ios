import LatitudeKit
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
            .overlay(alignment: .top) {
                if let alert = notice?.alert, notice?.up.last == me {
                    NoticeCard(title: alert.title, message: alert.message) { notice?.alert = nil }
                        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? .easeOut(duration: 0.15) : ControlStyle.press, value: notice?.alert?.title)
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
}

/// The board's notice: a glass plate with an amber recipe symbol, the title over its message, and an OK key.
private struct NoticeCard: View {
    let title: String, message: String, dismiss: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: "doc.text").font(.system(size: 20, weight: .semibold)).foregroundStyle(Color.amber).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).foregroundStyle(ControlStyle.text)
                Text(message).font(.subheadline).foregroundStyle(ControlStyle.muted).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: dismiss) {
                Text("OK").font(.body.weight(.semibold)).foregroundStyle(ControlStyle.text)
                    .frame(minWidth: CameraLayout.toolSide, minHeight: CameraLayout.toolSide).contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .instrumentGlass(in: .capsule, interactive: true)
        }
        .padding(16)
        .instrumentGlass(in: .rect(cornerRadius: 22))
        .padding(.horizontal, 16).padding(.top, 8)
        .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
        .onAppear { AccessibilityNotification.Announcement("\(title). \(message)").post() }
    }
}

extension View {
    func recipeNotice() -> some View { modifier(RecipeNoticeModifier()) }
}
