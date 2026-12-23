import LatitudeKit
import SwiftUI
import UIKit

/// Where the gallery's stack can go.
enum GalleryRoute: Hashable {
    case roll(UUID)
    case frame(roll: UUID, frame: UUID)
    case negative(UUID)
    case clip(String)
}

/// The gallery: every roll as a card, a roll as a contact sheet, one frame full size, and that frame's negative.
struct GalleryScreen: View {
    private let model: GalleryModel, images: FrameImages, darkroom: Darkroom, onClose: () -> Void
    private let onSettings: (() -> Void)?
    @State private var path: [GalleryRoute] = []
    @Namespace private var pages
    @Environment(\.feel) private var feel

    /// `onSettings`: shows the Settings key on the rolls; it is left out without one.
    /// `start`: a place to open on top of the rolls, such as the frame just taken.
    init(model: GalleryModel, images: FrameImages, darkroom: Darkroom, start: GalleryRoute? = nil, onSettings: (() -> Void)? = nil, onClose: @escaping () -> Void) {
        self.onSettings = onSettings
        _path = State(initialValue: Self.path(to: start))
        self.model = model; self.images = images; self.darkroom = darkroom; self.onClose = onClose
    }

    /// The stack for a start: a frame opens with its roll under it, so back goes to the roll's contact sheet.
    static func path(to start: GalleryRoute?) -> [GalleryRoute] {
        guard let start else { return [] }
        if case .frame(let roll, _) = start { return [.roll(roll), start] }
        return [start]
    }

    var body: some View {
        NavigationStack(path: $path) {
            RollsList(model: model, images: images, darkroom: darkroom, onCamera: onClose, onSettings: onSettings)
                .navigationDestination(for: GalleryRoute.self) { route in
                    switch route {
                    case .roll(let id): RollView(model: model, images: images, darkroom: darkroom, rollID: id, onBack: back).grows(from: id)
                    case .frame(let roll, let frame):
                        FrameViewer(model: model, images: images, darkroom: darkroom, rollID: roll, start: frame)
                    case .negative(let id): NegativeSheet(model: model, id: id).grows(from: "negative")
                    case .clip(let id): ClipViewer(model: model, start: id)
                    }
                }
                .background(SwipeBack())
        }
        .environment(\.pages, pages).environment(\.toCamera, onClose)
        .onChange(of: path.count) { was, now in if now < was { feel(.lockBump) } }       // a page put back, by its key or by a swipe
        .task { await model.follow() }
        #if DEBUG
        // LAT2_GALLERY=roll, frame, clips, clip or clipedit (debug builds): opens the newest roll, its fifth frame, the clips, the newest one or its editor, once the rolls are loaded, for screenshots.
        .task(id: model.rolls.first?.id) {
            guard path.isEmpty, let roll = model.rolls.first, let to = ProcessInfo.processInfo.environment["LAT2_GALLERY"] else { return }
            if to == "clips" { model.showsClips = true }
            if to == "clip" || to == "clipedit" { model.showsClips = true; await model.loadClips(); if let c = model.clips.first { path = [.clip(c.id)] } }
            if to == "roll" { path = [.roll(roll.id)] }
            if to == "frame" { path = Self.path(to: .frame(roll: roll.id, frame: roll.frames[min(4, roll.frames.count - 1)].id)) }
        }
        #endif
    }

    private func back() { if !path.isEmpty { path.removeLast() } }

    /// Frames across a contact sheet: three on a phone, five on the open Duo or wider.
    static func columns(width: CGFloat) -> Int { width < 600 ? 3 : 5 }
    /// Roll cards across: two on a phone, four on the open Duo or wider.
    /// Accessibility text sizes get half the columns, so a card's caption has room and nothing is cut off.
    static func rollColumns(width: CGFloat, large: Bool = false) -> Int { (width < 600 ? 2 : 4) / (large ? 2 : 1) }
}

/// The gallery's look, from the mockup.
enum GalleryStyle {
    static let background = Color(hex: 0x050505)
    static let plate = ControlStyle.plate
    static let text = ControlStyle.text
    static let labelColour = ControlStyle.muted
    static let quietColour = ControlStyle.muted
    static let label = Font.footnote.weight(.medium)
    static let title = Barrel.title(26)
    /// A pushed page's and a sheet's title.
    static let pageTitle = Barrel.title(21)

    /// Pixels for a picture shown `points` tall, rounded up to a multiple of 64 so similar sizes share one cached develop.
    static func longEdge(points: CGFloat, scale: CGFloat) -> Int {
        guard points > 0, scale > 0 else { return 0 }
        return Int((points * scale / 64).rounded(.up)) * 64
    }
}

