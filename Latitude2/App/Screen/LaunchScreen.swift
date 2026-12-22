import LatitudeKit
import SwiftUI

/// The F of the app's icon, made as the camera makes a setting: a ring spins in and runs down through its marks to the amber index,
/// then the index and the next two marks fold into the letter. Every part is a function of `t`, the seconds since it began.
struct LaunchArt: View {
    /// When the ring has run down and the letter forms; when the name follows; when all of it is still.
    static let folds = 0.72, names = 1.0, still = 2.0
    /// Marks the ring runs through on its way in.
    static let run = 14.0
    let t: Double

    /// A mass on a spring, let go at 0 and drawn to 1: it leaves gently, passes a little, and settles.
    static func spring(_ t: Double, response: Double = 0.42, damping: Double = 0.72) -> Double {
        guard t > 0 else { return 0 }
        let w = 2 * Double.pi / response, d = w * (1 - damping * damping).squareRoot()
        return 1 - exp(-damping * w * t) * (cos(d * t) + damping * w / d * sin(d * t))
    }
    /// How far the ring still has to run, in marks: friction takes its speed off, as it does a flicked ring's.
    static func left(_ t: Double) -> Double { run * exp(-5 * max(0, t)) }
    /// When each mark passes the index, for its click.
    static let clicks: [Double] = stride(from: run - 1, through: 1, by: -1).map { log(run / $0) / 5 }

    var body: some View {
        Canvas { c, size in draw(c, size) }.accessibilityHidden(true)
    }

    private func draw(_ c: GraphicsContext, _ size: CGSize) {
        let s = Double(min(size.width, size.height)), cx = Double(size.width) / 2, cy = Double(size.height) / 2
        let form = Self.spring(t - Self.folds), grown = Self.spring(t - 0.05, response: 0.36), radius = Double(size.width) * 0.62
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * form }
        // The icon's own proportions, about its middle.
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: cx + (x - 0.51) * s, y: cy + (y - 0.5) * s) }
        func bar(_ p: CGPoint, long: Double, thick: Double, angle: Double, _ colour: Color, _ opacity: Double) {
            guard long > 0, thick > 0, opacity > 0 else { return }
            var g = c
            g.translateBy(x: p.x, y: p.y); g.rotate(by: .degrees(angle)); g.opacity = min(1, opacity)
            g.fill(Path(roundedRect: CGRect(x: -long / 2, y: -thick / 2, width: long, height: thick), cornerRadius: min(long, thick) / 2), with: .color(colour))
        }
        let shown = min(1, t / 0.14)
        for i in -28...28 {      // the one that stops at the index is under it
            let a = (Double(i) + Self.left(t)) * 7.5 * .pi / 180
            let k = cos(a), height = (i % 3 == 0 ? 0.24 : 0.15) * s, mark = CGPoint(x: cx + radius * sin(a), y: cy)
            if i == 1 || i == 2 {       // these two swing over and become the letter's arms
                let end = i == 1 ? at(0.595, 0.2625) : at(0.5375, 0.4975), long = i == 1 ? 0.30 : 0.185
                bar(CGPoint(x: mix(mark.x, end.x), y: mix(mark.y, end.y)), long: mix(height, long * s), thick: mix(3, 0.125 * s), angle: 90 - 90 * form,
                    ControlStyle.text, shown * max(k, form))
            } else if abs(a) < 1.4 {
                bar(mark, long: height * max(0, 1 - form), thick: 3 * k, angle: 90, ControlStyle.text, shown * k * (1 - form))
            }
        }
        let stem = at(0.3375, 0.5)
        bar(CGPoint(x: mix(cx, stem.x), y: stem.y), long: 0.60 * s * grown, thick: mix(4, 0.125 * s), angle: 90, Color(hex: 0xFFB057), 1)
    }
}

/// The launch: the letter forms on the launch screen's own black, then the name comes up under it. Still where it is not animated
/// (the screenshot card) or under Reduce Motion.
struct LaunchScreen: View {
    static let caption = "A film camera for your pocket"
    static let label = Font.footnote.weight(.medium)

    var animated = false
    /// Seconds of plain black first, while what it stands on is still arriving.
    var delay = 0.0
    @State private var began = Date.now
    @State private var isStill = false
    @ScaledMetric(relativeTo: .largeTitle) private var wordmark: CGFloat = 38
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.feel) private var feel
    private var moving: Bool { animated && !reduceMotion }

    var body: some View {
        FoldSplit { split in
            TimelineView(.animation(paused: !moving || isStill)) { time in
                let t = moving && !isStill ? time.date.timeIntervalSince(began) : 10
                let name = LaunchArt.spring(t - LaunchArt.names), line = LaunchArt.spring(t - LaunchArt.names - 0.12)
                VStack(spacing: 0) {
                    LaunchArt(t: t).frame(maxWidth: .infinity).frame(height: 230)
                    Text("Film-Prograph").font(Barrel.title(wordmark)).foregroundStyle(ControlStyle.text)
                        .lineLimit(1).minimumScaleFactor(0.4)
                        .offset(y: 26 * (1 - name)).opacity(min(1, name))
                    Text(Self.caption).font(.subheadline).foregroundStyle(ControlStyle.muted).padding(.top, 6)
                        .offset(y: 26 * (1 - line)).opacity(min(1, line))
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.leading, split ?? 0)      // the open Duo: right of the fold, never across it
        }
        .background(Color("LaunchBlack"))
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Film-Prograph. \(Self.caption).")
        .task {
            guard moving else { return }
            began = .now + delay
            var now = -delay
            func wait(until t: Double) async { try? await Task.sleep(for: .seconds(max(0, t - now))); now = t }
            // The ring is felt running down, then locking into the letter.
            for at in LaunchArt.clicks where at > 0.06 { await wait(until: at); if Task.isCancelled { return }; feel(.tick) }
            await wait(until: LaunchArt.folds + 0.14)
            if Task.isCancelled { return }
            feel(.lockBump)
            await wait(until: LaunchArt.still)
            isStill = true
        }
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

/// Shows the animated launch over the view at each launch. When it is done it drops away as a shutter's curtain does, onto the camera.
/// A tap lifts it at once. Reduce Motion: a still page and a plain fade.
struct LaunchSplash: ViewModifier {
    static let hold: Duration = .milliseconds(2100)
    /// On the tour's cover, which slides up over the app's own splash: that one stays plain, and this one waits for the cover to arrive.
    var onTour = false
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
                    Group {
                        if onTour || Preferences.firstRunDone { LaunchScreen(animated: true, delay: onTour ? 0.5 : 0) } else { FirstRunScreen.stage.ignoresSafeArea() }
                    }
                        .contentShape(.rect)
                        .onTapGesture { lift() }
                        .accessibilityAction(named: "Skip") { lift() }
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom))
                }
            }
            .task {
                try? await Task.sleep(for: reduceMotion ? .milliseconds(1200) : Self.hold + (onTour ? .milliseconds(500) : .zero))
                lift()
            }
    }

    private func lift() {
        guard shown else { return }
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .easeInOut(duration: 0.42)) { shown = false }
    }
}
