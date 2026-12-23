import AVFoundation
import LatitudeKit
import SwiftUI

/// Plays one clip, between two ends when it is being edited.
@MainActor @Observable final class ClipPlayer {
    @ObservationIgnored let player = AVPlayer()
    private(set) var seconds = 0.0
    private(set) var length = 0.0
    private(set) var isPlaying = false
    /// Goes round again at the end.
    @ObservationIgnored var loops = false
    @ObservationIgnored var speed = 1.0 { didSet { player.defaultRate = Float(speed); if isPlaying { player.rate = Float(speed) } } }
    /// What plays; the whole clip without it.
    @ObservationIgnored var bounds: ClosedRange<Double>? { didSet { player.currentItem?.forwardPlaybackEndTime = bounds.map { Self.time($0.upperBound) } ?? .invalid } }
    @ObservationIgnored private var clock: Any?
    @ObservationIgnored private var end: Task<Void, Never>?
    @ObservationIgnored private var wanted: Double?
    @ObservationIgnored private var isSeeking = false

    private static func time(_ s: Double) -> CMTime { CMTime(seconds: s, preferredTimescale: 600) }

    func show(_ item: AVPlayerItem, length: Double) {
        close()
        self.length = length; seconds = 0
        player.replaceCurrentItem(with: item)
        player.actionAtItemEnd = .pause
        clock = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] t in
            MainActor.assumeIsolated { if let self, self.isPlaying { self.seconds = t.seconds } }
        }
        end = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: AVPlayerItem.didPlayToEndTimeNotification, object: item).map({ _ in () }) { self?.ended() }
        }
    }
    /// Lets the clip go, and the sound with it.
    func close() {
        pause()
        if let clock { player.removeTimeObserver(clock) }
        clock = nil; end?.cancel(); end = nil; wanted = nil
        player.replaceCurrentItem(with: nil)
        length = 0
    }

    func toggle() { isPlaying ? pause() : play() }
    func play() {
        guard player.currentItem != nil else { return }
        // Heard with the ring switch off too, as a video is.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        let b = bounds ?? 0...length
        isPlaying = true
        if seconds < b.lowerBound - 0.02 || seconds > b.upperBound - 0.05 { return again() }
        player.play()
    }
    func pause() { isPlaying = false; player.pause() }

    private func again() {
        seconds = bounds?.lowerBound ?? 0
        player.seek(to: Self.time(seconds), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in if let self, self.isPlaying { self.player.play() } }
        }
    }
    private func ended() { if loops, isPlaying { again() } else { pause(); seconds = bounds?.upperBound ?? length } }

    /// To a moment, exactly. Under a finger the last place asked for wins; the ones between are passed over.
    func seek(_ s: Double) {
        seconds = min(max(s, 0), length)
        wanted = seconds
        next()
    }
    private func next() {
        guard !isSeeking, let to = wanted, player.currentItem != nil else { return }
        wanted = nil; isSeeking = true
        player.seek(to: Self.time(to), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in self?.isSeeking = false; self?.next() }
        }
    }
}

