import AVFoundation
import SwiftUI

/// The tour, shown once to a new user (and again when Settings replays it): a swipeable page for each of the camera's main features
/// on the launch landscape, each a glass card, ending on the camera permission where it has not been asked. The camera screen holds the
/// feed until it closes; its walkthrough of the buttons follows.
struct FirstRunScreen: View {
    enum Page: Int, CaseIterable, Identifiable {
        case films, pro, shutter, gallery, lenses, duo, camera

        var id: Int { rawValue }
        var title: String {
            switch self {
            case .films: "Load a film"
            case .pro: "Pro: turn the ring"
            case .shutter: "Rest, then press the lens"
            case .gallery: "Rolls and a darkroom"
            case .lenses: "Lenses, RAW and JPEG"
            case .duo: "Made for the Duo"
            case .camera: "Allow the camera"
            }
        }
        var text: String {
            switch self {
            case .films: "Each film is its own colour and grain. Swipe across the picture, or along the film rail, to change it; tap the rail to see them all."
            case .pro: "Tap PRO for the manual controls. Tap a key — speed, ISO, aperture, focus or white balance — then turn the glass ring. It ticks each third of a stop."
            case .shutter: "Resting a finger locks exposure and focus. Press to take the picture. The lens shows the centre, magnified."
            case .gallery: "Every frame is kept as a negative. Open your rolls to edit a frame, or develop it again with another film."
            case .lenses: "Tap the lens key to change lens; touch and hold for the front camera. Keep RAW, RAW + JPEG, JPEG or HEIF: choose in Settings."
            case .duo: "Open, the viewfinder fills the screen. Half open like a laptop, the picture is on top and the controls below. In Settings, show the viewfinder on the front screen for the people you photograph."
            case .camera: "Film-Prograph needs the camera to take pictures. There is no account, and your photos stay on this iPhone."
            }
        }
    }

    static let next = "Next"
    static let skip = "Skip"
    static let key = "Allow camera"
    static let start = "Start shooting"
    static let note = "One payment. No subscription."
    static let lensRest = "Rest · locks"
    static let lensPress = "Press · shoots"

    /// Until it has been seen, or Settings asks for it again.
    static func shouldShow(done: Bool) -> Bool { !done }

    /// The pages: the Duo's only on a foldable, the permission only while the camera has not been asked.
    static func pages(duo: Bool, askCamera: Bool) -> [Page] {
        Page.allCases.filter { ($0 != .duo || duo) && ($0 != .camera || askCamera) }
    }

    let onDone: () -> Void
    @State private var page = Page.films
    @State private var duo = false
    private let askCamera = AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    private var pages: [Page] { Self.pages(duo: duo, askCamera: askCamera) }
    private func next(_ p: Page) -> Page? { pages.firstIndex(of: p).flatMap { pages.indices.contains($0 + 1) ? pages[$0 + 1] : nil } }

