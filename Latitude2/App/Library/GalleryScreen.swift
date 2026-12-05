import LatitudeKit
import SwiftUI
import UIKit

/// Where the gallery's stack can go.
enum GalleryRoute: Hashable {
    case rolls
    case roll(UUID)
    case frame(roll: UUID, frame: UUID)
}

/// The gallery: the newest roll as a contact sheet, older rolls one tap away.
struct GalleryScreen: View {
    private let model: GalleryModel, images: FrameImages, darkroom: Darkroom, onClose: () -> Void
    @State private var path: [GalleryRoute] = []

    /// `start`: a place to open on top of the contact sheet, such as the frame just taken.
    init(model: GalleryModel, images: FrameImages, darkroom: Darkroom, start: GalleryRoute? = nil, onClose: @escaping () -> Void) {
        _path = State(initialValue: start.map { [$0] } ?? [])
        self.model = model; self.images = images; self.darkroom = darkroom; self.onClose = onClose
    }

    var body: some View {
        NavigationStack(path: $path) {
            RollView(model: model, images: images, darkroom: darkroom, rollID: nil, onBack: onClose,
                     onRolls: model.rolls.isEmpty ? nil : { path.append(.rolls) })
                .navigationDestination(for: GalleryRoute.self) { route in
                    switch route {
                    case .rolls: RollsList(model: model, images: images, onBack: back)
                    case .roll(let id): RollView(model: model, images: images, darkroom: darkroom, rollID: id, onBack: back)
                    case .frame(let roll, let frame):
                        FrameViewer(model: model, images: images, darkroom: darkroom, rollID: roll, start: frame)
                    }
                }
                .background(SwipeBack())
        }
        .task { await model.follow() }
    }

    private func back() { if !path.isEmpty { path.removeLast() } }

    /// Frames across: four on a phone, six on the open Duo or wider.
    static func columns(width: CGFloat) -> Int { width < 600 ? 4 : 6 }
}

/// The gallery's look, from the mockup.
enum GalleryStyle {
    static let background = Color(light: 0xE9EEF4, dark: 0x05070A)
    static let plate = ControlStyle.plate
    static let text = ControlStyle.text
    static let labelColour = ControlStyle.muted
    static let quietColour = ControlStyle.muted
    static let label = Font.system(.caption2, design: .monospaced).weight(.semibold)   // 11 pt, scaling with Dynamic Type
    static let title = Font.largeTitle.bold()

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
        layout { content }.padding(.vertical, type >= .accessibility3 ? 8 : 0)
    }
}

/// A round glass key with a symbol, as the camera's tool buttons are.
struct GlassSymbolButton: View {
    let symbol: String, label: String
    var hint = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44)
        }
        .foregroundStyle(ControlStyle.text)
        .instrumentGlass(in: .circle, interactive: true)
        .accessibilityLabel(label)
        .accessibilityHint(hint)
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
                GlassSymbolButton(symbol: "chevron.left", label: backLabel, action: back)
                Spacer(minLength: 0)
                trailing
            }
            centre
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}

/// A developed frame on a dark plate in the frame's own 3:4 shape; a frame that cannot be developed shows a plain symbol.
struct FrameThumb: View {
    let negative: Negative, images: FrameImages
    var corner: CGFloat = 6
    @Environment(\.displayScale) private var scale
    @State private var height: CGFloat = 0
    @State private var image: CGImage?
    @State private var failed = false

    private struct Key: Hashable { let id: UUID, edge: Int, look: String?, source: Source }

    var body: some View {
        let edge = GalleryStyle.longEdge(points: height, scale: scale)
        let n = negative
        Rectangle()
            .fill(GalleryStyle.plate)
            .aspectRatio(3 / 4, contentMode: .fit)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFit().transition(.opacity)
                } else if failed {
                    Image(systemName: "photo").font(.system(size: 17)).foregroundStyle(GalleryStyle.quietColour)
                }
            }
            .clipShape(.rect(cornerRadius: corner))
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            // The recipe's digest and the chosen source are in the key, so a saved edit or a change of source redraws the picture when the gallery reloads.
            .task(id: Key(id: n.id, edge: edge, look: FrameImages.digest(n.recipe), source: Source.chosen(for: n))) {
                guard edge > 0 else { return }
                let developed = await images.image(n.id, recipe: n.recipe, source: Source.chosen(for: n), longEdge: edge)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.25)) { image = developed; failed = developed == nil }
            }
    }
}

/// The gallery and settings hide the navigation bar for their own glass bars, which turns off UIKit's swipe from the left edge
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
