import LatitudeKit
import SwiftUI
import UIKit

/// One roll's frames full size: swipe between them, pinch to zoom, share, edit, see the negative, open in Photos or delete.
struct FrameViewer: View {
    private let model: GalleryModel, images: FrameImages, darkroom: Darkroom, rollID: UUID
    @State private var current: UUID?
    @State private var chrome = true
    @State private var exporting: ExportRequest?
    @State private var going: UUID?            // the frame Photos is asked about, or on its way out
    @State private var doomed: UUID?           // the frame the owner asked to delete, fixed when they asked
    @State private var bin = BinRun()
    @State private var pager = 0               // Reduce Motion: a new pager after a delete, or the system's slides to the next page
    @State private var editing: Negative?
    @State private var failure: String?
    @State private var right: CGFloat?          // where the open Duo's right pane starts
    @State private var details = false          // the info panel is out; it stays out from frame to frame
    @State private var showingNegative = false  // the open Duo: the negative in the right pane, the frame still beside it
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: GalleryModel, images: FrameImages, darkroom: Darkroom, rollID: UUID, start: UUID) {
        self.model = model; self.images = images; self.darkroom = darkroom; self.rollID = rollID
        _current = State(initialValue: start)
    }

    /// The index to show once the frame at `index` is gone: the one that took its place, the last at the end; nil when none are left.
    static func clamp(_ index: Int, count: Int) -> Int? {
        count == 0 ? nil : min(max(index, 0), count - 1)
    }

    static func deleteTitle(frame number: Int) -> String { "Delete Frame \(String(format: "%02d", number))?" }
    /// Said when Photos has no copy to ask about, or can't be reached.
    static func deleteMessage(photosOff: Bool = false, imported: Bool = false) -> String {
        if photosOff { return "Photos access is off, so the copy there stays. The negative here is removed for good." }
        return imported ? "Film-Prograph's copy is removed. " + SettingsScreen.originalStays : "This frame is not in Photos. Deleting it removes it for good."
    }

    static func position(_ number: Int, of count: Int) -> String { "\(number) of \(count)" }

    /// The film and how strongly it is applied: "Harvest 200, 80%".
    static func filmBadge(_ film: FilmSetting) -> String {
        "\(FilmStock.stock(id: film.stockID).name), \(Int((min(max(film.strength, 0), 1) * 100).rounded()))%"
    }

    /// "3 Dec 2026, 18:42".
    static func dateLine(_ date: Date, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = locale; f.timeZone = timeZone; f.dateFormat = "d MMM yyyy, HH:mm"
        return f.string(from: date)
    }

    private var frames: [Negative] { model.rolls.first { $0.id == rollID }?.frames ?? [] }
    private var index: Int? { frames.firstIndex { $0.id == current } }
    private var negative: Negative? { index.map { frames[$0] } }

    var body: some View { page.sideStripHost().runsIntoBin(bin).grows(from: current ?? rollID) }

    @ViewBuilder private var page: some View {
        VStack(spacing: 0) {
            if chrome { topBar.transition(reduceMotion ? .opacity : .offset(y: -160)) }
            TabView(selection: $current) {
                ForEach(frames) { n in
                    FramePage(negative: n, images: images, animates: !reduceMotion, isWhole: n.id == doomed || n.id == going, onTap: {
                        ControlHaptics.shared.play(.tick); withAnimation(Motion.of(Motion.slide, reduceMotion)) { chrome.toggle() }
                    }, isTold: chrome && details, onTell: tell)
                    .opacity(n.id.uuidString == bin.leaving ? 0 : 1)
                    .passesBy()
                    .tag(Optional(n.id))
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .coordinateSpace(.named(PassesBy.pager))
            .id(pager).transition(.asymmetric(insertion: .opacity, removal: .identity))
            .swipesToCamera(current == frames.last?.id && going == nil)
            .frame(maxHeight: .infinity)
            .roomOf(bin)
            .opens("editing")
            .overlay(alignment: .bottom) {
                PhotoInfo(negative: negative, isOut: chrome && details, model: model, putAway: { tell(false) }) { if let url = URL(string: "photos-redirect://") { openURL(url) } }
                    .clipped()      // it rises from the picture's foot, not over the words under it
            }
            if chrome {
                VStack(spacing: 0) {
                    meta
                    strip
                    bottomBar
                }
                .frame(maxWidth: right == nil ? .infinity : 560)
                .frame(maxWidth: .infinity)
                .inRightPane(right)       // on the open Duo, right of the fold
                .transition(reduceMotion ? .opacity : .offset(y: 420))
            }
        }
        .background(Color.black.ignoresSafeArea())
        .background { RightPaneReader(right: $right) }
        .toolbar(.hidden, for: .navigationBar)
        .statusBarHidden(!chrome)
        .onChange(of: frames.map(\.id)) { old, new in
            guard let current, !new.contains(current) else { return }
            guard let next = Self.clamp(old.firstIndex(of: current) ?? 0, count: new.count) else { return dismiss() }
            self.current = new[next]
            if reduceMotion { withAnimation(Motion.of(Motion.slide, true)) { pager += 1 } }
        }
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .paneSheet(isPresented: $showingNegative) { if let current { NegativeSheet(model: model, id: current).id(current) } }
        .paneSheet(item: $exporting) { e in ExportSheet(model: e.model).recipeNotice().presentationDetents([.large]) }
        .fullScreenCover(item: $editing) { n in
            EditorScreen(negative: n, darkroom: darkroom, images: images) { editing = nil }.recipeNotice().grows(from: "editing", held: true)
        }
    }

    /// The top rail navigates: back on the left, info and share on the right. On the Duo back and share go to the side strip.
    private var topBar: some View {
        HStack(spacing: 8) {
            BackKeys(label: "Roll") { dismiss() }
            Spacer(minLength: 0)
            if negative != nil {
                BarGlyph(symbol: .caption, label: "Info", hint: details ? "Hides how the photo was taken." : "Shows how the photo was taken.") {
                    details.toggle()
                }
            }
            BarGlyph(symbol: .share, label: "Share", action: share)
        }
        .padding(.horizontal, BarGlyph.margin)
        .padding(.vertical, 4)
    }

    /// How the scene sat in the film: "Scene 9 stops, Harvest 200 holds 11" and "Fits", "2 stops over", "1 stop under" or "Lost 2.0%".
    static func band(reading: MeterReading?, film recipe: Recipe) -> (text: String, verdict: String?) {
        let latitude = recipe.latitude, bracket = Int((latitude.upperBound - latitude.lowerBound).rounded())
        let name = FilmStock.stock(id: recipe.film.stockID).name
        guard let reading, let span = reading.span() else { return (filmBadge(recipe.film), nil) }
        let fit = Fit(scene: span, film: latitude, lost: reading.lost)
        let text = "Scene \(stops(span.upperBound - span.lowerBound)), \(name) holds \(bracket)"
        if fit.fits { return (text, "Fits") }
        if let lost = ScreenText.lostPercent(reading.lost) { return (text, "Lost \(lost)") }
        if fit.over >= fit.under { return (text, "\(stops(max(1, fit.over))) over") }
        return (text, "\(stops(max(1, fit.under))) under")
    }

    private static func stops(_ n: Double) -> String { let n = Int(n.rounded()); return "\(n) \(n == 1 ? "stop" : "stops")" }

    /// "Frame 12" and "12 of 24", the only words under a photo until its info is asked for.
    @ViewBuilder private var meta: some View {
        if negative != nil, let index {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Frame \(String(format: "%02d", index + 1))").font(Barrel.title(24)).foregroundStyle(ControlStyle.text)
                        .contentTransition(.numericText(value: Double(index)))
                    Spacer(minLength: 8)
                    Text(Self.position(index + 1, of: frames.count)).galleryLabel().contentTransition(.numericText(value: Double(index)))
                        .accessibilityLabel("Frame \(index + 1) of \(frames.count)")
                }
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 12)
            .animation(Motion.of(Motion.slide, reduceMotion), value: index)
            .fixedSize(horizontal: false, vertical: true)     // the picture gives way, so the settings are never cut short
            .accessibilityElement(children: .combine)
        }
    }

    /// The filmstrip scrubber: every frame of the roll small, the one shown with the red edge; a tap goes to it.
    private var strip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 4) {
                    ForEach(Array(frames.enumerated()), id: \.element.id) { i, n in
                        let on = n.id == current
                        Button { withAnimation(reduceMotion ? nil : Motion.slide) { current = n.id } } label: {
                            FrameThumb(negative: n, images: images, corner: 5)
                                .frame(width: on ? 40 : 32)
                                .overlay { if on { RoundedRectangle(cornerRadius: 5).strokeBorder(Color.accent, lineWidth: 2) } }
                        }
                        .buttonStyle(PressStyle(click: .tick))
                        .id(n.id)
                        .accessibilityLabel("Frame \(i + 1)")
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .frame(height: 34)
                .animation(Motion.of(Motion.slide, reduceMotion), value: frames.map(\.id))      // the others close up
                .animation(Motion.of(Motion.slide, reduceMotion), value: current)               // the red edge moves on with a swipe
            }
            .scrollIndicators(.hidden)
            // Outside the scroll view, so the strip stops at the same edges as the title and Edit, clear of the Duo's side strip.
            .padding(.horizontal, 16)
            .onChange(of: current) { ControlHaptics.shared.play(.fullStop) }      // the next frame, felt as film winding on
            .onChange(of: current, initial: true) { _, id in
                guard let id else { return }
                withAnimation(reduceMotion ? nil : Motion.slide) { proxy.scrollTo(id, anchor: .center) }
            }
        }
        .padding(.bottom, 12)
    }

    /// The bottom rail acts: delete and the negative (a captioned key, like Edit) on the left, Edit lit on the right.
    private var bottomBar: some View {
        HStack(spacing: 0) {
            BarGlyph(symbol: .bin, label: "Delete", bin: bin) { delete(current) }.padding(.leading, -BarGlyph.inset)
                .confirmationDialog(Self.deleteTitle(frame: (frames.firstIndex { $0.id == doomed } ?? 0) + 1),
                                    isPresented: Binding(get: { doomed != nil }, set: { if !$0 { doomed = nil } }),
                                    titleVisibility: .visible) {
                    Button("Delete Frame", role: .destructive) { [doomed] in delete(doomed, confirmed: true) }
                } message: {
                    Text(Self.deleteMessage(photosOff: frames.first { $0.id == doomed }.map(model.isOutOfReach) ?? false,
                                            imported: frames.first { $0.id == doomed }?.imported != nil))
                }
            if let current {
                if right != nil {
                    CapsuleKey(title: "Negative", symbol: .negative) { showingNegative = true }.modifier(BesideBin())
                } else {
                    NavigationLink(value: GalleryRoute.negative(current)) { CapsuleKey.face(title: "Negative", symbol: .negative) }
                        .buttonStyle(PressStyle(click: .tick))
                        .keyMetal(in: .capsule, interactive: true)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                        .opens("negative")
                        .modifier(BesideBin())
                }
            }
            Spacer(minLength: 8)
            CapsuleKey(title: "Edit", symbol: .edit, lit: true) { editing = negative }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    /// A swipe up on the whole picture brings its info, one down puts it away.
    private func tell(_ out: Bool) {
        ControlHaptics.shared.play(.keyClick)
        withAnimation(Motion.of(Motion.slide, reduceMotion)) { details = out; if out { chrome = true } }
    }

    private func share() {
        guard let n = negative, let index else { return }
        let title = model.rolls.first { $0.id == rollID }?.title ?? "Roll"
        exporting = ExportRequest(model: ExportModel(darkroom: darkroom, rollTitle: title, frames: [.init(negative: n, number: index + 1)]))
    }

    /// Photos asks when it has a copy; else the app does.
    private func delete(_ id: UUID?, confirmed: Bool = false) {
        guard let id, let n = frames.first(where: { $0.id == id }) else { return }
        Task {
            let image = await images.inHand(id, recipe: n.recipe, source: Source.chosen(for: n)), isLast = frames.count == 1
            going = id
            do {
                let result = try await model.delete(id, confirmed: confirmed) { await bin.take(image, of: id.uuidString, isLast: isLast, calm: reduceMotion) }
                if result == .unasked { doomed = id }
            }
            catch { ControlHaptics.shared.play(.refused); failure = "The frame could not be deleted." }
            if going == id { going = nil }
        }
    }
}

private struct ExportRequest: Identifiable {
    let model: ExportModel
    var id: ObjectIdentifier { ObjectIdentifier(model) }
}

/// One frame developed for the screen, zoomable.
private struct FramePage: View {
    let negative: Negative, images: FrameImages, animates: Bool
    /// About to be deleted: all of it is seen, and it runs into the bin from there.
    let isWhole: Bool
    let onTap: () -> Void
    let isTold: Bool, onTell: (Bool) -> Void
    @Environment(\.displayScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var size: CGSize = .zero
    @State private var image: UIImage?
    @State private var sharp: UIImage?          // developed at 2.5x the screen (4096 px at most) once the zoom passes 1.5x
    @State private var deep = false
    @State private var failed = false

    private struct Key: Hashable { let id: UUID, edge: Int, look: String?, source: Source }

    var body: some View {
        let edge = GalleryStyle.longEdge(points: max(size.width, size.height), scale: scale)
        let n = negative, key = Key(id: negative.id, edge: edge, look: FrameImages.digest(negative.recipe), source: Source.chosen(for: negative))
        ZoomingImage(image: sharp ?? image, animates: animates, onTap: onTap, onDeep: { deep = true },
                     onShallow: { if deep || sharp != nil { deep = false; sharp = nil } }, isTold: isTold, onTell: onTell, isWhole: isWhole)
            .overlay {
                if failed {
                    CameraMark(.photo, size: 34).foregroundStyle(GalleryStyle.quietColour)
                } else if image == nil {
                    ProgressView().tint(GalleryStyle.labelColour)
                }
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            // The recipe's digest and the chosen source are in the key, so a saved edit or a change of source redraws the picture when the gallery reloads.
            .task(id: key) {
                guard edge > 0 else { return }
                // The roll's small picture first, so the page grows with the frame already in it.
                if image == nil, let small = await images.inHand(n.id, recipe: n.recipe, source: key.source) { image = UIImage(cgImage: small) }
                let developed = await images.image(n.id, recipe: n.recipe, source: key.source, longEdge: edge)
                guard !Task.isCancelled else { return }
                withAnimation(Motion.of(Motion.slide, reduceMotion)) {
                    image = developed.map { UIImage(cgImage: $0) }
                    failed = developed == nil
                }
            }
            .task(id: deep ? key : nil) {
                // No `sharp == nil` guard: a new look must replace the sharp picture of the old one.
                guard deep, edge > 0 else { return }
                // At most 4096 px (about 64 MB as RGBA8), and no more pixels than the picture has: a 48 MP develop would risk jetsam.
                var big = min(GalleryStyle.longEdge(points: CGFloat(edge) * 2.5, scale: 1), 4096)
                if let full = await images.fullLongEdge(n.id) { big = min(big, full) }
                guard big > edge, let developed = await images.image(n.id, recipe: n.recipe, source: key.source, longEdge: big, inMemory: false), !Task.isCancelled else { return }
                sharp = UIImage(cgImage: developed)
            }
            .onChange(of: key.look) { sharp = nil }     // a saved edit: the zoomed picture of the old look goes at once
            .onChange(of: key.source) { sharp = nil }
            .accessibilityElement()
            .accessibilityLabel(failed ? "This frame could not be developed." : "The frame")
            .accessibilityAddTraits(.isImage)
    }
}

/// A picture in a scroll view: pinch from 1x to 4x, double-tap for 2x and back, a single tap passed on.
struct ZoomingImage: UIViewRepresentable {
    let image: UIImage?, animates: Bool
    let onTap: () -> Void, onDeep: () -> Void, onShallow: () -> Void
    var onClose: (Bool) -> Void = { _ in }      // closer than its own size, or two fingers on the way there
    var isTold = false, onTell: ((Bool) -> Void)?       // a swipe up on the whole picture brings its info, one down puts it away
    var isWhole = false

    func makeUIView(context: Context) -> ZoomScroll { ZoomScroll() }
    func updateUIView(_ view: ZoomScroll, context: Context) {
        view.animates = animates; view.onTap = onTap; view.onDeep = onDeep; view.onShallow = onShallow; view.onClose = onClose; view.isTold = isTold; view.onTell = onTell
        view.show(image)
        if isWhole, view.zoomScale > 1 { view.setZoomScale(1, animated: animates) }
    }
}

final class ZoomScroll: UIScrollView, UIScrollViewDelegate {
    private let imageView = UIImageView()
    var animates = true
    var onTap: () -> Void = {}
    var onDeep: () -> Void = {}                 // the zoom passed 1.5x
    var onShallow: () -> Void = {}              // the zoom came back to 1x: the large develop can go
    var onClose: (Bool) -> Void = { _ in }
    var isTold = false, onTell: ((Bool) -> Void)?
    private var isPast = false                  // pinched beyond the smallest or the largest
    private var laidOutFor: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        minimumZoomScale = 1; maximumZoomScale = 4
        showsHorizontalScrollIndicator = false; showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        decelerationRate = .fast
        backgroundColor = .clear
        imageView.contentMode = .scaleAspectFit
        addSubview(imageView)
        let double = UITapGestureRecognizer(target: self, action: #selector(doubleTapped))
        double.numberOfTapsRequired = 2
        addGestureRecognizer(double)
        let single = UITapGestureRecognizer(target: self, action: #selector(tapped))
        single.require(toFail: double)
        addGestureRecognizer(single)
        let tell = UprightPan(target: self, action: #selector(told))
        tell.starts = { [weak self] v in self.map { $0.onTell != nil && $0.zoomScale <= 1 && UprightPan.starts(v, isTold: $0.isTold) } ?? false }
        addGestureRecognizer(tell)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ image: UIImage?) {
        guard imageView.image !== image else { return }
        // The sharper one of the same picture comes up over it, never with a jump.
        if animates, imageView.image != nil, image != nil { UIView.transition(with: imageView, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction]) { self.imageView.image = image } }
        else { imageView.image = image }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != laidOutFor { laidOutFor = bounds.size; setZoomScale(1, animated: false) }
        guard zoomScale == 1, !isZooming, !isZoomBouncing else { return }
        // The picture at its fitted size, so zooming never pans into empty bars.
        var fitted = bounds.size
        if let size = imageView.image?.size, size.width > 0, size.height > 0 {
            let s = min(bounds.width / size.width, bounds.height / size.height)
            fitted = CGSize(width: size.width * s, height: size.height * s)
        }
        if imageView.frame.size != fitted {
            imageView.frame = CGRect(origin: .zero, size: fitted)
            contentSize = fitted
        }
        centre()
    }

    private func centre() {
        let x = max(0, (bounds.width - contentSize.width) / 2), y = max(0, (bounds.height - contentSize.height) / 2)
        contentInset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }
    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centre()
        let past = zoomScale < minimumZoomScale || zoomScale > maximumZoomScale
        if past != isPast { isPast = past; if past, isZooming { ControlHaptics.shared.play(.lockBump) } }      // the end of the pinch, felt
        if !isZooming { onClose(zoomScale > 1) }
        if zoomScale > 1.5 { onDeep() } else if zoomScale <= 1, !isZooming { onShallow() }   // a double-tap back to 1x
    }
    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) { onClose(true) }
    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        onClose(scale > 1)
        if scale <= 1 { onShallow() }
    }

    @objc private func tapped() { onTap() }
    @objc private func told(_ g: UIGestureRecognizer) { if g.state == .began { onTell?(!isTold) } }

    @objc private func doubleTapped(_ g: UITapGestureRecognizer) {
        ControlHaptics.shared.play(.keyClick)
        let p = g.location(in: imageView), w = bounds.width / 2, h = bounds.height / 2
        let go = { [self] in
            if zoomScale > 1 { setZoomScale(1, animated: false) } else { zoom(to: CGRect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h), animated: false) }
        }
        if animates { UIView.animate(springDuration: 0.42, bounce: 0.16, options: .allowUserInteraction, animations: go) } else { go() }
    }
}

