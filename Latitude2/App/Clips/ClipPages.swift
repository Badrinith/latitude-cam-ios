import AVFoundation
import SwiftUI

/// The clips, newest first, each with its length.
struct ClipsGrid: View {
    let model: GalleryModel, columns: Int

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: columns), spacing: 4) {
            ForEach(model.clips) { c in
                NavigationLink(value: GalleryRoute.clip(c.id)) { ClipThumb(clip: c, model: model) }.buttonStyle(PressStyle(click: .tick)).opens(c.id).settlesIn()
            }
        }
    }
}

private struct ClipThumb: View {
    let clip: Clip, model: GalleryModel
    @State private var image: CGImage?
    var body: some View {
        Color.clear.aspectRatio(1, contentMode: .fit)
            .overlay { if let image { Image(decorative: image, scale: 1).resizable().scaledToFill().transition(.opacity) } else { GalleryStyle.plate } }
            .overlay(alignment: .bottomTrailing) {
                Text(ClipModel.time(Int(clip.seconds.rounded()))).font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.white)
                    .padding(.horizontal, 7).padding(.vertical, 3).background(.black.opacity(0.6), in: .capsule).padding(5)
            }
            .clipShape(.rect(cornerRadius: 5)).contentShape(.rect)
            .task(id: clip) { let made = await model.library.poster(of: clip.id, longEdge: 480); model.stills[clip.id] = made; withAnimation(Motion.slide) { image = made } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Clip, \(FrameViewer.dateLine(clip.made))").accessibilityValue(ClipModel.time(Int(clip.seconds.rounded()))).accessibilityAddTraits(.isButton)
    }
}

/// One clip full size: a tap plays it, a finger along its film winds it, a swipe goes to the next one.
struct ClipViewer: View {
    let model: GalleryModel
    @State private var current: String?
    @State private var player = ClipPlayer()
    @State private var asset: AVAsset?
    @State private var shown: String?                 // the clip the player holds
    @State private var facts = ""
    @State private var bin = BinRun()
    @State private var pager = 0                      // as in FrameViewer
    @State private var editing: Clip?
    @State private var shared: Shared?
    @State private var failure: String?
    @State private var right: CGFloat?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    #if DEBUG
    private static var jumped = false
    #endif
    private struct Shared: Identifiable { let url: URL; var id: URL { url } }
    init(model: GalleryModel, start: String) { self.model = model; _current = State(initialValue: start) }

    private var index: Int? { model.clips.firstIndex { $0.id == current } }
    private var clip: Clip? { index.map { model.clips[$0] } }