extension Text {
    /// Every small label: SF in sentence case, one size and one grey.
    func galleryLabel(_ colour: Color = GalleryStyle.labelColour) -> some View {
        font(GalleryStyle.label).foregroundStyle(colour)
    }
}

/// A label and its value side by side; at AX3 and above the value moves under its label, so neither is cut short.
struct RowStack<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let layout = type >= .accessibility3 ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        layout { content }.frame(maxWidth: type >= .accessibility3 ? .infinity : nil, alignment: .leading).padding(.vertical, type >= .accessibility3 ? 8 : 0)
    }
}

/// Every back, close and bar key: a 26 pt mark on a 48 pt metal circle, the same everywhere, easy to see and to hit.
struct BarGlyph: View {
    static let size = ControlStyle.keySide     // every round key in the app is the camera's tool size
    /// Beside a page's 16 pt margin, so the 24 pt mark, not the clear circle round it, lines up with the titles and plates below.
    static let inset: CGFloat = 10, margin = 16 - inset
    let symbol: Mark, label: String
    var hint = ""
    var bin: BinRun?        // the bin that deleted pictures run into
    let action: () -> Void
    @Environment(\.sideStrip) private var strip
    @Environment(\.isEnabled) private var enabled
    @Environment(\.feel) private var feel

    var body: some View {
        // On the Duo the key goes to the side strip (SideStripHost); here it leaves nothing.
        if strip {
            Color.clear.frame(width: 0, height: 0)
                .preference(key: StripKeys.self, value: [StripKey(id: symbol.rawValue + label, symbol: symbol, label: label, hint: hint, enabled: enabled, bin: bin, action: action)])
        } else {
            key
        }
    }

    private var key: some View {
        Button(action: action) { Self.face(symbol, bin: bin) }
        .buttonStyle(PressStyle(onPress: { feel(.keyClick) }))
        .frame(width: Self.size, height: Self.size)
        .opacity(enabled ? 1 : 0.38)     // as the side strip draws a key that can't be used now
        .accessibilityLabel(label)
        .accessibilityHint(hint)
    }

    /// The glyph in its circle, for a key that is not a plain button (a menu, a hold); give it the glass itself.
    static func face(_ symbol: Mark, bin: BinRun? = nil) -> some View {
        Group { if let bin { BinFace(run: bin) } else { CameraMark(symbol) } }.frame(width: size, height: size).contentShape(.circle)
    }
}

extension EnvironmentValues {
    /// Straight to the camera, from however deep in the gallery.
    @Entry var toCamera: (() -> Void)? = nil
}

/// A gallery page's way out: the arrow goes back one page, the camera beside it all the way.
struct BackKeys: View {
    let label: String, back: () -> Void
    @Environment(\.toCamera) private var toCamera

    var body: some View {
        BarGlyph(symbol: .back, label: label, action: back)
        if let toCamera { BarGlyph(symbol: .camera, label: "Camera", hint: "Leaves the gallery.", action: toCamera) }
    }
}

/// A pushed page's header: back on the left, a title with its caption, something on the right.
struct PageHeader<Trailing: View>: View {
    let title: String, caption: String, backLabel: String, back: () -> Void
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            BarGlyph(symbol: .back, label: backLabel, action: back)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(GalleryStyle.pageTitle).foregroundStyle(ControlStyle.text).lineLimit(2).minimumScaleFactor(0.7)
                if !caption.isEmpty { Text(caption).galleryLabel().lineLimit(3).minimumScaleFactor(0.7) }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, BarGlyph.margin).padding(.vertical, 4)
    }
}

/// The gallery's top bar: back on the left, something in the middle, something on the right.
struct GalleryBar<Centre: View, Trailing: View>: View {
    let backLabel: String, back: () -> Void
    @ViewBuilder var centre: Centre
    @ViewBuilder var trailing: Trailing

    var body: some View {
        ZStack {
            HStack {
                BarGlyph(symbol: .back, label: backLabel, action: back)
                Spacer(minLength: 0)
                trailing
            }
            centre
        }
        .padding(.horizontal, BarGlyph.margin)
        .padding(.vertical, 4)
    }
}

/// The lost-highlights mark: a disc striped in the clip colour and white, ringed in white.
struct ClipDot: View {
    var size: CGFloat = 16
    var ringed = true