/// A finger going one way, which starts only when `starts` lets its speed. The page's own swipe down to go back waits for it.
final class UprightPan: UIPanGestureRecognizer, UIGestureRecognizerDelegate {
    var starts: (CGPoint) -> Bool = { _ in false }
    override init(target: Any?, action: Selector?) { super.init(target: target, action: action); delegate = self }
    /// Up for the info, or down with it out; never sideways, which is the next photo.
    static func starts(_ v: CGPoint, isTold: Bool) -> Bool { abs(v.y) > 1.5 * abs(v.x) && (v.y > 0) == isTold }
    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { starts(velocity(in: view)) }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { other is UIPanGestureRecognizer }
}
/// The same finger on the info card itself.
struct PutsAway: UIGestureRecognizerRepresentable {
    let action: (() -> Void)?
    func makeUIGestureRecognizer(context: Context) -> UprightPan {
        let pan = UprightPan(target: nil, action: nil)
        pan.starts = { [on = action != nil] in on && UprightPan.starts($0, isTold: true) }
        return pan
    }
    func handleUIGestureRecognizerAction(_ g: UprightPan, context: Context) { if g.state == .began { action?() } }
}

extension View {
    /// The camera lies after the last picture, as on the film: a swipe left goes there. On the gallery's `first` page a swipe right does too, as back.
    func swipesToCamera(_ on: Bool = true, first: Bool = false) -> some View { modifier(SwipesToCamera(on: on, first: first)) }
}
private struct SwipesToCamera: ViewModifier {
    let on: Bool, first: Bool
    @Environment(\.toCamera) private var toCamera
    func body(content: Content) -> some View { content.gesture(ToCamera(on: on && toCamera != nil, first: first) { toCamera?() }) }
}
struct ToCamera: UIGestureRecognizerRepresentable {
    let on: Bool, first: Bool, action: () -> Void
    /// `x`: where the finger is. The screen's left edge stays the system's, whose page follows the finger.
    static func starts(_ v: CGPoint, from x: CGFloat, first: Bool) -> Bool { abs(v.x) > 1.5 * abs(v.y) && (v.x < 0 || first && x > 40) }

