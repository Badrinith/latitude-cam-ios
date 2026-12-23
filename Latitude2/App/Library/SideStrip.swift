import SwiftUI

/// On the iPhone Duo every page's bar keys (back, close, undo, select…) go in the side strip down the right, under the status icons,
/// as the camera's tools do. A `BarGlyph` under a host with a strip hands its key to the host instead of drawing it; elsewhere
/// (a phone, the Duo turned so the strip is not on the right) nothing changes.
struct StripKey: Identifiable {
    let id: String
    let symbol: Mark, label: String, hint: String, enabled: Bool, bin: BinRun?
    let action: () -> Void
    var inSheet = false        // from a sheet in the right pane: while one is up, only its keys show
}

struct StripKeys: PreferenceKey {
    static var defaultValue: [StripKey] { [] }
    static func reduce(value: inout [StripKey], nextValue: () -> [StripKey]) { value += nextValue() }
}

extension EnvironmentValues {
    /// True under a host that shows a side strip: a `BarGlyph` then puts its key there.
    @Entry var sideStrip = false
}

extension View {
    /// Put on a page's root: its bar keys go in the Duo's side strip.
    func sideStripHost() -> some View { modifier(SideStripHost()) }
}

private struct SideStripHost: ViewModifier {
    @State private var hinged = false                   // only a foldable reports a hinge
    @State private var cutout: CGRect?                  // the status strip's cut-out, in screen points: a right-edge one at least 60 wide
    @State private var origin: CGPoint = .zero          // the page's top-left on the screen

    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var strip: CGRect? { hinged ? cutout : nil }

    func body(content: Content) -> some View {
        content
            .environment(\.sideStrip, strip != nil)
            .overlayPreferenceValue(StripKeys.self, alignment: .topLeading) { keys in
                let keys = keys.contains(where: \.inSheet) ? keys.filter(\.inSheet) : keys
                if let strip, !keys.isEmpty {
                    VStack(spacing: 8) {          // the camera's tool pitch: 52 + 8
                        ForEach(keys) { k in
                            Button(action: k.action) { BarGlyph.face(k.symbol, bin: k.bin) }
                                .buttonStyle(BarrelKeyStyle(onPress: { feel(.keyClick) }))
                                .frame(width: BarGlyph.size, height: BarGlyph.size)
                                .opacity(k.enabled ? 1 : 0.38)
                                .disabled(!k.enabled)
                                .accessibilityLabel(k.label)
                                .accessibilityHint(k.hint)
                                .transition(reduceMotion ? .opacity : .offset(x: 40).combined(with: .opacity))
                        }
                    }
                    .animation(Motion.of(Motion.slide, reduceMotion), value: keys.map(\.id))
                    .frame(width: strip.width)
                    .offset(x: strip.minX - origin.x, y: strip.maxY + 8 - origin.y)
                }
            }
            .transformPreference(StripKeys.self) { $0 = [] }    // an outer host must not draw them again
            .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).origin } action: { origin = $0 }
            .background {
                GeometryReader { geo in
                    Color.clear.onChange(of: Self.rightCutout(geo), initial: true) { _, c in cutout = c }
                }
                .ignoresSafeArea()
            }
            .modifier(HingeReader(hinged: $hinged))
    }

    /// The cut-out down the screen's right edge, taller than wide (turned upright the open Duo's status icons lie across the top: no strip) and at least 60 wide (the Duo's strip; an iPhone's island
    /// turned to the side is narrower); nil without one. In screen points.
    private static func rightCutout(_ geo: GeometryProxy) -> CGRect? {
        guard #available(iOS 27.1, *) else { return nil }
        let w = geo.size.width, origin = geo.frame(in: .global).origin
        return geo.reservedRegions(kind: .occlusion).map(\.frame)
            .first { $0.width >= 60 && $0.height > $0.width && $0.maxX >= w - 1 && $0.minY <= 1 }
            .map { $0.offsetBy(dx: origin.x, dy: origin.y) }
    }
}

/// Tells whether the device has a hinge (a foldable), folded or open; also used by Settings for the front-screen page.
struct HingeReader: ViewModifier {
    @Binding var hinged: Bool
    func body(content: Content) -> some View {
        if #available(iOS 27.1, *) {
            content.onHingeChange { _, new in hinged = new.hinge != nil }
        } else {
            content
        }
    }
}
