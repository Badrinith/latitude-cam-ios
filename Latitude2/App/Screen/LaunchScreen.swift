import SwiftUI

/// The drawn landscape the launch and tour sit on: the mockup's 400 × 300 scene, filling the view as an aspect-fill crop.
struct Landscape: View {
    var sunX: CGFloat = 290

    var body: some View {
        Canvas { ctx, size in
            let s = max(size.width / 400, size.height / 300)
            ctx.translateBy(x: (size.width - 400 * s) / 2, y: (size.height - 300 * s) / 2)
            ctx.scaleBy(x: s, y: s)
            ctx.fill(Path(CGRect(x: 0, y: 0, width: 400, height: 300)),
                     with: .linearGradient(Gradient(stops: [.init(color: Color(hex: 0x2D4E74), location: 0),
                                                            .init(color: Color(hex: 0xE8A25C), location: 0.58),
                                                            .init(color: Color(hex: 0xF6D29A), location: 1)]),
                                           startPoint: .zero, endPoint: CGPoint(x: 0, y: 300)))
            ctx.fill(Path(ellipseIn: CGRect(x: sunX - 24, y: 148, width: 48, height: 48)), with: .color(Color(hex: 0xFFF1C9)))
            ctx.fill(Self.polygon([(0, 190), (60, 150), (120, 175), (200, 118), (270, 168), (330, 140), (400, 176), (400, 300), (0, 300)]),
                     with: .color(Color(hex: 0x6E6A84)))
            var hills = Path()
            hills.move(to: CGPoint(x: 0, y: 222))
            hills.addQuadCurve(to: CGPoint(x: 170, y: 212), control: CGPoint(x: 90, y: 182))
            hills.addQuadCurve(to: CGPoint(x: 400, y: 202), control: CGPoint(x: 250, y: 242))
            hills.addLine(to: CGPoint(x: 400, y: 300))
            hills.addLine(to: CGPoint(x: 0, y: 300))
            ctx.fill(hills, with: .color(Color(hex: 0x3E4A3C)))
            ctx.fill(Path(CGRect(x: 0, y: 238, width: 400, height: 62)),
                     with: .linearGradient(Gradient(colors: [Color(hex: 0x6E8497), Color(hex: 0x26343F)]),
                                           startPoint: CGPoint(x: 0, y: 238), endPoint: CGPoint(x: 0, y: 300)))
            var trees = Self.polygon([(38, 238), (49, 194), (60, 238)])
            trees.addPath(Self.polygon([(62, 238), (70, 206), (78, 238)]))
            ctx.fill(trees, with: .color(Color(hex: 0x26302A)))
        }
        .accessibilityHidden(true)
    }

    static func polygon(_ points: [(CGFloat, CGFloat)]) -> Path {
        var path = Path()
        path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
        path.closeSubpath()
        return path
    }
}

/// The launch: the landscape with one glass card holding the icon, the name and the promise.
struct LaunchScreen: View {
    static let caption = "One renderer · every negative kept"
    /// The mockup's small caps label: 11 pt SF Mono semibold, tracked.
    static let label = Font.system(.caption2, design: .monospaced, weight: .semibold)

    @ScaledMetric(relativeTo: .largeTitle) private var wordmark: CGFloat = 42

    var body: some View {
        FoldSplit { split in
            card
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.leading, split ?? 0)      // the open Duo: right of the fold, never across it
        }
        .background { Landscape().ignoresSafeArea() }
        .environment(\.colorScheme, .dark)
    }

    private var card: some View {
        VStack(spacing: 14) {
            Image("LaunchIcon").resizable().frame(width: 104, height: 104)
                .clipShape(.rect(cornerRadius: 23.3, style: .continuous))
                .shadow(color: .black.opacity(0.25), radius: 15, y: 10)
            Text("Latitude \(Text("2").foregroundStyle(Color.amber))").font(.system(size: wordmark, weight: .bold))
                .lineLimit(1).minimumScaleFactor(0.4)      // the name stays one line inside the card at the largest sizes
                .foregroundStyle(ControlStyle.text)
            Text(Self.caption.uppercased()).font(Self.label).tracking(0.9).foregroundStyle(ControlStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center)
        .padding(.top, 28).padding(.horizontal, 30).padding(.bottom, 24)
        .instrumentGlass(in: .rect(cornerRadius: 30))
        .padding(.horizontal, 20)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Latitude 2. One renderer, every negative kept.")
    }
}

/// Where the open Duo's fold is, read as SettingsScreen reads it: from a reader over the whole screen. Hands its content the right
/// pane's leading edge, measured from its own leading edge; nil on a single screen.
struct FoldSplit<Content: View>: View {
    @ViewBuilder var content: (CGFloat?) -> Content
    @State private var fold: CGRect?
    @State private var width: CGFloat = 0
    @State private var leading: CGFloat = 0

    static func split(fold: CGRect?, width: CGFloat, leading: CGFloat) -> CGFloat? {
        Panes.twoPanes(fold: fold, width: width) ? max(0, (fold?.maxX ?? width / 2) - leading) : nil
    }

    var body: some View {
        content(Self.split(fold: fold, width: width, leading: leading))
            .background {
                GeometryReader { geo in
                    Color.clear
                        .onChange(of: Self.fold(geo), initial: true) { _, f in fold = f }
                        .onChange(of: geo.size.width, initial: true) { _, w in width = w }
                }
                .ignoresSafeArea()
            }
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minX } action: { leading = $0 }
    }

    private static func fold(_ geo: GeometryProxy) -> CGRect? {
        if #available(iOS 27.1, *) { return geo.reservedRegions(kind: .division).first?.frame }
        return nil
    }
}

/// Shows the launch over the view at each launch and lifts it within a second: held 0.55 s, then the card grows a little as it fades
/// (0.3 s) onto the camera. Reduce Motion: no growth, a plain 0.15 s fade.
struct LaunchSplash: ViewModifier {
    static let hold: Duration = .milliseconds(550)
    @State private var shown = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay {
                if shown { LaunchScreen().transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 1.06))) }
            }
            .task {
                try? await Task.sleep(for: Self.hold)
                withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .easeIn(duration: 0.3)) { shown = false }
            }
    }
}
