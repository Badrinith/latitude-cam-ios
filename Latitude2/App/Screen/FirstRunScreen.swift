import AVFoundation
import LatitudeKit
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
            case .pro: "Pro: turn the rings"
            case .shutter: "Rest, then shoot"
            case .gallery: "Rolls and a darkroom"
            case .lenses: "Lenses, RAW and JPEG"
            case .duo: "Made for the Duo"
            case .camera: "Allow the camera"
            }
        }
        var text: String {
            switch self {
            case .films: "Each film is its own colour and grain. Tap the film cartridge by the shutter to see them all on your picture, then load one."
            case .pro: "Tap Pro for the aperture, shutter and ISO rings, and turn them with a thumb. A means the camera sets it. AF and WB beside the shutter bring up focus and white balance."
            case .shutter: "Rest a finger on the shutter to lock exposure and focus. Lift it to take the picture, or slide off to let it go."
            case .gallery: "Every frame is kept as a negative. Open your rolls to edit a frame, or develop it again with another film."
            case .lenses: "Tap a lens over the rings to change it; the last key turns to the front camera. Keep RAW, RAW + JPEG, JPEG or HEIF: choose in Menu."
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
    static let lensRest = "Rest to lock"
    static let lensPress = "Lift to shoot"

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
            .onChange(of: page) { ControlHaptics.shared.play(.fullStop) }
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
        .keyMetal(in: .rect(cornerRadius: 30))    // one glass card
        .padding(.horizontal, 14)
    }

    private func words(_ p: Page) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(p.title).font(Barrel.title(28)).foregroundStyle(ControlStyle.text).accessibilityAddTraits(.isHeader)
            Text(p.text).font(.callout).lineSpacing(2).foregroundStyle(ControlStyle.muted)
            dots(p).frame(maxWidth: .infinity).padding(.vertical, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Next, the app's lit capsule key across the card, and Skip a 48 pt target, at the bottom of the card where the thumb is. The last
    /// page asks for the camera, or where it has been asked already, starts.
    private func buttons(_ p: Page) -> some View {
        let n = next(p)
        return VStack(spacing: 4) {
            CapsuleKey(title: n != nil ? Self.next : p == .camera ? Self.key : Self.start, lit: true, fill: true,
                       action: n.map { n in { go(n) } } ?? finish)
            if n != nil {
                Button { if askCamera { go(.camera) } else { finish() } } label: {
                    Text(Self.skip).font(.body.weight(.semibold)).foregroundStyle(ControlStyle.text)
                        .multilineTextAlignment(.center).padding(.vertical, 6)
                        .frame(maxWidth: .infinity, minHeight: 48).contentShape(.rect)
                }
                .buttonStyle(PressStyle(click: .tick))
                .accessibilityHint(askCamera ? "Goes to the camera permission" : "Goes to the camera")
            } else {
                Text(Self.note).font(LaunchScreen.label).foregroundStyle(ControlStyle.muted)
                    .multilineTextAlignment(.center).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
        }
    }

    /// Glass page dots; the current one an amber capsule.
    private func dots(_ p: Page) -> some View {
        HStack(spacing: 7) {
            ForEach(pages) { d in
                Capsule().fill(d == p ? Color.amber : ControlStyle.muted).frame(width: d == p ? 22 : 8, height: 8)
            }
        }
        .padding(.vertical, 8).padding(.horizontal, 12)
        .keyMetal(in: Capsule())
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

    /// The camera's own three rings.
    private var ring: some View {
        VStack(spacing: 4) {
            RingFace(position: 2, marks: Self.marks(["1.4", "1.8", "2.8", "4", "5.6"], 1), look: RingLook(.aperture)).frame(height: 60)
            RingFace(position: 6, marks: Self.marks(["30", "60", "125", "250", "500"], 3), look: RingLook(.shutter)).frame(height: 60)
            RingFace(position: 6, marks: Self.marks(["100", "200", "400", "800", "1600"], 3), look: RingLook(.iso)).frame(height: 60)
        }
        .frame(width: 320, height: 220)
    }
    private static func marks(_ names: [String], _ minor: Int) -> [RingMark] {
        (0...((names.count - 1) * minor)).map { RingMark(at: Double($0), label: $0 % minor == 0 ? names[$0 / minor] : "", isMajor: $0 % minor == 0, tint: nil) }
    }

    /// The shutter button between what resting on it and lifting from it do.
    private var lens: some View {
        VStack(spacing: 14) {
            lensLabel(Self.lensRest)
            ShutterDish().frame(width: 132, height: 132).overlay(Circle().strokeBorder(Color.amber, lineWidth: 4))
            lensLabel(Self.lensPress)
        }
    }

    private func lensLabel(_ s: String) -> some View {
        Text(s).font(LaunchScreen.label).foregroundStyle(.white)
            .shadow(color: .black.opacity(0.6), radius: 1.5, y: 1)
    }

    private func go(_ p: Page) {
        withAnimation(Motion.of(Motion.slide, reduceMotion)) { page = p }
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

    /// Three cartridges from the rack, the middle one picked.
    private var films: some View {
        VStack(spacing: 8) {
            ForEach(["petal-160", "harvest-200", "slate-400"], id: \.self) { id in Cartridge(stock: FilmStock.stock(id: id), loaded: false, picked: id == "harvest-200") }
        }
        .frame(maxWidth: 340).padding(.horizontal, 24).frame(height: 220)
    }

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
                    Text(z).font(Barrel.din(19))
                        .foregroundStyle(lit ? Color.onAmber : .white)
                        .frame(width: 64, height: 64)
                        .background(Circle().fill(lit ? AnyShapeStyle(Color.amber) : AnyShapeStyle(.white.opacity(0.22))))
                        .overlay(Circle().strokeBorder(.white.opacity(lit ? 0 : 0.6), lineWidth: 1))
                }
            }
            HStack(spacing: 8) {
                ForEach(["RAW", "RAW + JPEG", "JPEG"], id: \.self) { f in
                    Text(f).font(LaunchScreen.label).foregroundStyle(.white)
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
            posture("Folded") { screen(width: 58, height: 84) }
            posture("Open") {
                screen(width: 128, height: 90)
                    .overlay(Rectangle().fill(.white.opacity(0.4)).frame(width: 1))     // the fold
            }
            posture("Half open") {
                VStack(spacing: 3) {
                    screen(width: 70, height: 46)
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.black.opacity(0.35))
                        .overlay(alignment: .bottomTrailing) {
                            Circle().fill(Color.amber).frame(width: 26, height: 26).offset(x: 6, y: 6)   // the shutter, by the thumb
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
            Text(name).font(LaunchScreen.label).foregroundStyle(.white).shadow(color: .black.opacity(0.6), radius: 1.5, y: 1)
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
