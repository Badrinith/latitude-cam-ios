import LatitudeKit
import SwiftUI
import UIKit

/// One roll's frames full size: swipe between them, pinch to zoom, share, edit, see the negative, open in Photos or delete.
struct FrameViewer: View {
    private let model: GalleryModel, images: FrameImages, darkroom: Darkroom, rollID: UUID
    @State private var current: UUID?
    @State private var chrome = true
    @State private var exporting: ExportRequest?
    @State private var doomed: UUID?           // the frame the owner asked to delete, fixed when they asked
    @State private var editing: Negative?
    @State private var failure: String?
    @State private var exposure: CaptureMetadata?
    @State private var right: CGFloat?          // where the open Duo's right pane starts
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
    static func deleteMessage(inPhotos: Bool) -> String {
        inPhotos ? "Film-Prograph's copy of the RAW is removed. The photo in Apple Photos stays."
                 : "This frame is not in Photos. Deleting it removes it for good."
    }

    static func position(_ number: Int, of count: Int) -> String { "\(number) OF \(count)" }

    /// The film and how strongly it is applied: "HARVEST 200 · 80%".
    static func filmBadge(_ film: FilmSetting) -> String {
        "\(FilmStock.stock(id: film.stockID).name.uppercased()) · \(Int((min(max(film.strength, 0), 1) * 100).rounded()))%"
    }

    /// "1/125 · ƒ1.8 · ISO 400 · 5600 K", leaving out what the file does not say.
    static func exposureLine(seconds: Double?, fNumber: Double?, iso: Double?, kelvin: Double?) -> String {
        var parts: [String] = []
        if let s = seconds, s > 0 {
            parts.append(s < 1 ? "1/\(Int((1 / s).rounded()))" : (s.rounded() == s ? "\(Int(s))s" : String(format: "%.1fs", s)))
        }
        if let f = fNumber, f > 0 { parts.append(String(format: "ƒ%.1f", f)) }
        if let iso, iso > 0 { parts.append("ISO \(Int(iso.rounded()))") }
        if let kelvin, kelvin > 0 { parts.append("\(Int((kelvin / 100).rounded()) * 100) K") }
        return parts.joined(separator: " · ")
    }

    /// "3 DEC 2026 · 18:42".
    static func dateLine(_ date: Date, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = locale; f.timeZone = timeZone; f.dateFormat = "d MMM yyyy · HH:mm"
        return f.string(from: date).uppercased()
    }

    private var frames: [Negative] { model.rolls.first { $0.id == rollID }?.frames ?? [] }
    private var index: Int? { frames.firstIndex { $0.id == current } }
    private var negative: Negative? { index.map { frames[$0] } }

    var body: some View { page.sideStripHost() }

