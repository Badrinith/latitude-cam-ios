import SwiftUI

extension AnyTransition {
    /// One part pushes the last along a rail: in from `edge`, out at the other. For a view whose own frame is clipped. No fade.
    static func rail(from edge: Edge) -> AnyTransition {
        let out: Edge = switch edge { case .top: .bottom; case .bottom: .top; case .leading: .trailing; case .trailing: .leading }
        return .asymmetric(insertion: .move(edge: edge), removal: .move(edge: out))
    }

    /// A part that lives behind `edge` of the screen: it goes all the way out there, and what comes in starts as the other clears the way.
    static func stowed(_ edge: Edge, travel: CGFloat, reduceMotion: Bool) -> AnyTransition {
        if reduceMotion { return .opacity }
        let off = AnyTransition.offset(edge.vector * travel)
        return .asymmetric(insertion: off.animation(Motion.slide.delay(0.07)), removal: off.animation(Motion.slide))
    }
}

extension Edge {
    /// One point out over this edge.
    var vector: CGSize {
        switch self { case .top: CGSize(width: 0, height: -1); case .bottom: CGSize(width: 0, height: 1); case .leading: CGSize(width: -1, height: 0); case .trailing: CGSize(width: 1, height: 0) }
    }
}

func * (s: CGSize, k: CGFloat) -> CGSize { CGSize(width: s.width * k, height: s.height * k) }

/// A finger pulling a drawer by its title, in screen points; `ended` carries where the pull would have coasted to.
struct DrawerPull {
    var moved: (CGSize) -> Void = { _ in }
    var ended: (_ translation: CGSize, _ predicted: CGSize) -> Void = { _, _ in }
}

extension EnvironmentValues { @Entry var drawerPull = DrawerPull() }

/// A solid tray on a rail behind one edge of the screen. It is pushed out over the controls, follows a finger that pulls it by its top,
/// and goes home when it is let go past a third of the way or flicked.
struct Drawer<Content: View>: View {
    let edge: Edge
    let close: () -> Void
    @ViewBuilder var content: Content
    @State private var pull: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How far the tray has gone toward its edge; pulled the other way it only gives a little.
    nonisolated static func give(_ t: CGFloat) -> CGFloat { t >= 0 ? t : t * 0.12 }
    nonisolated static func closes(_ t: CGFloat, predicted: CGFloat) -> Bool { t > 110 || (t > 12 && predicted > 220) }

    var body: some View {
        content
            .environment(\.drawerPull, DrawerPull(moved: { pull = Self.give(along($0)) }, ended: end))
            .background { tray }
            .offset(edge.vector * pull)
    }

    private var tray: some View {
        let isUp = edge == .bottom
        return RoundedRectangle(cornerRadius: 24)
            .fill(LinearGradient(colors: [Color(hex: 0x26282A), Color(hex: 0x17181A)], startPoint: isUp ? .top : .leading, endPoint: isUp ? .center : .trailing))
            .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(LinearGradient(colors: [.white.opacity(0.3), .white.opacity(0.05)], startPoint: .top, endPoint: .center), lineWidth: 1) }
            .shadow(color: .black.opacity(0.6), radius: 14, y: isUp ? -4 : 0)
            // It runs on past the screen's edge, so no end of it ever shows.
            .padding(EdgeInsets(top: -11, leading: edge == .leading ? -90 : -12, bottom: isUp ? -120 : -8, trailing: edge == .trailing ? -90 : -12))
            .gesture(DragGesture(minimumDistance: 8, coordinateSpace: .global).onChanged { pull = Self.give(along($0.translation)) }.onEnded { end($0.translation, $0.predictedEndTranslation) })
            .accessibilityHidden(true)
    }

    private func along(_ t: CGSize) -> CGFloat { t.width * edge.vector.width + t.height * edge.vector.height }
    private func end(_ t: CGSize, _ predicted: CGSize) {
        if Self.closes(along(t), predicted: along(predicted)) { close() } else { withAnimation(Motion.of(Motion.slide, reduceMotion)) { pull = 0 } }
    }
}

/// A row that slides up into its place after the tray it lies in, each a little behind the one before.
private struct Arrives: ViewModifier {
    let order: Int
    @State private var isIn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.offset(y: isIn || reduceMotion ? 0 : 70 + 34 * CGFloat(order))
            .onAppear { withAnimation(.spring(response: 0.5, dampingFraction: 0.8).delay(0.05 + 0.03 * Double(order))) { isIn = true } }
    }
}

extension View {
    func arrives(_ order: Int) -> some View { modifier(Arrives(order: order)) }
}

/// Words on a drum: a change rolls the old ones up and out and the new ones in from below, as a counter does.
struct Roller: View {
    let text: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        ZStack { Text(text).id(text).transition(reduceMotion ? .opacity : .rail(from: .bottom)) }
            .clipped()
            .animation(Motion.of(Motion.slide, reduceMotion), value: text)
    }
}