    var body: some View {
        Canvas { ctx, s in
            ctx.fill(Path(CGRect(origin: .zero, size: s)), with: .color(.white))
            // 3 pt red, 2 pt white, at 135 degrees.
            var stripes = Path(), x: CGFloat = -s.height
            while x < s.width { stripes.addRect(CGRect(x: x, y: 0, width: 3, height: s.height * 2)); x += 5 }
            ctx.rotate(by: .degrees(45))
            ctx.fill(stripes.offsetBy(dx: 0, dy: -s.height), with: .color(.red))
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .overlay { if ringed { Circle().strokeBorder(.white, lineWidth: 1.5) } }
        .accessibilityHidden(true)
    }
}

/// A small badge, in four kinds.
struct Badge: View {
    enum Kind { case plain, lit, outline, clip }
    let text: String
    var kind = Kind.plain
    var symbol: Mark?
    var clipDot = false

    var body: some View {
        HStack(spacing: 5) {
            if clipDot { ClipDot(size: 12, ringed: false) }
            if let symbol { CameraMark(symbol, size: 12) }
            Text(text).font(.caption.weight(.semibold))
        }
        .foregroundStyle(kind == .lit ? Color.onAccent : kind == .outline ? ControlStyle.muted : ControlStyle.text)
        .padding(.horizontal, 9).padding(.vertical, 6)
        .background {
            let shape = RoundedRectangle(cornerRadius: 9)
            switch kind {
            case .plain: shape.fill(ControlStyle.plateRaised)
            case .lit: shape.fill(Color.accentFill)
            case .outline: shape.strokeBorder(ControlStyle.muted, lineWidth: 1)
            case .clip: shape.strokeBorder(Color.red, lineWidth: 1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A screen with nothing to show yet: a glyph, a title, a sentence and the one thing to do about it.
struct EmptyState: View {
    let symbol: Mark, title: String, message: String, action: String
    var primary = true
    let perform: () -> Void
    var second: (title: String, perform: () -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CameraMark(symbol, size: 34).foregroundStyle(ControlStyle.muted)
                .accessibilityHidden(true)
            Text(title).font(.title2.bold()).foregroundStyle(ControlStyle.text).accessibilityAddTraits(.isHeader)
            Text(message).font(.subheadline).foregroundStyle(ControlStyle.muted).fixedSize(horizontal: false, vertical: true)
            CapsuleKey(title: action, lit: primary, fill: true, action: perform).padding(.top, 14)
            if let second { CapsuleKey(title: second.title, fill: true, action: second.perform) }
        }
        .padding(24)
        .frame(maxWidth: 360)
    }
}

/// A developed frame filling a plate of the mockup's 4:3 shape; a frame that cannot be developed shows a plain symbol.
struct FrameThumb: View {
    let negative: Negative, images: FrameImages
    var corner: CGFloat = 4
    @Environment(\.displayScale) private var scale
    @State private var width: CGFloat = 0
    @State private var image: CGImage?
    @State private var failed = false

    private struct Key: Hashable { let id: UUID, edge: Int, look: String?, source: Source }

    var body: some View {
        // Filled, an upright picture's long edge is the plate's width over 3:4.
        let edge = GalleryStyle.longEdge(points: width * 4 / 3, scale: scale)
        let n = negative
        Rectangle()
            .fill(GalleryStyle.plate)
            .aspectRatio(4 / 3, contentMode: .fit)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFill().transition(.opacity)
                } else if failed {
                    CameraMark(.photo, size: 20).foregroundStyle(GalleryStyle.quietColour)
                }
            }
            .clipShape(.rect(cornerRadius: corner))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            // The recipe's digest and the chosen source are in the key, so a saved edit or a change of source redraws the picture when the gallery reloads.
            .task(id: Key(id: n.id, edge: edge, look: FrameImages.digest(n.recipe), source: Source.chosen(for: n))) {
                guard edge > 0 else { return }
                let developed = await images.image(n.id, recipe: n.recipe, source: Source.chosen(for: n), longEdge: edge)
                guard !Task.isCancelled else { return }
                withAnimation(Motion.slide) { image = developed; failed = developed == nil }
            }
    }
}

/// The gallery and settings hide the navigation bar for their own bars, which turns off UIKit's swipe from the left edge
/// to go back. Put behind a stack's root page, this turns it on again in that stack only, never during a push or pop.
struct SwipeBack: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Probe { Probe() }
    func updateUIViewController(_ probe: Probe, context: Context) {}

    final class Probe: UIViewController, UIGestureRecognizerDelegate {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            navigationController?.interactivePopGestureRecognizer?.delegate = self   // held weakly; the root page outlives the stack's pushes
        }
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let nav = navigationController else { return false }
            return nav.viewControllers.count > 1 && nav.transitionCoordinator == nil
        }
    }
}
