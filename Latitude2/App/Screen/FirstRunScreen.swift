import AVFoundation
import SwiftUI

/// The tour, shown once to a new user before the camera permission prompt: three pages on the launch landscape, each a glass card.
/// The camera screen holds the feed until it closes.
struct FirstRunScreen: View {
    enum Page: Int, CaseIterable, Identifiable {
        case ring, lens, camera

        var id: Int { rawValue }
        var count: String { "\(rawValue + 1) of \(Self.allCases.count)" }
        var next: Page? { Page(rawValue: rawValue + 1) }
        var title: String {
            switch self {
            case .ring: "Turn the ring"
            case .lens: "Rest, then press the lens"
            case .camera: "Allow the camera"
            }
        }
        var text: String {
            switch self {
            case .ring: "Tap a key — speed, ISO, aperture, focus or white balance — then turn the glass ring. It ticks each third of a stop."
            case .lens: "Resting a finger locks exposure and focus. Press to take the picture. The lens shows the centre, magnified."
            case .camera: "Latitude needs the camera to take pictures. There is no account, and your photos stay on this iPhone."
            }
        }
    }

    static let next = "Next"
    static let skip = "Skip"
    static let key = "Allow camera"
    static let note = "One payment. No subscription."
    static let lensRest = "Rest · locks"
    static let lensPress = "Press · shoots"

    /// Only a new user whose camera has not been asked; an update from the old app has been asked already.
    static func shouldShow(done: Bool, camera: AVAuthorizationStatus) -> Bool { !done && camera == .notDetermined }

    let onDone: () -> Void
    @State private var page = Page.ring
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        FoldSplit { split in
            TabView(selection: $page) {
                ForEach(Page.allCases) { p in content(p, split: split).tag(p) }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .background { Landscape().ignoresSafeArea() }
        .modifier(LaunchSplash())            // the cover opens over the app's own splash at launch; this one keeps it on top
        .environment(\.colorScheme, .dark)   // it opens onto the viewfinder, which stays dark
    }

    /// On the open Duo the drawing fills the left pane and the card sits in the right one; elsewhere the card sits at the bottom,
    /// under the drawing where there is room for it.
    @ViewBuilder private func content(_ p: Page, split: CGFloat?) -> some View {
        if let split {
            HStack(spacing: 0) {
                illustration(p).frame(width: split).frame(maxHeight: .infinity).accessibilityHidden(true)
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    card(p).frame(maxWidth: 520)
                }
                .frame(maxWidth: .infinity)
            }
        } else {
            VStack(spacing: 0) {
                if !typeSize.isAccessibilitySize {
                    // Dropped where the card needs the room (small phones, large type).
                    ViewThatFits(in: .vertical) {
                        illustration(p).frame(height: 300).padding(.top, 34)
                        Color.clear.frame(height: 0)
                    }
                    .accessibilityHidden(true)
                }
                Spacer(minLength: 0)
                card(p).layoutPriority(1)
            }
        }
    }

