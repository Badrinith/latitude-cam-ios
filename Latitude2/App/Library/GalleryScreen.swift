import LatitudeKit
import SwiftUI
import UIKit

/// Where the gallery's stack can go.
enum GalleryRoute: Hashable {
    case roll(UUID)
    case frame(roll: UUID, frame: UUID)
    case negative(UUID)
}

/// The gallery: every roll as a card, a roll as a contact sheet, one frame full size, and that frame's negative.
struct GalleryScreen: View {
    private let model: GalleryModel, images: FrameImages, darkroom: Darkroom, onClose: () -> Void
    private let onSettings: (() -> Void)?
    @State private var path: [GalleryRoute] = []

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
                    case .roll(let id): RollView(model: model, images: images, darkroom: darkroom, rollID: id, onBack: back)
                    case .frame(let roll, let frame):
                        FrameViewer(model: model, images: images, darkroom: darkroom, rollID: roll, start: frame)
                    case .negative(let id): NegativeSheet(model: model, id: id)
                    }
                }
                .background(SwipeBack())
        }
        .task { await model.follow() }
        #if DEBUG
        // LAT2_GALLERY=roll or frame (debug builds): opens the newest roll, or its fifth frame, once the rolls are loaded, for screenshots.
        .task(id: model.rolls.first?.id) {
            guard path.isEmpty, let roll = model.rolls.first, let to = ProcessInfo.processInfo.environment["LAT2_GALLERY"] else { return }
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
    static let background = Color(hex: 0x05070A)
    static let plate = ControlStyle.plate
    static let text = ControlStyle.text
    static let labelColour = ControlStyle.muted
    static let quietColour = ControlStyle.muted
    static let label = Font.system(.caption2, design: .monospaced).weight(.semibold)   // 11 pt, scaling with Dynamic Type
    static let title = Font.largeTitle.bold()
    /// A pushed page's title: 28 pt in the mockup, scaling with Dynamic Type.
    static let pageTitle = Font.title.bold()

    /// Pixels for a picture shown `points` tall, rounded up to a multiple of 64 so similar sizes share one cached develop.
    static func longEdge(points: CGFloat, scale: CGFloat) -> Int {
        guard points > 0, scale > 0 else { return 0 }
        return Int((points * scale / 64).rounded(.up)) * 64
    }
}

extension Text {
    /// The small monospaced capitals the mockup uses for every label.
    func galleryLabel(_ colour: Color = GalleryStyle.labelColour) -> some View {
        font(GalleryStyle.label).tracking(0.66).foregroundStyle(colour)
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

/// Every back, close and bar key: a 21 pt glyph on a 48 pt glass circle, the same everywhere, easy to see and to hit.
struct BarGlyph: View {
    static let size = CameraLayout.toolSide     // every round key in the app is the camera's tool size
    let symbol: String, label: String
    var hint = ""
    let action: () -> Void
    @Environment(\.sideStrip) private var strip
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        // On the Duo the key goes to the side strip (SideStripHost); here it leaves nothing.
        if strip {
            Color.clear.frame(width: 0, height: 0)
                .preference(key: StripKeys.self, value: [StripKey(id: symbol + label, symbol: symbol, label: label, hint: hint, enabled: enabled, action: action)])
        } else {
            key
        }
    }

    private var key: some View {
        Button(action: action) { Self.face(symbol) }
        .buttonStyle(.plain)
        .foregroundStyle(ControlStyle.text)
        .instrumentGlass(in: .circle, interactive: true)
        .opacity(enabled ? 1 : 0.38)     // as the side strip draws a key that can't be used now
        .accessibilityLabel(label)
        .accessibilityHint(hint)
    }

    /// The glyph in its circle, for a key that is not a plain button (a menu, a hold); give it the glass itself.
    static func face(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 22, weight: .semibold)).frame(width: size, height: size).contentShape(.circle)
    }
}

