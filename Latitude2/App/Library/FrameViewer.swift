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
    @State private var file: [(name: String, value: String)] = []      // the kept file's resolution and size
    @State private var reading: MeterReading?   // the frame's own meter reading, for the info panel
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
    static func deleteMessage(inPhotos: Bool, imported: Bool = false) -> String {
        if imported { return "Film-Prograph's copy is removed. " + (inPhotos ? "The photo in Apple Photos stays." : SettingsScreen.originalStays) }
        return inPhotos ? "Film-Prograph's copy of the RAW is removed. The photo in Apple Photos stays."
                 : "This frame is not in Photos. Deleting it removes it for good."
    }

    static func position(_ number: Int, of count: Int) -> String { "\(number) of \(count)" }

    /// The film and how strongly it is applied: "Harvest 200, 80%".
    static func filmBadge(_ film: FilmSetting) -> String {
        "\(FilmStock.stock(id: film.stockID).name), \(Int((min(max(film.strength, 0), 1) * 100).rounded()))%"
    }

    /// "1/125  ƒ1.8  ISO 400  5600 K", leaving out what the file does not say.
    static func exposureLine(seconds: Double?, fNumber: Double?, iso: Double?, kelvin: Double?) -> String {
        var parts: [String] = []
        if let s = seconds, s > 0 {
            parts.append(s < 1 ? "1/\(Int((1 / s).rounded()))" : (s.rounded() == s ? "\(Int(s))s" : String(format: "%.1fs", s)))
        }
        if let f = fNumber, f > 0 { parts.append(String(format: "ƒ%.1f", f)) }
        if let iso, iso > 0 { parts.append("ISO \(Int(iso.rounded()))") }
        if let kelvin, kelvin > 0 { parts.append("\(Int((kelvin / 100).rounded()) * 100) K") }
        return parts.joined(separator: "  ")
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

    var body: some View { page.sideStripHost() }

    @ViewBuilder private var page: some View {
        VStack(spacing: 0) {
            if chrome { topBar.transition(reduceMotion ? .opacity : .offset(y: -160)) }
            TabView(selection: $current) {
                ForEach(frames) { n in
                    FramePage(negative: n, images: images, animates: !reduceMotion) {
                        withAnimation(Motion.of(Motion.slide, reduceMotion)) { chrome.toggle() }
                    }
                    .tag(Optional(n.id))
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(maxHeight: .infinity)
            .overlay(alignment: .bottom) { if chrome, details { info.padding(12).transition(reduceMotion ? .opacity : .offset(y: 60).combined(with: .opacity)) } }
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
        }
        // The exposure is in the file's own metadata, read for the frame shown.
        .task(id: negative.map { [$0.id.uuidString, Source.chosen(for: $0).layer.rawValue] }) {
            exposure = nil; file = []
            guard let n = negative, let url = try? await darkroom.store.url(for: Source.chosen(for: n).layer, of: n.id) else { return }
            let read = await Task.detached { CaptureModel.metadata(of: url, for: n) }.value
            let measured = await Task.detached { Self.fileFacts(url) }.value
            if !Task.isCancelled { exposure = read; file = measured }
        }
        // The scene's range, from the frame's own meter reading, for the info panel.
        .task(id: negative.map { [$0.id.uuidString, Source.chosen(for: $0).layer.rawValue] }) {
            reading = nil
            guard let id = negative?.id else { return }
            let read = await model.reading(of: id)
            if !Task.isCancelled { reading = read }
        }
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .paneSheet(isPresented: $showingNegative) { if let current { NegativeSheet(model: model, id: current).id(current) } }
        .paneSheet(item: $exporting) { e in ExportSheet(model: e.model).recipeNotice().presentationDetents([.large]) }
        .fullScreenCover(item: $editing) { n in
            EditorScreen(negative: n, darkroom: darkroom, images: images) { editing = nil }.recipeNotice()
        }
    }

    /// The top rail navigates: back on the left, info and share on the right. On the Duo back and share go to the side strip.
    private var topBar: some View {
        HStack(spacing: 8) {
            BarGlyph(symbol: .back, label: "Roll", action: { dismiss() })
            Spacer(minLength: 0)
            if negative != nil {
                BarGlyph(symbol: .caption, label: "Info", hint: details ? "Hides how the photo was taken." : "Shows how the photo was taken.") {
                    withAnimation(Motion.of(Motion.slide, reduceMotion)) { details.toggle() }
                }
            }
            BarGlyph(symbol: .share, label: "Share", action: share)
        }
        .padding(.horizontal, BarGlyph.margin)
        .padding(.vertical, 4)
    }

    /// How the photo was taken, over its foot, until it is put away: what its file says, and what the film made of it.
    @ViewBuilder private var info: some View {
        if let negative {
            let band = Self.band(reading: reading, film: negative.recipe), inPhotos = model.inPhotos(negative)
            let scene = reading == nil ? nil : band.text.replacing("Scene ", with: "", maxReplacements: 1) + (band.verdict.map { ". \($0)" } ?? "")
            VStack(alignment: .leading, spacing: 9) {
                Text(Self.dateLine(exposure?.shotAt ?? negative.shotAt, timeZone: exposure?.timeZone ?? .current)).font(.headline).foregroundStyle(ControlStyle.text)
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 7) {
                    ForEach(Self.facts(exposure, of: negative, scene: scene, file: file), id: \.name) { fact in
                        GridRow {
                            Text(fact.name).foregroundStyle(ControlStyle.muted).fixedSize()
                            Text(fact.value).foregroundStyle(ControlStyle.text).monospacedDigit().fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)      // the values take all the width left, so few of them wrap
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .font(.subheadline)
                HStack {
                    Text(inPhotos ? "In Photos" : "Not in Photos").foregroundStyle(ControlStyle.muted)
                    Spacer(minLength: 8)
                    if inPhotos {
                        // iOS lets an app open Photos but not one photo in it, so the button does not promise the frame.
                        Button("Open Photos") { if let url = URL(string: "photos-redirect://") { openURL(url) } }
                            .buttonStyle(PressStyle(click: .tick)).foregroundStyle(Color.accentText).frame(minHeight: 44).contentShape(.rect)
                    }
                }
                .font(.subheadline)
            }
            .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, inPhotos ? 6 : 16)
            .frame(maxWidth: 420, alignment: .leading)
            .glassEffect(.regular.tint(Film.base.opacity(0.62)), in: .rect(cornerRadius: 24))
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityElement(children: .contain)
        }
    }

    /// The rows of the info panel, leaving out what neither the file nor the record says.
    static func facts(_ m: CaptureMetadata?, of n: Negative, scene: String?, file: [(name: String, value: String)] = []) -> [(name: String, value: String)] {
        var all = [("Exposure", exposureLine(seconds: m?.exposureSeconds, fNumber: m?.fNumber, iso: m?.iso, kelvin: n.white?.kelvin))]
        if let ev = m?.numbers["ExposureBiasValue"], abs(ev) >= 0.05 { all.append(("Compensation", String(format: "%+.1f EV", ev))) }
        all.append(("Lens", m?.lensModel ?? "")); all.append(("Camera", m?.model ?? ""))
        if let flash = m?.numbers["Flash"], Int(flash) & 1 == 1 { all.append(("Flash", "Fired")) }
        all += file
        all.append(("Film", filmBadge(n.recipe.film))); all.append(("Scene", scene ?? ""))
        if let p = n.place { all.append(("Location", placeLine(p))) }
        return all.filter { !$0.1.isEmpty }
    }
    /// The file kept for the frame, as it was taken: "4032 × 3024, 12 MP", the way up it is seen, and "14.2 MB, DNG".
    nonisolated static func fileFacts(_ url: URL) -> [(name: String, value: String)] {
        var all: [(name: String, value: String)] = []
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil), let p = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int {
            let turned = (5...8).contains(p[kCGImagePropertyOrientation] as? Int ?? 1), mp = Double(w * h) / 1e6
            all.append(("Resolution", "\(turned ? h : w) × \(turned ? w : h), \(mp < 1 ? String(format: "%.1f", mp) : "\(Int(mp.rounded()))") MP"))
        }
        if let bytes = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
            all.append(("File size", "\(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)), \(url.pathExtension.uppercased())"))
        }
        return all
    }
    /// "12.97160° N, 77.59460° E"
    static func placeLine(_ p: Place) -> String {
        String(format: "%.5f° %@, %.5f° %@", abs(p.latitude), p.latitude < 0 ? "S" : "N", abs(p.longitude), p.longitude < 0 ? "W" : "E")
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
        if let negative, let index {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Frame \(String(format: "%02d", index + 1))").font(Barrel.title(24)).foregroundStyle(ControlStyle.text)
                    Spacer(minLength: 8)
                    Text(Self.position(index + 1, of: frames.count)).galleryLabel()
                        .accessibilityLabel("Frame \(index + 1) of \(frames.count)")
                }
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 12)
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
            BarGlyph(symbol: .bin, label: "Delete") { doomed = current }.padding(.leading, -BarGlyph.inset)
                .confirmationDialog(Self.deleteTitle(frame: (frames.firstIndex { $0.id == doomed } ?? 0) + 1),
                                    isPresented: Binding(get: { doomed != nil }, set: { if !$0 { doomed = nil } }),
                                    titleVisibility: .visible) {
                    Button("Delete Frame", role: .destructive) { [doomed] in delete(doomed) }
                } message: {
                    Text(Self.deleteMessage(inPhotos: frames.first { $0.id == doomed }.map(model.inPhotos) ?? false,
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
                        .modifier(BesideBin())
                }
            }
            Spacer(minLength: 8)
            CapsuleKey(title: "Edit", symbol: .edit, lit: true) { editing = negative }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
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
            catch { ControlHaptics.shared.play(.refused); failure = "The frame could not be deleted." }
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
                     onShallow: { if deep || sharp != nil { deep = false; sharp = nil } })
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

    func makeUIView(context: Context) -> ZoomScroll { ZoomScroll() }
    func updateUIView(_ view: ZoomScroll, context: Context) {
        view.animates = animates; view.onTap = onTap; view.onDeep = onDeep; view.onShallow = onShallow; view.onClose = onClose
        view.show(image)
    }
}

final class ZoomScroll: UIScrollView, UIScrollViewDelegate {
    private let imageView = UIImageView()
    var animates = true
    var onTap: () -> Void = {}
    var onDeep: () -> Void = {}                 // the zoom passed 1.5x
    var onShallow: () -> Void = {}              // the zoom came back to 1x: the large develop can go
    var onClose: (Bool) -> Void = { _ in }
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
        if !isZooming { onClose(zoomScale > 1) }
        if zoomScale > 1.5 { onDeep() } else if zoomScale <= 1, !isZooming { onShallow() }   // a double-tap back to 1x
    }
    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) { onClose(true) }
    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        onClose(scale > 1)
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

/// The gap after the bin; none on the Duo, where the bin is in the side strip.
private struct BesideBin: ViewModifier {
    @Environment(\.sideStrip) private var strip
    func body(content: Content) -> some View { content.padding(.leading, strip ? 0 : 8) }
}
