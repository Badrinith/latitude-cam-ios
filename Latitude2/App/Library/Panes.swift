import SwiftUI

/// The open Duo's two panes, split by the fold. Menus, settings and sheets go in the right pane there; one pane elsewhere.
enum Panes {
    /// Two panes when a fold runs top to bottom, so there is a left and a right of it, or, with no fold reported (the Duo lying flat
    /// reports none), on a screen at least 700 pt wide (phones are held upright), split at the middle.
    static func twoPanes(fold: CGRect?, width: CGFloat) -> Bool { fold.map { $0.height > $0.width } ?? (width >= 700) }

    /// Where the right pane starts, in full-screen points; nil with one pane.
    static func rightPane(fold: CGRect?, width: CGFloat) -> CGFloat? {
        twoPanes(fold: fold, width: width) ? (fold?.maxX ?? width / 2) : nil
    }

    static func fold(_ geo: GeometryProxy) -> CGRect? {
        if #available(iOS 27.1, *) { return geo.reservedRegions(kind: .division).first?.frame }
        return nil
    }
}

extension EnvironmentValues {
    /// Set inside a sheet shown in the right pane: closes it. A sheet calls it in place of `dismiss`, which would close what is under it.
    @Entry var closePane: (() -> Void)? = nil
}

/// Reads where the right pane starts, from a reader over the whole screen; put it in a full-screen view's background.
struct RightPaneReader: View {
    @Binding var right: CGFloat?

    var body: some View {
        GeometryReader { geo in
            Color.clear.onChange(of: Panes.rightPane(fold: Panes.fold(geo), width: geo.size.width), initial: true) { _, r in right = r }
        }
        .ignoresSafeArea()
    }
}

/// The right pane over a dimmed left pane that closes it on a tap. `right` is in full-screen points.
struct RightPane<Content: View>: View {
    let right: CGFloat
    let close: () -> Void
    @ViewBuilder var content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let left = max(0, right - geo.frame(in: .global).minX)
            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.45).ignoresSafeArea()
                    .onTapGesture(perform: close)
                    .accessibilityLabel("Close")
                    .accessibilityAddTraits(.isButton)
                content
                    .frame(width: max(0, geo.size.width - left), height: geo.size.height)
                    .clipped()     // rows that scroll sideways stop at the pane's edge, clear of the status strip
                    .background(GalleryStyle.background.ignoresSafeArea(edges: [.vertical, .trailing]))
                    .offset(x: left)
                    .environment(\.closePane, close)
            }
        }
        .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))      // the dimming fades as the pane slides
    }
}

/// A sheet that comes up in the right pane on the open Duo, and as a system sheet elsewhere.
private struct PaneSheet<Sheet: View>: ViewModifier {
    @Binding var isPresented: Bool
    let onDismiss: (() -> Void)?
    @ViewBuilder let sheet: () -> Sheet
    @State private var right: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .background { RightPaneReader(right: $right) }
            .sheet(isPresented: Binding(get: { isPresented && right == nil }, set: { if !$0 { isPresented = false } }),
                   onDismiss: onDismiss, content: sheet)
            .overlay {
                if isPresented, let right {
                    RightPane(right: right, close: { isPresented = false }) { sheet() }
                        .transformPreference(StripKeys.self) { for i in $0.indices { $0[i].inSheet = true } }
                }
            }
            .animation(Motion.of(Motion.slide, reduceMotion), value: isPresented && right != nil)
            .onChange(of: isPresented) { was, now in if was, !now { ControlHaptics.shared.play(.lockBump) }; if was, !now, right != nil { onDismiss?() } }
    }
}

/// Keeps a row right of `right` (full-screen points), so its keys sit in the open Duo's right pane, not across the fold.
private struct InRightPane: ViewModifier {
    let right: CGFloat?
    @State private var minX: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .padding(.leading, right.map { max(0, $0 - minX) } ?? 0)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minX } action: { minX = $0 }
    }
}

extension View {
    /// See `InRightPane`; nil `right` (one pane) leaves the row as it is.
    func inRightPane(_ right: CGFloat?) -> some View { modifier(InRightPane(right: right)) }

    func paneSheet<Sheet: View>(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil,
                                @ViewBuilder content: @escaping () -> Sheet) -> some View {
        modifier(PaneSheet(isPresented: isPresented, onDismiss: onDismiss, sheet: content))
    }

    func paneSheet<Item: Identifiable, Sheet: View>(item: Binding<Item?>, onDismiss: (() -> Void)? = nil,
                                                    @ViewBuilder content: @escaping (Item) -> Sheet) -> some View {
        paneSheet(isPresented: Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } }),
                  onDismiss: onDismiss) { if let i = item.wrappedValue { content(i) } }
    }
}
