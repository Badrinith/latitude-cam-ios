import AVFoundation
import LatitudeKit
import SwiftUI

/// The tour, shown once to a new user (and again when Settings replays it): a page for each of the app's features, where the
/// feature itself plays and can be tried, ending on the camera permission where it has not been asked. The camera screen holds the feed
/// until it closes.
struct FirstRunScreen: View {
    enum Page: Int, CaseIterable, Identifiable {
        case films, pro, auto, focus, shutter, timer, lenses, helpers, button, gallery, edit, areas, repair, looks, duo, help, camera

        var id: Int { rawValue }
        var title: String {
            switch self {
            case .films: "Load a film"
            case .pro: "The film is the camera"
            case .auto: "Or let it drive"
            case .focus: "Poke the duck"
            case .shutter: "Rest, then shoot"
            case .timer: "Run for it"
            case .lenses: "Step closer"
            case .helpers: "Cheat a little"
            case .button: "A button with ambitions"
            case .gallery: "Change your mind later"
            case .edit: "One dial, no panic"
            case .areas: "Only the duck"
            case .repair: "What crumb?"
            case .looks: "Steal your own look"
            case .duo: "Made for the Duo"
            case .help: "Lost? Ask the duck"
            case .camera: "Allow the camera"
            }
        }
        var text: String {
            switch self {
            case .films: "Tap the film key by the shutter, then slide. Each film comes in as three panes of glass, with its own colour and grain. The duck is Gerald. He models for bread."
            case .pro: "Tap a hole in the film’s edge to open its scale, or hold it and slide. Pull the film sideways for more, or up for everything. Yes, the holes are the buttons."
            case .auto: "Tap A and the camera sets everything, while you think about lunch. Tap A again and your own settings come back."
            case .focus: "Tap what should be sharp. Slide across the picture for lighter or darker. Gerald would like it known that he is ticklish."
            case .shutter: "Hold a finger on the shutter to lock light and focus. Lift to shoot, or slide off to let it go. Blinkers never see it coming."
            case .timer: "Timer gives you 3 or 10 seconds to waddle into the picture. Bracket takes three: darker, normal and lighter. One of them will be your good side."
            case .lenses: "Tap a lens round the shutter, or slide between them. At 8× you can see what Gerald really thinks of you. The flower is Macro, for things a few centimetres away."
            case .helpers: "Pull the film up for a grid and level, a histogram, stripes on what is too bright and red edges on what is sharp. The photo never tells."
            case .button: "Slide on Camera Control for zoom, light and film, and press it to shoot. Settings, Camera Control changes its job description."
            case .gallery: "Pull the film back to see what you took. Your negatives are always kept, so any frame can be developed again on another film. Regret is optional."
            case .edit: "Tap Edit, pick a tool and turn the dial. Swipe up or down on the photo for the next tool. Hold the photo to see how far you have come."
            case .areas: "Edit one part: a subject, an oval, a gradient, one colour, or whatever you paint. Everything else minds its own business."
            case .repair: "Find dust heals the specks by itself. Tap a spot and it was never there. Clone copies things, so one duck can become two. Please don’t tell Gerald."
            case .looks: "Save an edit as a look, put it on other photos or send it to a friend. Then export for the web, wide colour, HDR or print."
            case .duo: "Stand it half open like a laptop, or open it flat for the whole picture. The front screen can show people how they look, so they can stop asking."
            case .help: "Settings, Help guide has every feature with a moving example, and answers to the usual questions. This tour lives there too."
            case .camera: "Film-Prograph needs the camera to take pictures. There is no account, and your photos stay on this iPhone."
            }
        }
        var demo: Demo {
            switch self {
            case .films: .film
            case .pro: .edge
            case .auto: .auto
            case .focus: .focus
            case .shutter: .shutter
            case .timer: .timer
            case .lenses: .lens
            case .helpers: .helpers
            case .button: .button
            case .gallery: .roll
            case .edit: .edit(.first)
            case .areas: .edit(.areas)
            case .repair: .edit(.repair)
            case .looks: .look
            case .duo: .duo
            case .help: .ask
            case .camera: .mark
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

    /// The pages: the Duo's only on a foldable, the button's only on a phone that has it, the permission only while the camera has not been asked.
    static func pages(duo: Bool, askCamera: Bool, button: Bool = ButtonMode.hasButton) -> [Page] {
        Page.allCases.filter { ($0 != .duo || duo) && ($0 != .camera || askCamera) && ($0 != .button || button) }
    }

    /// The stage's black, the launch screen's own, so one opens onto the other.
    static let stage = Color("LaunchBlack")

    let onDone: () -> Void
    @State private var page = Page.films
    @State private var forward = true
    @State private var duo = false
    private let askCamera = AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    private var pages: [Page] { Self.pages(duo: duo, askCamera: askCamera) }
    private var index: Int { pages.firstIndex(of: page) ?? 0 }
    private var next: Page? { pages.indices.contains(index + 1) ? pages[index + 1] : nil }

    init(start: Page = .films, onDone: @escaping () -> Void) { _page = State(initialValue: start); self.onDone = onDone }

    var body: some View {
        FoldSplit { split in
            // On the open Duo the feature plays in the left pane and the words and keys stand in the right one, never across the fold.
            if let split {
                HStack(spacing: 0) {
                    demo.padding(28).frame(width: split)
                    VStack(spacing: 18) { Spacer(minLength: 0); words; foot }
                        .frame(maxWidth: 480).padding(.horizontal, 28).padding(.bottom, 12).frame(maxWidth: .infinity)
                }
            } else {
                VStack(spacing: 14) {
                    if typeSize.isAccessibilitySize {       // the largest words first; the example where it still fits
                        ViewThatFits(in: .vertical) {
                            VStack(spacing: 14) { demo.frame(minHeight: 220); copy.id(page).transition(turns) }
                            words
                        }
                    } else {
                        demo.padding(.top, 12).frame(minHeight: 150)
                        words.layoutPriority(1)
                    }
                    foot
                }
                .padding(.horizontal, 20).padding(.bottom, 4)
                .frame(maxHeight: .infinity, alignment: .bottom)      // without the demo the page still fills the screen
            }
        }
        .background { Self.stage.ignoresSafeArea().contentShape(.rect).gesture(swipe) }
        .modifier(FoldableReader(foldable: $duo))
        .modifier(LaunchSplash(onTour: true))            // the cover opens over the app's own splash at launch; this one keeps it on top
        .environment(\.colorScheme, .dark)   // it opens onto the viewfinder, which stays dark
        .onChange(of: page) { ControlHaptics.shared.play(.fullStop) }
    }

    /// A page comes from the side it lies on and leaves by the other.
    private var turns: AnyTransition { reduceMotion ? .opacity : .push(from: forward ? .trailing : .leading) }
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 24).onEnded { g in
            guard abs(g.translation.width) > abs(g.translation.height), abs(g.predictedEndTranslation.width) > 80 else { return }
            if g.translation.width < 0 { if let next { go(next) } } else if index > 0 { go(pages[index - 1]) }
        }
    }

