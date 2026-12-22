import SwiftUI

extension AnyTransition {
    /// One part pushes the last along a rail: in from `edge`, out at the other. For a view whose own frame is clipped. No fade.
    static func rail(from edge: Edge) -> AnyTransition {
        let out: Edge = switch edge { case .top: .bottom; case .bottom: .top; case .leading: .trailing; case .trailing: .leading }
        return .asymmetric(insertion: .move(edge: edge), removal: .move(edge: out))
    }

    /// A part that lives behind the bottom edge of the screen, `travel` below its place.
    static func stowed(_ travel: CGFloat, reduceMotion: Bool) -> AnyTransition { reduceMotion ? .opacity : .offset(y: travel) }
}

/// A finger pulling a drawer by its title, in screen points; `ended` carries where the pull would have coasted to.
struct DrawerPull {
    var moved: (CGSize) -> Void = { _ in }
    var ended: (_ translation: CGSize, _ predicted: CGSize) -> Void = { _, _ in }
}

extension EnvironmentValues { @Entry var drawerPull = DrawerPull() }

/// A plain tray that comes up over the controls, follows a finger that pulls it by its top, and goes home when it is let go past a third
/// of the way or flicked.
struct Drawer<Content: View>: View {
    let close: () -> Void
    @ViewBuilder var content: Content
    @State private var pull: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How far the tray has gone down; pulled the other way it only gives a little.
    nonisolated static func give(_ t: CGFloat) -> CGFloat { t >= 0 ? t : t * 0.12 }
    nonisolated static func closes(_ t: CGFloat, predicted: CGFloat) -> Bool { t > 110 || (t > 12 && predicted > 220) }

    var body: some View {
        content
            .environment(\.drawerPull, DrawerPull(moved: { pull = Self.give($0.height) }, ended: end))
            .background {
                RoundedRectangle(cornerRadius: 24).fill(ControlStyle.plate)
                    // It runs on past the screen's foot, so no end of it ever shows.
                    .padding(EdgeInsets(top: -8, leading: -12, bottom: -120, trailing: -12))
                    .gesture(DragGesture(minimumDistance: 8, coordinateSpace: .global).onChanged { pull = Self.give($0.translation.height) }.onEnded { end($0.translation, $0.predictedEndTranslation) })
                    .accessibilityHidden(true)
            }
            .offset(y: pull)
    }

    private func end(_ t: CGSize, _ predicted: CGSize) {
        if Self.closes(t.height, predicted: predicted.height) { close() } else { withAnimation(Motion.of(Motion.slide, reduceMotion)) { pull = 0 } }
    }
}