    func makeUIGestureRecognizer(context: Context) -> UprightPan { UprightPan(target: nil, action: nil) }
    func updateUIGestureRecognizer(_ g: UprightPan, context: Context) {
        g.starts = { [weak g, on, first] v in
            guard on, let g, let view = g.view else { return false }
            let at = g.location(in: view)
            var under = view.hitTest(at, with: nil)
            while let u = under { if let z = u as? ZoomScroll, z.zoomScale > 1 { return false }; under = u.superview }      // a picture held closer is moved about
            return Self.starts(v, from: g.location(in: nil).x, first: first)
        }
    }
    func handleUIGestureRecognizerAction(_ g: UprightPan, context: Context) { if g.state == .began { action() } }
}

/// The gap after the bin; none on the Duo, where the bin is in the side strip.
private struct BesideBin: ViewModifier {
    @Environment(\.sideStrip) private var strip
    func body(content: Content) -> some View { content.padding(.leading, strip ? 0 : 8) }
}

extension View {
    /// A page of a pager: the one that leaves sinks back and dims, the one that comes rises to its place.
    func passesBy() -> some View { modifier(PassesBy()) }
    /// A picture of a sheet: it settles into place as it is scrolled in.
    func settlesIn() -> some View { modifier(SettlesIn()) }
}
struct PassesBy: ViewModifier {
    static let pager = "pager"
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.visualEffect { [reduceMotion] c, page in
            let away = reduceMotion || page.size.width == 0 ? 0 : min(abs(page.frame(in: .named(Self.pager)).minX / page.size.width), 1)
            return c.scaleEffect(1 - 0.14 * away).opacity(1 - 0.55 * away)
        }
    }
}
private struct SettlesIn: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.scrollTransition(.interactive) { [reduceMotion] c, phase in
            c.scaleEffect(phase.isIdentity || reduceMotion ? 1 : 0.9).opacity(phase.isIdentity || reduceMotion ? 1 : 0.55)
        }
    }
}