    private var demo: some View {
        ZStack { TourDemo(demo: page.demo).id(page).transition(turns) }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityHidden(true)      // the words say it
    }

    private var words: some View {
        ZStack {
            ViewThatFits(in: .vertical) {
                copy
                ScrollView { copy }.scrollBounceBehavior(.basedOnSize)
            }
            .id(page).transition(turns)
        }
        .contentShape(.rect).gesture(swipe)
    }
    private var copy: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(page.title).font(Barrel.title(32)).foregroundStyle(ControlStyle.text).accessibilityAddTraits(.isHeader)
            Text(page.text).font(.body).foregroundStyle(ControlStyle.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Where the tour is, as a film that moves on a mark a page; then the main key and, under it, the way past.
    private var foot: some View {
        VStack(spacing: 8) {
            ScaleFace(position: Double(index), stops: pages.indices.map { Stop(label: "\($0 + 1)", value: 0, isWhole: true) }, item: .format, pitch: 52, words: true)
                .background(Film.base).frame(height: 46).clipShape(.rect(cornerRadius: 6))
                .animation(Motion.of(Motion.settle, reduceMotion), value: index)
                .contentShape(.rect).gesture(swipe)
                .accessibilityElement().accessibilityLabel("Page \(index + 1) of \(pages.count)")
                .accessibilityAdjustableAction { d in
                    if d == .increment, let next { go(next) } else if d == .decrement, index > 0 { go(pages[index - 1]) }
                }
            CapsuleKey(title: next != nil ? Self.next : page == .camera ? Self.key : Self.start, lit: true, fill: true) { if let next { go(next) } else { finish() } }
                .padding(.top, 6)
            ZStack {
                if next != nil {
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
        .fixedSize(horizontal: false, vertical: true)
    }

    private func go(_ p: Page) {
        forward = p.rawValue > page.rawValue
        // The side is set a moment before, or the leaving page would still go by the last one's.
        Task { withAnimation(Motion.of(Motion.slide, reduceMotion)) { page = p } }
    }

    /// The camera is asked whatever the answer (the feed's own states handle allowed and refused); where it was asked before, the tour
    /// just closes.
    private func finish() {
        guard askCamera else { Preferences.firstRunDone = true; onDone(); return }
        AVCaptureDevice.requestAccess(for: .video) { _ in
            DispatchQueue.main.async { Preferences.firstRunDone = true; onDone() }
        }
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