/// A pushed page's header: back on the left, a title with its caption, something on the right.
struct PageHeader<Trailing: View>: View {
    let title: String, caption: String, backLabel: String, back: () -> Void
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            BarGlyph(symbol: "chevron.left", label: backLabel, action: back)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(GalleryStyle.pageTitle).tracking(-0.56).foregroundStyle(ControlStyle.text).lineLimit(2).minimumScaleFactor(0.7)
                Text(caption).galleryLabel().lineLimit(3).minimumScaleFactor(0.7)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 12).padding(.vertical, 4)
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
                BarGlyph(symbol: "chevron.left", label: backLabel, action: back)
                Spacer(minLength: 0)
                trailing
            }
            centre
        }
        .padding(.horizontal, 12)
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

/// A small monospaced capital badge, in the mockup's four kinds.
struct Badge: View {
    enum Kind { case plain, lit, outline, clip }
    let text: String
    var kind = Kind.plain
    var symbol: String?
    var clipDot = false

    var body: some View {
        HStack(spacing: 5) {
            if clipDot { ClipDot(size: 12, ringed: false) }
            if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .bold)) }
            Text(text).font(.system(.caption2, design: .monospaced).weight(.bold)).tracking(0.66).textCase(.uppercase)
        }
        .foregroundStyle(kind == .lit ? Color.onAmber : kind == .outline ? ControlStyle.muted : ControlStyle.text)
        .padding(.horizontal, 9).padding(.vertical, 6)
        .background {
            let shape = RoundedRectangle(cornerRadius: 9)
            switch kind {
            case .plain: shape.fill(ControlStyle.plateRaised)
            case .lit: shape.fill(Color.amber)
            case .outline: shape.strokeBorder(ControlStyle.muted, lineWidth: 1)
            case .clip: shape.strokeBorder(Color.red, lineWidth: 1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A full-width capsule key: amber for the one thing to do next, a raised plate otherwise.
struct WideKey: View {
    let title: String
    var symbol: String?
    var primary = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol).font(.system(size: 16, weight: .semibold)) }
                Text(title).font(.body.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center)     // wraps at large text, never cut short
            }
            .foregroundStyle(primary ? Color.onAmber : ControlStyle.text)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background {
                if primary { SettingsStyle.lit(.capsule) } else { Capsule().fill(ControlStyle.plateRaised) }
            }
            .overlay { if primary { LitEdge(shape: Capsule()) } }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)     // a key stays a key at the largest sizes; its name still grows past xxxL
    }
}

/// A lit control's text-coloured edge under Increase Contrast.
struct LitEdge<S: InsettableShape>: View {
    let shape: S
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if contrast == .increased {
            shape.strokeBorder(ControlStyle.text, lineWidth: ControlStyle.contrastEdge).allowsHitTesting(false)
        }
    }
}

/// A screen with nothing to show yet: a glyph, a title, a sentence and the one thing to do about it.
struct EmptyState: View {
    let symbol: String, title: String, message: String, action: String
    var primary = true
    let perform: () -> Void
    var second: (title: String, perform: () -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 34, weight: .light)).foregroundStyle(ControlStyle.muted)
                .accessibilityHidden(true)
            Text(title).font(.title2.bold()).foregroundStyle(ControlStyle.text).accessibilityAddTraits(.isHeader)
            Text(message).font(.subheadline).foregroundStyle(ControlStyle.muted).fixedSize(horizontal: false, vertical: true)
            WideKey(title: action, primary: primary, action: perform).padding(.top, 14)
            if let second { WideKey(title: second.title, primary: false, action: second.perform) }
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
                    Image(systemName: "photo").font(.system(size: 17)).foregroundStyle(GalleryStyle.quietColour)
                }
            }
            .clipShape(.rect(cornerRadius: corner))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            // The recipe's digest and the chosen source are in the key, so a saved edit or a change of source redraws the picture when the gallery reloads.
            .task(id: Key(id: n.id, edge: edge, look: FrameImages.digest(n.recipe), source: Source.chosen(for: n))) {
                guard edge > 0 else { return }
                let developed = await images.image(n.id, recipe: n.recipe, source: Source.chosen(for: n), longEdge: edge)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.25)) { image = developed; failed = developed == nil }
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