    /// "3840 × 2160, 30 frames a second, 84 MB".
    static func facts(size: CGSize, rate: Double, kind: ClipKind = .hevc, bytes: Int?) -> String {
        "\(Int(size.width)) × \(Int(size.height)), \(Int(rate)) frames a second" + (kind == .hevc ? "" : ", \(kind.title)") + (bytes.map { ", " + ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) } ?? "")
    }

    var body: some View { page.sideStripHost().runsIntoBin(bin).grows(from: current ?? "") }

    private var page: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                BackKeys(label: "Clips") { dismiss() }
                Spacer(minLength: 0)
                BarGlyph(symbol: .share, label: "Share", action: share).disabled(asset == nil)
            }
            .padding(.horizontal, BarGlyph.margin).padding(.vertical, 4)
            TabView(selection: $current) {
                ForEach(model.clips) { c in
                    ZStack {
                        Poster(clip: c, library: model.library, still: model.stills[c.id])
                        if c.id == shown { ClipPicture(player: player.player) }
                    }
                    .opacity(c.id == bin.leaving ? 0 : 1)
                    .passesBy()
                    .contentShape(.rect).onTapGesture { play() }
                    .tag(Optional(c.id))
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .coordinateSpace(.named(PassesBy.pager))
            .id(pager).transition(.asymmetric(insertion: .opacity, removal: .identity))
            .swipesToCamera(current == model.clips.last?.id && bin.leaving == nil)
            .roomOf(bin)
            .opens("editing")
            .overlay {
                GlassKey(name: player.isPlaying ? "Pause" : "Play", action: play) { CameraMark(player.isPlaying ? .pause : .play, size: 26) }.scaleEffect(1.45)
                    .opacity(player.isPlaying || asset == nil || current == bin.leaving ? 0.011 : 1).allowsHitTesting(!player.isPlaying && asset != nil)      // still there for VoiceOver
                    .animation(Motion.of(Motion.key, reduceMotion), value: player.isPlaying)
            }
            VStack(spacing: 0) {
                if let clip {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(FrameViewer.dateLine(clip.made)).font(Barrel.title(20)).foregroundStyle(ControlStyle.text).lineLimit(1).minimumScaleFactor(0.7)
                            Spacer(minLength: 8)
                            Text("\(ClipModel.time(Int(player.seconds))) of \(ClipModel.time(Int(clip.seconds.rounded())))").galleryLabel().monospacedDigit()
                        }
                        Text(facts.isEmpty ? " " : facts).galleryLabel().lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .padding(.top, 14).accessibilityElement(children: .combine)
                }
                ClipStrip(asset: asset, length: player.length, seconds: player.seconds, seek: { player.pause(); player.seek($0) }).padding(.vertical, 14)
                HStack(spacing: 0) {
                    BarGlyph(symbol: .bin, label: "Delete", bin: bin, action: delete).padding(.leading, -BarGlyph.inset)
                    Spacer(minLength: 8)
                    CapsuleKey(title: "Edit", symbol: .edit, lit: true) { player.pause(); editing = clip }.disabled(asset == nil)
                }
                .padding(.bottom, 8)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: right == nil ? .infinity : 560).frame(maxWidth: .infinity)
            .inRightPane(right)
        }
        .background(Color.black.ignoresSafeArea())
        .background { RightPaneReader(right: $right) }
        .toolbar(.hidden, for: .navigationBar)
        .task(id: clip) { await open() }
        .onDisappear { player.close(); try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        .onChange(of: phase) { _, now in if now != .active { player.pause() } }
        .onChange(of: model.clips.map(\.id)) { old, new in
            guard let current, !new.contains(current) else { return }
            guard let next = FrameViewer.clamp(old.firstIndex(of: current) ?? 0, count: new.count) else { return dismiss() }
            self.current = new[next]
            if reduceMotion { withAnimation(Motion.of(Motion.slide, true)) { pager += 1 } }
        }
        .onChange(of: current) { ControlHaptics.shared.play(.fullStop) }
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) { Button("OK", role: .cancel) {} }
        .sheet(item: $shared) { ShareSheet(urls: [$0.url]).presentationDetents([.medium, .large]) }
        .fullScreenCover(item: $editing) { c in
            ClipEditor(clip: c, library: model.library, still: model.stills[c.id]) { saved in editing = nil; if saved { Task { await model.loadClips() } } }.grows(from: "editing", held: true)
        }
    }

    private func play() { ControlHaptics.shared.play(.keyClick); player.toggle() }

    private func open() async {
        player.close(); asset = nil; shown = nil; facts = ""
        guard let clip else { return }
        do {
            let source = try await ClipSource(model.library.movie(clip.id))
            guard !Task.isCancelled else { return }
            player.show(AVPlayerItem(asset: source.asset), length: source.seconds)
            asset = source.asset; shown = clip.id
            #if DEBUG
            if ProcessInfo.processInfo.environment["LAT2_GALLERY"] == "clipedit", !Self.jumped { Self.jumped = true; editing = clip }
            #endif
            facts = Self.facts(size: source.size, rate: source.rate, kind: source.kind, bytes: (source.asset as? AVURLAsset).flatMap { try? $0.url.resourceValues(forKeys: [.fileSizeKey]).fileSize })
        } catch { if !Task.isCancelled { ControlHaptics.shared.play(.refused); failure = "This clip could not be opened. If it is in iCloud, check the connection." } }
    }

    /// A copy under a plain name: the share sheet reads the file after Photos may have moved its own.
    private func share() {
        guard let clip, let from = (asset as? AVURLAsset)?.url else { return }
        player.pause()
        Task {
            let to = URL.temporaryDirectory.appendingPathComponent("Film-Prograph \(FrameViewer.dateLine(clip.made).replacingOccurrences(of: ":", with: ".")).mov")
            let done = await Task.detached { try? FileManager.default.removeItem(at: to); return (try? FileManager.default.copyItem(at: from, to: to)) != nil }.value
            if done { shared = Shared(url: to) } else { ControlHaptics.shared.play(.refused); failure = "The clip could not be shared. Free some storage and try again." }
        }
    }

    /// The picture at `time`, upright.
    private static func picture(of asset: AVAsset?, at time: CMTime) async -> CGImage? {
        guard let asset else { return nil }
        let maker = AVAssetImageGenerator(asset: asset)
        maker.appliesPreferredTrackTransform = true; maker.maximumSize = CGSize(width: 1600, height: 1600)
        maker.requestedTimeToleranceBefore = .zero; maker.requestedTimeToleranceAfter = .zero
        for await made in maker.images(for: [time]) { return try? made.image }
        return nil
    }

    /// Photos asks before it deletes.
    private func delete() {
        guard let clip else { return }
        player.pause()
        Task {
            let image = await Self.picture(of: asset, at: player.player.currentTime()) ?? model.stills[clip.id], isLast = model.clips.count == 1
            do {
                guard try await model.library.delete(clip.id) else { return }
                await bin.take(image, of: clip.id, isLast: isLast, calm: reduceMotion)
                await model.loadClips()
            }
            catch { ControlHaptics.shared.play(.refused); failure = "The clip could not be deleted." }
        }
    }
}

struct Poster: View {
    let clip: Clip, library: PhotoLibrary, still: CGImage?
    @State private var image: CGImage?
    var body: some View {
        ZStack { Color.clear; if let image = image ?? still { Image(decorative: image, scale: 1).resizable().scaledToFit() } }
            .task(id: clip) { image = await library.poster(of: clip.id, longEdge: 1200) }
            .accessibilityHidden(true)
    }
}