    var body: some View {
        FoldSplit { split in
            TabView(selection: $page) {
                ForEach(pages) { p in content(p, split: split).tag(p) }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .background { Landscape().ignoresSafeArea() }
        .modifier(FoldableReader(foldable: $duo))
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
                        illustration(p).frame(height: 240).padding(.top, 24)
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
            Text(count(p)).font(LaunchScreen.label).tracking(0.9).foregroundStyle(ControlStyle.muted)
                .accessibilityHidden(true)    // the dots say it
            Text(p.title).font(.title.bold()).foregroundStyle(ControlStyle.text).accessibilityAddTraits(.isHeader)
            Text(p.text).font(.callout).lineSpacing(2).foregroundStyle(ControlStyle.muted)
            dots(p).frame(maxWidth: .infinity).padding(.vertical, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Next 56 pt tall and Skip a 48 pt target, at the bottom of the card where the thumb is. The last page asks for the camera, or
    /// where it has been asked already, starts.
    private func buttons(_ p: Page) -> some View {
        let n = next(p)
        return VStack(spacing: 4) {
            Button(action: n.map { n in { go(n) } } ?? finish) {
                Text(n != nil ? Self.next : p == .camera ? Self.key : Self.start).font(.title3.weight(.semibold)).foregroundStyle(Color.onAmber)
                    .multilineTextAlignment(.center).padding(.horizontal, 12).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(SettingsStyle.lit(.rect(cornerRadius: 24)))
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if n != nil {
                Button { if askCamera { go(.camera) } else { finish() } } label: {
                    Text(Self.skip).font(.body.weight(.semibold)).foregroundStyle(ControlStyle.text)
                        .multilineTextAlignment(.center).padding(.vertical, 6)
                        .frame(maxWidth: .infinity, minHeight: 48).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint(askCamera ? "Goes to the camera permission" : "Goes to the camera")
            } else {
                Text(Self.note.uppercased()).font(LaunchScreen.label).tracking(0.9).foregroundStyle(ControlStyle.muted)
                    .multilineTextAlignment(.center).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
        }
    }

    /// "2 OF 6", of the pages shown.
    private func count(_ p: Page) -> String { "\((pages.firstIndex(of: p) ?? 0) + 1) OF \(pages.count)" }

    /// Glass page dots; the current one an amber capsule.
    private func dots(_ p: Page) -> some View {
        HStack(spacing: 7) {
            ForEach(pages) { d in
                Capsule().fill(d == p ? Color.amber : ControlStyle.muted).frame(width: d == p ? 22 : 8, height: 8)
            }
        }
        .padding(.vertical, 8).padding(.horizontal, 12)
        .instrumentGlass(in: Capsule())
        .accessibilityElement()
        .accessibilityLabel("Page \((pages.firstIndex(of: p) ?? 0) + 1) of \(pages.count)")
    }

    @ViewBuilder private func illustration(_ p: Page) -> some View {
        switch p {
        case .films: films
        case .pro: ring
        case .shutter: lens
        case .gallery: rolls
        case .lenses: lenses
        case .duo: postures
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

    /// The camera is asked whatever the answer (the feed's own states handle allowed and refused); where it was asked before, the tour
    /// just closes.
    private func finish() {
        guard askCamera else { Preferences.firstRunDone = true; onDone(); return }
        AVCaptureDevice.requestAccess(for: .video) { _ in
            DispatchQueue.main.async { Preferences.firstRunDone = true; onDone() }
        }
    }

    // MARK: - The drawings on the landscape

    /// Three frames of the same scene in three films, the middle one loaded, with the swipe between them.
    private var films: some View {
        VStack(spacing: 18) {
            HStack(alignment: .center, spacing: 10) {
                ForEach(Self.looks.indices, id: \.self) { i in
                    let look = Self.looks[i], lit = i == 1
                    Landscape(sunX: 200)
                        .saturation(look.saturation).hueRotation(.degrees(look.hue)).contrast(look.contrast)
                        .frame(width: lit ? 112 : 84, height: lit ? 150 : 112)
                        .clipShape(.rect(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(lit ? Color.amber : .white.opacity(0.5), lineWidth: lit ? 2.5 : 1))
                        .overlay(alignment: .bottom) {
                            Text(look.name).font(LaunchScreen.label).tracking(0.9).foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.6), radius: 1.5, y: 1).padding(.bottom, 8)
                        }
                }
            }
            HStack(spacing: 10) {
                Image(systemName: "chevron.left")
                Capsule().fill(Color.amber).frame(width: 60, height: 3)
                Image(systemName: "chevron.right")
            }
            .font(.system(size: 14, weight: .bold)).foregroundStyle(Color.amber)
        }
        .frame(height: 220)
    }

    private static let looks: [(name: String, saturation: Double, hue: Double, contrast: Double)] = [
        ("SLATE", 0, 0, 1.15), ("HARVEST", 1.15, 0, 1.05), ("GLACIER", 0.85, -12, 1.2),
    ]

    /// A contact sheet: six frames of the roll, one lifted out to develop again.
    private var rolls: some View {
        let tints: [(saturation: Double, hue: Double)] = [(0, 0), (1.1, 0), (0.7, -15), (1, 10), (0, 0), (1.2, 5)]
        return Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(0..<2, id: \.self) { row in
                GridRow {
                    ForEach(0..<3, id: \.self) { col in
                        let i = row * 3 + col, lit = i == 1
                        Landscape(sunX: 150 + CGFloat(i) * 30)
                            .saturation(tints[i].saturation).hueRotation(.degrees(tints[i].hue))
                            .frame(width: 78, height: 58)
                            .clipShape(.rect(cornerRadius: 6, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(lit ? Color.amber : .white.opacity(0.45), lineWidth: lit ? 2.5 : 1))
                            .scaleEffect(lit ? 1.14 : 1)
                            .zIndex(lit ? 1 : 0)
                    }
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.black.opacity(0.28)))
        .frame(height: 220)
    }

    /// The lens keys, the wide lit, over the formats a shot can keep.
    private var lenses: some View {
        VStack(spacing: 22) {
            HStack(spacing: 14) {
                ForEach(["0.5×", "1×", "2×"], id: \.self) { z in
                    let lit = z == "1×"
                    Text(z).font(.system(size: 17, weight: .bold, design: .monospaced))
                        .foregroundStyle(lit ? Color.onAmber : .white)
                        .frame(width: 64, height: 64)
                        .background(Circle().fill(lit ? AnyShapeStyle(Color.amber) : AnyShapeStyle(.white.opacity(0.22))))
                        .overlay(Circle().strokeBorder(.white.opacity(lit ? 0 : 0.6), lineWidth: 1))
                }
            }
            HStack(spacing: 8) {
                ForEach(["RAW", "RAW + JPEG", "JPEG"], id: \.self) { f in
                    Text(f).font(LaunchScreen.label).tracking(0.9).foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(Capsule().fill(.black.opacity(0.3)))
                        .overlay(Capsule().strokeBorder(.white.opacity(0.5), lineWidth: 1))
                }
            }
        }
        .frame(height: 220)
    }

    /// The Duo three ways: folded; open, the picture across both screens; half open, the picture on top and the dial below.
    private var postures: some View {
        HStack(alignment: .bottom, spacing: 20) {
            posture("FOLDED") { screen(width: 58, height: 84) }
            posture("OPEN") {
                screen(width: 128, height: 90)
                    .overlay(Rectangle().fill(.white.opacity(0.4)).frame(width: 1))     // the fold
            }
            posture("HALF OPEN") {
                VStack(spacing: 3) {
                    screen(width: 70, height: 46)
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.black.opacity(0.35))
                        .overlay(alignment: .bottomTrailing) {
                            Circle().fill(Color.amber).frame(width: 26, height: 26).offset(x: 6, y: 6)   // the dial, from the corner
                        }
                        .clipShape(.rect(cornerRadius: 9, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.white.opacity(0.7), lineWidth: 1.5))
                        .frame(width: 70, height: 40)
                }
            }
        }
        .frame(height: 220)
    }

    private func posture<C: View>(_ name: String, @ViewBuilder _ glyph: () -> C) -> some View {
        VStack(spacing: 10) {
            glyph()
            Text(name).font(LaunchScreen.label).tracking(0.9).foregroundStyle(.white).shadow(color: .black.opacity(0.6), radius: 1.5, y: 1)
        }
    }

    private func screen(width: CGFloat, height: CGFloat) -> some View {
        Landscape(sunX: 200).frame(width: width, height: height)
            .clipShape(.rect(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.white.opacity(0.7), lineWidth: 1.5))
    }
}

/// True on a foldable (one that reports a hinge, whatever its posture); false on a phone and before iOS 27.1.
private struct FoldableReader: ViewModifier {
    @Binding var foldable: Bool
    func body(content: Content) -> some View {
        if #available(iOS 27.1, *) {
            content.onHingeChange { _, new in foldable = new.hinge != nil }
        } else {
            content
        }
    }
}