/// The clip's picture, in its own shape.
struct ClipPicture: UIViewRepresentable {
    let player: AVPlayer
    func makeUIView(context: Context) -> Layer { let v = Layer(); v.isUserInteractionEnabled = false; return v }
    func updateUIView(_ v: Layer, context: Context) { if v.shows.player !== player { v.shows.player = player } }
    final class Layer: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var shows: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

/// The clip's picture through an edit, drawn frame by frame as the player gives them; a paused frame is drawn again when the edit changes.
/// (A player's own video composition would do this, but the simulator plays none, so it could not be checked.)
struct EditedPicture: UIViewRepresentable {
    let output: AVPlayerItemVideoOutput, stands: CGImagePropertyOrientation, edit: ClipEdit
    static func output() -> AVPlayerItemVideoOutput {
        AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelBufferMetalCompatibilityKey as String: true])
    }
    func makeUIView(context: Context) -> Screen { Screen(output: output, stands: stands, edit: edit) }
    func updateUIView(_ v: Screen, context: Context) { if v.edit != edit { v.edit = edit; v.stale = true } }

    final class Screen: UIView {
        override class var layerClass: AnyClass { CAMetalLayer.self }
        private let output: AVPlayerItemVideoOutput, stands: CGImagePropertyOrientation
        var edit: ClipEdit, stale = false
        private(set) var film: CIImage?
        private var link: CADisplayLink?
        private let queue = MTLCreateSystemDefaultDevice()?.makeCommandQueue()
        private lazy var context = queue.map { CIContext(mtlCommandQueue: $0, options: [.cacheIntermediates: false]) }
        private let space = CGColorSpace(name: CGColorSpace.displayP3)!
        private var metal: CAMetalLayer { layer as! CAMetalLayer }

        init(output: AVPlayerItemVideoOutput, stands: CGImagePropertyOrientation, edit: ClipEdit) {
            self.output = output; self.stands = stands; self.edit = edit
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            metal.device = queue?.device; metal.pixelFormat = .bgra8Unorm; metal.framebufferOnly = false; metal.colorspace = space
        }
        required init?(coder: NSCoder) { nil }

        /// The link holds this view, so it stops when the view leaves the window.
        override func didMoveToWindow() {
            super.didMoveToWindow()
            link?.invalidate(); link = nil
            guard window != nil else { return }
            link = CADisplayLink(target: self, selector: #selector(tick)); link?.add(to: .main, forMode: .common)
        }
        override func layoutSubviews() {
            super.layoutSubviews()
            let s = traitCollection.displayScale, size = CGSize(width: (bounds.width * s).rounded(), height: (bounds.height * s).rounded())
            if size != metal.drawableSize { metal.drawableSize = size; stale = true }
        }
        @objc func tick() {
            let now = output.itemTime(forHostTime: CACurrentMediaTime())
            if output.hasNewPixelBuffer(forItemTime: now), let b = output.copyPixelBuffer(forItemTime: now, itemTimeForDisplay: nil) { film = CIImage(cvPixelBuffer: b).oriented(stands); stale = true }
            guard stale, let film, metal.drawableSize.width >= 1, metal.drawableSize.height >= 1, let context, let drawn = metal.nextDrawable(), let work = queue?.makeCommandBuffer() else { return }
            stale = false
            context.render(Self.fitted(edit.apply(to: film), to: metal.drawableSize), to: drawn.texture, commandBuffer: work, bounds: CGRect(origin: .zero, size: metal.drawableSize), colorSpace: space)
            work.present(drawn); work.commit()
        }
        static func fitted(_ i: CIImage, to size: CGSize) -> CIImage {
            i.clampedToExtent().transformed(by: CGAffineTransform(scaleX: size.width / i.extent.width, y: size.height / i.extent.height)).cropped(to: CGRect(origin: .zero, size: size))
        }
    }
}

/// The clip as a length of film: its frames between the perforations, and a white line where it plays. A finger along it winds the clip.
/// With `trim`, the two red ends cut it.
struct ClipStrip: View {
    let asset: AVAsset?, length: Double, seconds: Double
    let seek: (Double) -> Void
    var trim: Trim?
    struct Trim { let kept: ClosedRange<Double>, begin: () -> Void, start: (Double) -> Void, finish: (Double) -> Void, end: () -> Void }

