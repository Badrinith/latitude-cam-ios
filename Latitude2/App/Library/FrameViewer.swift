import LatitudeKit
import SwiftUI
import UIKit

/// One roll's frames full screen: swipe between them, pinch to zoom, share, open in Photos or delete.
struct FrameViewer: View {
    private let model: GalleryModel, images: FrameImages, darkroom: Darkroom, rollID: UUID
    @State private var current: UUID?
    @State private var chrome = true
    @State private var sharing: UUID?
    @State private var shareFile: ShareFile?
    @State private var doomed: UUID?           // the frame the owner asked to delete, fixed when they asked
    @State private var editing: Negative?
    @State private var showNegative = false
    @State private var failure: String?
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
        inPhotos ? "Latitude's copy of the RAW is removed. The photo in Apple Photos stays."
                 : "This frame is not in Photos. Deleting it removes it for good."
    }

    private var frames: [Negative] { model.rolls.first { $0.id == rollID }?.frames ?? [] }
    private var index: Int? { frames.firstIndex { $0.id == current } }
    private var negative: Negative? { index.map { frames[$0] } }

    var body: some View {
        TabView(selection: $current) {
            ForEach(frames) { n in
                FramePage(negative: n, images: images, animates: !reduceMotion) {
                    withAnimation(.easeInOut(duration: 0.2)) { chrome.toggle() }
                }
                .tag(Optional(n.id))
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .ignoresSafeArea(edges: .vertical)
        .background(.black)
        .overlay(alignment: .top) { if chrome { topBar.transition(.opacity) } }
        .overlay(alignment: .bottom) { if chrome { bottomBar.transition(.opacity) } }
        .toolbar(.hidden, for: .navigationBar)
        .statusBarHidden(!chrome)
        .onChange(of: frames.map(\.id)) { old, new in
            guard let current, !new.contains(current) else { return }
            guard let next = Self.clamp(old.firstIndex(of: current) ?? 0, count: new.count) else { return dismiss() }
            self.current = new[next]
        }
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .sheet(item: $shareFile) { file in
            ShareSheet(url: file.url).presentationDetents([.medium, .large]).ignoresSafeArea()
        }
        .onChange(of: shareFile) { old, _ in old?.remove() }     // the sheet closed: its file goes
        .sheet(isPresented: $showNegative) {
            if let current { NegativeSheet(model: model, id: current).presentationDetents([.medium, .large]) }
        }
        .fullScreenCover(item: $editing) { n in
            EditorScreen(negative: n, darkroom: darkroom, images: images) { editing = nil }
        }
    }

    private var topBar: some View {
        GalleryBar(backLabel: "Back", back: { dismiss() }) {
            if let index {
                Text("Frame \(String(format: "%02d", index + 1))").font(.system(size: 15, weight: .semibold))
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .glassEffect(.instrument, in: .capsule)
                    .accessibilityAddTraits(.isHeader)
            }
        } trailing: {
            if let negative {
                let inPhotos = model.inPhotos(negative)
                Text(inPhotos ? "IN PHOTOS" : "NOT IN PHOTOS").galleryLabel(inPhotos ? .white : GalleryStyle.labelColour)
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    .glassEffect(.instrument, in: .capsule)
            }
        }
    }

    private var bottomBar: some View {
        let inPhotos = negative.map(model.inPhotos) ?? false
        return HStack(spacing: 0) {
            Group {
                if sharing != nil {
                    ProgressView().tint(.white).frame(width: 44, height: 44)
                        .glassEffect(.instrument, in: .circle)
                        .accessibilityLabel("Preparing to share")
                } else {
                    GlassSymbolButton(symbol: "square.and.arrow.up", label: "Share", action: share)
                }
            }
            Spacer()
            GlassSymbolButton(symbol: "slider.horizontal.3", label: "Edit") { editing = negative }
            Spacer()
            GlassSymbolButton(symbol: "square.stack.3d.up", label: "The negative") { showNegative = true }
            Spacer()
            GlassSymbolButton(symbol: "photo.on.rectangle", label: "Open in Photos",
                              hint: inPhotos ? "" : "This frame is not in Photos.") {
                if let url = URL(string: "photos-redirect://") { openURL(url) }
            }
            .disabled(!inPhotos)
            .opacity(inPhotos ? 1 : 0.4)
            Spacer()
            GlassSymbolButton(symbol: "trash", label: "Delete") { doomed = current }
                .confirmationDialog(Self.deleteTitle(frame: (frames.firstIndex { $0.id == doomed } ?? 0) + 1),
                                    isPresented: Binding(get: { doomed != nil }, set: { if !$0 { doomed = nil } }),
                                    titleVisibility: .visible) {
                    Button("Delete Frame", role: .destructive) { [doomed] in delete(doomed) }
                } message: {
                    Text(Self.deleteMessage(inPhotos: frames.first { $0.id == doomed }.map(model.inPhotos) ?? false))
                }
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: 420)     // the keys stay together on the open Duo
        .padding(.bottom, 8)
    }

    private func share() {
        guard let n = negative else { return }
        let source = Source.chosen(for: n)
        let name = "\(model.rolls.first { $0.id == rollID }?.title ?? "Latitude") Frame \(String(format: "%02d", (index ?? 0) + 1)).heic"
        let folder = URL.temporaryDirectory.appendingPathComponent("share-\(UUID().uuidString)", isDirectory: true)
        let url = folder.appendingPathComponent(name)
        sharing = n.id
        Task {
            defer { sharing = nil }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let file = try? await darkroom.store.url(for: source.layer, of: n.id)
                let metadata = file.flatMap { CaptureModel.metadata(of: $0, shotAt: n.shotAt) }
                try await darkroom.exporter.export(n.id, recipe: n.recipe, source: source, format: .heif10, to: url, metadata: metadata)
                shareFile = ShareFile(url: url)
            } catch {
                try? FileManager.default.removeItem(at: folder)
                failure = "The frame could not be prepared for sharing."
            }
        }
    }

    private func delete(_ id: UUID?) {
        guard let id else { return }
        Task {
            do { try await model.delete(id) }
            catch { failure = "The frame could not be deleted." }
        }
    }
}

/// An exported file waiting in its own temporary folder, removed once the share sheet closes.
private struct ShareFile: Identifiable, Equatable {
    let url: URL
    var id: URL { url }
    func remove() { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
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

    private struct Key: Hashable { let id: UUID, edge: Int, look: String? }

    var body: some View {
        let edge = GalleryStyle.longEdge(points: max(size.width, size.height), scale: scale)
        let n = negative, key = Key(id: negative.id, edge: edge, look: FrameImages.digest(negative.recipe))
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
            // The recipe's digest is in the key, so a saved edit redraws the picture when the gallery reloads.
            .task(id: key) {
                guard edge > 0 else { return }
                let developed = await images.image(n.id, recipe: n.recipe, longEdge: edge)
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
                guard big > edge, let developed = await images.image(n.id, recipe: n.recipe, longEdge: big, inMemory: false), !Task.isCancelled else { return }
                sharp = UIImage(cgImage: developed)
            }
            .onChange(of: key.look) { sharp = nil }     // a saved edit: the zoomed picture of the old look goes at once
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
