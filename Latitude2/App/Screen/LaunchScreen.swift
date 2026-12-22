import LatitudeKit
import SwiftUI

/// The drawn landscape the launch and tour sit on: the mockup's 400 × 300 scene, filling the view as an aspect-fill crop.
struct Landscape: View, @MainActor Animatable {
    var sunX: CGFloat = 290
    var sunY: CGFloat = 148         // the sun's top; lower (up to about 230) it is still behind the mountains, so it can rise

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(sunX, sunY) }
        set { sunX = newValue.first; sunY = newValue.second }
    }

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
            ctx.fill(Path(ellipseIn: CGRect(x: sunX - 46, y: sunY - 22, width: 92, height: 92)), with: .radialGradient(
                Gradient(colors: [Color(hex: 0xFFF1C9).opacity(0.55), .clear]), center: CGPoint(x: sunX, y: sunY + 24), startRadius: 20, endRadius: 46))
            ctx.fill(Path(ellipseIn: CGRect(x: sunX - 24, y: sunY, width: 48, height: 48)), with: .color(Color(hex: 0xFFF1C9)))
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

/// The launch: the landscape with one glass card holding the icon, the name, the promise and what the app does. Animated (the splash),
/// the icon springs in, the name rises, then each feature slides in after the last while the landscape drifts closer; still (the
/// screenshot card, Reduce Motion), everything is simply there.
struct LaunchScreen: View {
    static let caption = "A film camera for your pocket"
    static let label = Font.footnote.weight(.medium)
    /// What the splash shows the app does, in order; the last only on a foldable.
    static let features: [(symbol: String, text: String)] = [
        ("film", "\(FilmStock.all.count) film stocks, each its own colour"),
        ("dial.medium", "A ring for every Pro control"),
        ("button.programmable", "A shutter you can rest on"),
        ("photo.stack", "Rolls, and a darkroom"),
        ("square.stack.3d.up", "RAW and HEIF, every negative kept"),
        ("rectangle.portrait.on.rectangle.portrait", "Made for the iPhone Duo"),
    ]

    var animated = false
    @State private var step = 0                  // 1 the icon, 2 the name, 3… the features one by one
    @State private var hinged = false
    @ScaledMetric(relativeTo: .largeTitle) private var wordmark: CGFloat = 40
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var features: [(symbol: String, text: String)] { hinged ? Self.features : Array(Self.features.dropLast()) }
    @State private var sheen: CGFloat = -1                          // the light across the name: -1 before, 1 after
    private var moving: Bool { animated && !reduceMotion }
    private func shown(_ i: Int) -> Bool { !moving || step > i }

    var body: some View {
        FoldSplit { split in
            card
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.leading, split ?? 0)      // the open Duo: right of the fold, never across it
        }
        .background {
            Landscape(sunY: moving && step == 0 ? 226 : 148)            // the sun rises from behind the mountains
                .scaleEffect(moving && step > 0 ? 1.1 : 1)
                .animation(.easeOut(duration: 4.5), value: step > 0)
                .ignoresSafeArea()
        }
        .environment(\.colorScheme, .dark)
        .modifier(HingeReader(hinged: $hinged))
        .task {
            guard moving else { return }
            try? await Task.sleep(for: .milliseconds(250))
            for i in 1...(2 + Self.features.count) {
                withAnimation(Motion.slide) { step = i }
                try? await Task.sleep(for: .milliseconds(i < 3 ? 520 : 380))
            }
            withAnimation(.easeInOut(duration: 1.1)) { sheen = 1 }      // a light passes across the name once all is in
        }
    }

    private var card: some View {
        VStack(spacing: 12) {
            Image("LaunchIcon").resizable().frame(width: 88, height: 88)
                .clipShape(.rect(cornerRadius: 19.7, style: .continuous))
                .shadow(color: .black.opacity(0.25), radius: 15, y: 10)
                .scaleEffect(shown(0) ? 1 : 0.3).rotationEffect(.degrees(shown(0) ? 0 : -24)).opacity(shown(0) ? 1 : 0)
            VStack(spacing: 6) {
                Text("Film\(Text("-").foregroundStyle(Color.amber))Prograph").font(Barrel.title(wordmark))
                    .lineLimit(1).minimumScaleFactor(0.4)      // the name stays one line inside the card at the largest sizes
                    .foregroundStyle(ControlStyle.text)
                    .overlay {
                        if moving {     // the light, clipped to the letters
                            LinearGradient(colors: [.clear, .white.opacity(0.85), .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: 70).offset(x: sheen * 220)
                                .mask { Text("Film-Prograph").font(Barrel.title(wordmark)).lineLimit(1).minimumScaleFactor(0.4) }
                        }
                    }
                Text(Self.caption).font(Self.label).foregroundStyle(ControlStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .offset(y: shown(1) ? 0 : 14).opacity(shown(1) ? 1 : 0)
            VStack(alignment: .leading, spacing: 9) {
                ForEach(Array(features.enumerated()), id: \.offset) { i, f in
                    HStack(spacing: 12) {
                        CameraMark(f.symbol, size: 16).foregroundStyle(Color.amber)
                            .symbolEffect(.bounce, value: shown(2 + i))
                            .frame(width: 26)
                        Text(f.text).font(.subheadline.weight(.medium)).foregroundStyle(ControlStyle.text)
                            .lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    }
                    .offset(x: shown(2 + i) ? 0 : -18).opacity(shown(2 + i) ? 1 : 0)
                }
            }
            .frame(maxWidth: 320, alignment: .leading)
            .padding(.top, 6)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)   // the card fits the folded screen
        }
        .multilineTextAlignment(.center)
        .padding(.top, 24).padding(.horizontal, 26).padding(.bottom, 22)
        .keyMetal(in: .rect(cornerRadius: 30))
        .offset(y: shown(0) ? 0 : 60).opacity(shown(0) ? 1 : 0)        // the card floats up into place
        .padding(.horizontal, 20)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Film-Prograph. \(Self.caption). " + features.map(\.text).joined(separator: ". "))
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

/// Shows the animated launch over the view at each launch: the sun rises and the features come in over about 3.5 s, it holds to `hold`, then the card
/// grows a little as it fades (0.35 s) onto the camera. A tap lifts it at once. Reduce Motion: everything shown, a plain fade.
struct LaunchSplash: ViewModifier {
    static let hold: Duration = .milliseconds(5400)
    @State private var shown = Self.wanted
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Not in the way of a shortcut from the app's icon.
    private static var wanted: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["LAT2_NO_SPLASH"] != nil { return false }   // for screenshots
        #endif
        return HomeAction.waiting.action == nil
    }

    func body(content: Content) -> some View {
        content
            .overlay {
                if shown {
                    LaunchScreen(animated: true)
                        .contentShape(.rect)
                        .onTapGesture { lift() }
                        .accessibilityAction(named: "Skip") { lift() }
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 1.06)))
                }
            }
            .task {
                try? await Task.sleep(for: reduceMotion ? .milliseconds(1800) : Self.hold)
                lift()
            }
    }

    private func lift() {
        guard shown else { return }
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : Motion.slide) { shown = false }
    }
}