    @ViewBuilder private var page: some View {
        VStack(spacing: 0) {
            if chrome { topBar.transition(.opacity) }
            TabView(selection: $current) {
                ForEach(frames) { n in
                    FramePage(negative: n, images: images, animates: !reduceMotion) {
                        withAnimation(.easeInOut(duration: 0.2)) { chrome.toggle() }
                    }
                    .tag(Optional(n.id))
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(maxHeight: .infinity)
            if chrome {
                Group {
                    meta
                    bottomBar
                }
                .transition(.opacity)
            }
        }
        .background(GalleryStyle.background.ignoresSafeArea())
        .background { RightPaneReader(right: $right) }
        .toolbar(.hidden, for: .navigationBar)
        .statusBarHidden(!chrome)
        .onChange(of: frames.map(\.id)) { old, new in
            guard let current, !new.contains(current) else { return }
            guard let next = Self.clamp(old.firstIndex(of: current) ?? 0, count: new.count) else { return dismiss() }
            self.current = new[next]
        }
        // The exposure is in the file's own metadata, read for the frame shown.
        .task(id: negative.map { [$0.id.uuidString, Source.chosen(for: $0).layer.rawValue] }) {
            exposure = nil
            guard let n = negative, let url = try? await darkroom.store.url(for: Source.chosen(for: n).layer, of: n.id) else { return }
            let read = await Task.detached { CaptureModel.metadata(of: url, shotAt: n.shotAt) }.value
            if !Task.isCancelled { exposure = read }
        }
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .paneSheet(isPresented: $showingNegative) { if let current { NegativeSheet(model: model, id: current) } }
        .paneSheet(item: $exporting) { e in ExportSheet(model: e.model).recipeNotice().presentationDetents([.large]) }
        .fullScreenCover(item: $editing) { n in
            EditorScreen(negative: n, darkroom: darkroom, images: images) { editing = nil }.recipeNotice()
        }
    }

    private var topBar: some View {
        GalleryBar(backLabel: "Roll", back: { dismiss() }) {
            if let index {
                Text(Self.position(index + 1, of: frames.count)).galleryLabel()
                    .accessibilityLabel("Frame \(index + 1) of \(frames.count)")
                    .accessibilityAddTraits(.isHeader)
            }
        } trailing: {
            if let negative {
                let inPhotos = model.inPhotos(negative)
                Menu {
                    Section(inPhotos ? "In Photos" : "Not in Photos") {
                        Button("Open in Photos", systemImage: "photo.on.rectangle") {
                            if let url = URL(string: "photos-redirect://") { openURL(url) }
                        }
                        .disabled(!inPhotos)
                    }
                } label: {
                    BarGlyph.face("info.circle")
                }
                .foregroundStyle(ControlStyle.text)
                .instrumentGlass(in: .circle, interactive: true)
                .accessibilityLabel("Details")
                .accessibilityValue(inPhotos ? "In Photos" : "Not in Photos")
            }
        }
    }

    @ViewBuilder private var meta: some View {
        if let negative {
            VStack(alignment: .leading, spacing: 8) {
                Badge(text: Self.filmBadge(negative.recipe.film), kind: .lit)
                let line = Self.exposureLine(seconds: exposure?.exposureSeconds, fNumber: exposure?.fNumber, iso: exposure?.iso,
                                             kelvin: negative.white?.kelvin)
                if !line.isEmpty { Text(line).galleryLabel() }
                Text(Self.dateLine(exposure?.shotAt ?? negative.shotAt, timeZone: exposure?.timeZone ?? .current)).galleryLabel()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 24)
            .fixedSize(horizontal: false, vertical: true)     // the picture gives way, so the film and date are never cut short
            .accessibilityElement(children: .combine)
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 0) {
            labelled("square.and.arrow.up", "Share", action: share)
            if let current {
                Group {
                    if right == nil { NavigationLink(value: GalleryRoute.negative(current)) { labelledFace("flask", "Negative") } }
                    else { Button { showingNegative = true } label: { labelledFace("flask", "Negative") } }
                }
                    .buttonStyle(.plain)
                    .accessibilityLabel("The negative")
            }
            WideKey(title: "Edit") { editing = negative }.padding(.horizontal, 8)
            labelled("xmark", "Delete") { doomed = current }
                .confirmationDialog(Self.deleteTitle(frame: (frames.firstIndex { $0.id == doomed } ?? 0) + 1),
                                    isPresented: Binding(get: { doomed != nil }, set: { if !$0 { doomed = nil } }),
                                    titleVisibility: .visible) {
                    Button("Delete Frame", role: .destructive) { [doomed] in delete(doomed) }
                } message: {
                    Text(Self.deleteMessage(inPhotos: frames.first { $0.id == doomed }.map(model.inPhotos) ?? false))
                }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: 480)     // the keys stay together on the open Duo
        .frame(maxWidth: .infinity)
        .inRightPane(right)       // and right of the fold
        .padding(.bottom, 8)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)     // four keys in a row: past this their names would break mid-word
    }

    private func labelled(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { labelledFace(symbol, title) }.buttonStyle(.plain)
    }

    /// A glyph with its name under it, as the mockup's frame bar has.
    private func labelledFace(_ symbol: String, _ title: String) -> some View {
        VStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 22)).frame(height: 28)
            Text(title).font(.system(.caption2, design: .monospaced).weight(.semibold))
        }
        .foregroundStyle(ControlStyle.text)
        .frame(minWidth: 64, minHeight: 58)
        .contentShape(.rect)
    }

    private func share() {
        guard let n = negative, let index else { return }
        let title = model.rolls.first { $0.id == rollID }?.title ?? "Roll"
        exporting = ExportRequest(model: ExportModel(darkroom: darkroom, rollTitle: title, frames: [.init(negative: n, number: index + 1)]))
    }

    private func delete(_ id: UUID?) {
        guard let id else { return }
        Task {
            do { try await model.delete(id) }
            catch { failure = "The frame could not be deleted." }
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
    let onTap: () -> Void
    @Environment(\.displayScale) private var scale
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
                     onShallow: { if deep || sharp != nil { deep = false; sharp = nil } })
            .overlay {
                if failed {
                    Image(systemName: "photo").font(.system(size: 28)).foregroundStyle(GalleryStyle.quietColour)
                } else if image == nil {
                    ProgressView().tint(GalleryStyle.labelColour)
                }
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            // The recipe's digest and the chosen source are in the key, so a saved edit or a change of source redraws the picture when the gallery reloads.
            .task(id: key) {
                guard edge > 0 else { return }
                let developed = await images.image(n.id, recipe: n.recipe, source: key.source, longEdge: edge)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.2)) {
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
private struct ZoomingImage: UIViewRepresentable {
    let image: UIImage?, animates: Bool
    let onTap: () -> Void, onDeep: () -> Void, onShallow: () -> Void

    func makeUIView(context: Context) -> ZoomScroll { ZoomScroll() }
    func updateUIView(_ view: ZoomScroll, context: Context) {
        view.animates = animates; view.onTap = onTap; view.onDeep = onDeep; view.onShallow = onShallow
        view.show(image)
    }
}

private final class ZoomScroll: UIScrollView, UIScrollViewDelegate {
    private let imageView = UIImageView()
    var animates = true
    var onTap: () -> Void = {}
    var onDeep: () -> Void = {}                 // the zoom passed 1.5x
    var onShallow: () -> Void = {}              // the zoom came back to 1x: the large develop can go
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
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ image: UIImage?) {
        guard imageView.image !== image else { return }
        imageView.image = image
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
        if zoomScale > 1.5 { onDeep() } else if zoomScale <= 1, !isZooming { onShallow() }   // a double-tap back to 1x
    }
    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        if scale <= 1 { onShallow() }
    }

    @objc private func tapped() { onTap() }

    @objc private func doubleTapped(_ g: UITapGestureRecognizer) {
        if zoomScale > 1 { return setZoomScale(1, animated: animates) }
        let p = g.location(in: imageView)
        let w = bounds.width / 2, h = bounds.height / 2
        zoom(to: CGRect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h), animated: animates)
    }
}