    static let height: CGFloat = 56, grip: CGFloat = 16
    private enum Hold { case start, finish, line }
    @State private var frames: [CGImage?] = []
    @State private var hold: Hold?
    @State private var off: CGFloat = 0          // from the finger to what it holds
    @State private var was: Double?              // where the finger last had it, 0...1
    @GestureState private var touching = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.feel) private var feel

    /// `count` pictures spread evenly over the clip, each from the middle of its share.
    static func pictures(of asset: AVAsset, count: Int, longEdge: Int) async -> [CGImage?] {
        let maker = AVAssetImageGenerator(asset: asset), long = (try? await asset.load(.duration).seconds) ?? 0
        maker.appliesPreferredTrackTransform = true
        maker.maximumSize = CGSize(width: longEdge, height: longEdge)
        maker.requestedTimeToleranceBefore = CMTime(seconds: long / Double(count) / 2, preferredTimescale: 600); maker.requestedTimeToleranceAfter = maker.requestedTimeToleranceBefore
        let times = (0..<count).map { CMTime(seconds: long * (Double($0) + 0.5) / Double(count), preferredTimescale: 600) }
        var all = [CGImage?](repeating: nil, count: count)
        for await made in maker.images(for: times) { if let i = times.firstIndex(of: made.requestedTime) { all[i] = try? made.image } }
        return all
    }

    var body: some View {
        GeometryReader { g in
            let side = trim == nil ? 0 : Self.grip, w = max(1, g.size.width - 2 * side), h = g.size.height
            let x = { (s: Double) in side + w * CGFloat(length > 0 ? min(1, max(0, s / length)) : 0) }
            ZStack(alignment: .topLeading) {
                HStack(spacing: 1) {
                    ForEach(Array(frames.enumerated()), id: \.offset) { _, f in
                        Color.white.opacity(0.06).overlay { if let f { Image(decorative: f, scale: 1).resizable().scaledToFill() } }.clipped()
                    }
                }
                .padding(.vertical, 8).frame(width: w, height: h).background { FilmHoles().fill(Film.hole).background(Film.base) }
                .clipShape(.rect(cornerRadius: 5)).offset(x: side)
                if let k = trim?.kept {
                    let a = x(k.lowerBound), b = x(k.upperBound)
                    Color.black.opacity(0.62).frame(width: max(0, a - side), height: h).offset(x: side)
                    Color.black.opacity(0.62).frame(width: max(0, side + w - b), height: h).offset(x: b)
                    UnevenRoundedRectangle(topLeadingRadius: 8, bottomLeadingRadius: 8, bottomTrailingRadius: 8, topTrailingRadius: 8)
                        .strokeBorder(Film.red, lineWidth: 2).frame(width: max(0, b - a + 2 * side), height: h).offset(x: a - side)
                    grip(.start).offset(x: a - side); grip(.finish).offset(x: b)
                }
                Capsule().fill(.white).frame(width: 3, height: h + 8).shadow(color: .black.opacity(0.6), radius: 2).offset(x: x(seconds) - 1.5, y: -4)
                    .opacity(length > 0 ? 1 : 0)
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0)
                .updating($touching) { _, t, _ in t = true }
                .onChanged { v in
                    if hold == nil { take(v.startLocation.x, x) }
                    let s = Double((v.location.x + off - side) / w) * length, now = length > 0 ? min(1, max(0, s / length)) : 0
                    // A tick as each picture goes by, a thud at either end of the film.
                    if let was, let f = EditorFeel.slider(from: was, to: now, origin: -1, marks: Double(max(1, frames.count))) { feel(f) }
                    was = now
                    switch hold { case .start?: trim?.start(s); case .finish?: trim?.finish(s); case .line?: seek(s); case nil: break }
                })
            .onChange(of: touching) { _, t in if !t { if hold == .start || hold == .finish { trim?.end() }; hold = nil; was = nil } }
            .task(id: asset.map(ObjectIdentifier.init)) {
                guard let asset else { frames = []; return }
                let made = await Self.pictures(of: asset, count: max(4, Int(w / 44)), longEdge: 160)
                if !Task.isCancelled { withAnimation(Motion.of(Motion.slide, reduceMotion)) { frames = made } }
            }
        }
        .frame(height: Self.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Position in the clip").accessibilityValue("\(ClipModel.time(Int(seconds))) of \(ClipModel.time(Int(length.rounded())))")
        .accessibilityAdjustableAction { a in seek(seconds + (a == .increment ? 1 : -1) * max(1, length / 20)) }
    }

    /// The nearer end within reach, otherwise the line: that jumps to the finger.
    private func take(_ at: CGFloat, _ x: (Double) -> CGFloat) {
        off = 0; hold = .line
        guard let k = trim?.kept else { return feel(.tick) }
        let a = x(k.lowerBound), b = x(k.upperBound), toStart = abs(at - (a - Self.grip / 2)), toEnd = abs(at - (b + Self.grip / 2))
        if min(toStart, toEnd) < 26 { hold = toStart < toEnd ? .start : .finish; off = (toStart < toEnd ? a : b) - at; trim?.begin(); feel(.fullStop) } else { feel(.tick) }
    }
    private func grip(_ which: Hold) -> some View {
        UnevenRoundedRectangle(topLeadingRadius: which == .start ? 8 : 0, bottomLeadingRadius: which == .start ? 8 : 0, bottomTrailingRadius: which == .start ? 0 : 8, topTrailingRadius: which == .start ? 0 : 8)
            .fill(Film.red).frame(width: Self.grip, height: Self.height)
            .overlay { Capsule().fill(.white).frame(width: 3, height: hold == which ? 26 : 18) }
            .animation(Motion.of(Film.bead, reduceMotion), value: hold == which)
    }
}

/// The holes along both edges of a length of film.
private struct FilmHoles: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            var x: CGFloat = 5
            while x < r.width - 8 { for y in [2.5, r.height - 5.5] { p.addRoundedRect(in: CGRect(x: x, y: y, width: 5, height: 3), cornerSize: CGSize(width: 1, height: 1)) }; x += 11 }
        }
    }
}