    /// One glass card: the words, which scroll inside it when they don't fit, over the buttons, which always show.
    private func card(_ p: Page) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .vertical) {
                words(p)
                ScrollView { words(p) }.scrollBounceBehavior(.basedOnSize).scrollIndicators(.visible)
            }
            buttons(p).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 6)
        .instrumentGlass(in: .rect(cornerRadius: 30))    // one glass card
        .padding(.horizontal, 14)
    }

    private func words(_ p: Page) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(p.count.uppercased()).font(LaunchScreen.label).tracking(0.9).foregroundStyle(ControlStyle.muted)
                .accessibilityHidden(true)    // the dots say it
            Text(p.title).font(.title.bold()).foregroundStyle(ControlStyle.text).accessibilityAddTraits(.isHeader)
            Text(p.text).font(.callout).lineSpacing(2).foregroundStyle(ControlStyle.muted)
            dots(p).frame(maxWidth: .infinity).padding(.vertical, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Next 56 pt tall and Skip a 48 pt target, at the bottom of the card where the thumb is.
    private func buttons(_ p: Page) -> some View {
        VStack(spacing: 4) {
            Button(action: p.next.map { n in { go(n) } } ?? allow) {
                Text(p.next == nil ? Self.key : Self.next).font(.title3.weight(.semibold)).foregroundStyle(Color.onAmber)
                    .multilineTextAlignment(.center).padding(.horizontal, 12).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(SettingsStyle.lit(.rect(cornerRadius: 24)))
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if p.next != nil {
                Button { go(.camera) } label: {
                    Text(Self.skip).font(.body.weight(.semibold)).foregroundStyle(ControlStyle.text)
                        .multilineTextAlignment(.center).padding(.vertical, 6)
                        .frame(maxWidth: .infinity, minHeight: 48).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Goes to the camera permission")
            } else {
                Text(Self.note.uppercased()).font(LaunchScreen.label).tracking(0.9).foregroundStyle(ControlStyle.muted)
                    .multilineTextAlignment(.center).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
        }
    }

    /// Glass page dots; the current one an amber capsule.
    private func dots(_ p: Page) -> some View {
        HStack(spacing: 7) {
            ForEach(Page.allCases) { d in
                Capsule().fill(d == p ? Color.amber : ControlStyle.muted).frame(width: d == p ? 22 : 8, height: 8)
            }
        }
        .padding(.vertical, 8).padding(.horizontal, 12)
        .instrumentGlass(in: Capsule())
        .accessibilityElement()
        .accessibilityLabel("Page \(p.rawValue + 1) of \(Page.allCases.count)")
    }

    @ViewBuilder private func illustration(_ p: Page) -> some View {
        switch p {
        case .ring: ring
        case .lens: lens
        case .camera:
            Image(systemName: "camera").font(.system(size: 58, weight: .medium)).foregroundStyle(.white)
                .frame(width: 180, height: 180)
                .background(Circle().fill(.white.opacity(0.22)))
                .overlay(Circle().strokeBorder(.white.opacity(0.6), lineWidth: 1))
        }
    }

    /// The glass ring with its ticks, the index and an amber arrow showing the turn (the mockup's 300 × 220 drawing).
    private var ring: some View {
        Canvas { ctx, _ in
            var arc = Path()
            arc.addArc(center: CGPoint(x: 150, y: 272.11), radius: 140, startAngle: .degrees(-149.04), endAngle: .degrees(-30.96), clockwise: false)
            ctx.stroke(arc, with: .color(.white.opacity(0.28)), lineWidth: 34)
            var ticks = Path()
            for t in Self.ticks {
                ticks.move(to: CGPoint(x: t.0, y: t.1))
                ticks.addLine(to: CGPoint(x: t.2, y: t.3))
            }
            ctx.stroke(ticks, with: .color(.white), lineWidth: 1.5)
            var arrow = Path()
            arrow.move(to: CGPoint(x: 95, y: 70))
            arrow.addQuadCurve(to: CGPoint(x: 205, y: 70), control: CGPoint(x: 150, y: 40))
            arrow.addLines([CGPoint(x: 198, y: 58), CGPoint(x: 207, y: 71), CGPoint(x: 192, y: 74)])   // a new subpath: the head
            ctx.stroke(arrow, with: .color(.amber), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            ctx.fill(Landscape.polygon([(150, 82), (143, 72), (157, 72)]), with: .color(.amber))
        }
        .frame(width: 300, height: 220)
    }

    private static let ticks: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
        (44.3, 153.0, 56.5, 160.0), (56.5, 135.6, 67.3, 144.6), (71.6, 120.5, 80.6, 131.3), (89.0, 108.3, 96.0, 120.5),
        (108.3, 99.4, 113.1, 112.5), (128.8, 93.9, 131.2, 107.6), (150.0, 92.0, 150.0, 106.0), (171.2, 93.9, 168.8, 107.6),
        (191.7, 99.4, 186.9, 112.5), (211.0, 108.3, 204.0, 120.5), (228.4, 120.5, 219.4, 131.3), (243.5, 135.6, 232.7, 144.6),
        (255.7, 153.0, 243.5, 160.0),
    ]

    /// The lens bead: the scene's centre magnified three times under curved glass.
    private var lens: some View {
        VStack(spacing: 8) {
            lensLabel(Self.lensRest)
            ZStack {
                Landscape(sunX: 200).frame(width: 450, height: 450)
                Circle().fill(RadialGradient(stops: [.init(color: .white.opacity(0.5), location: 0),
                                                     .init(color: .white.opacity(0.08), location: 0.45),
                                                     .init(color: .white.opacity(0.18), location: 1)],
                                             center: UnitPoint(x: 0.35, y: 0.25), startRadius: 0, endRadius: 149))
                Ellipse().fill(.white.opacity(0.35)).frame(width: 69, height: 33).blur(radius: 2)
                    .rotationEffect(.degrees(-20)).offset(x: -13.5, y: -46.5)
                Circle().strokeBorder(.white.opacity(0.55), lineWidth: 1)
            }
            .frame(width: 150, height: 150)
            .clipShape(Circle())
            lensLabel(Self.lensPress)
        }
    }

    private func lensLabel(_ s: String) -> some View {
        Text(s.uppercased()).font(LaunchScreen.label).tracking(0.9).foregroundStyle(.white)
            .shadow(color: .black.opacity(0.6), radius: 1.5, y: 1)
    }

    private func go(_ p: Page) {
        withAnimation(reduceMotion ? nil : .default) { page = p }
    }

    /// Asked whatever the answer; the feed's own states handle allowed and refused.
    private func allow() {
        AVCaptureDevice.requestAccess(for: .video) { _ in
            DispatchQueue.main.async { Preferences.firstRunDone = true; onDone() }
        }
    }
}
