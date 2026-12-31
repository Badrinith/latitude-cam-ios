import CoreImage
import CoreMedia
import ImageIO
import CoreVideo
import QuartzCore
import Foundation
import LatitudeKit
import os
import Synchronization

/// A moving test picture for the simulator and for tests: a dim room with a bright window that slowly brightens and dims.
/// It simulates a fixed-lens phone camera: automatic exposure is 1/60 at ISO 100, and a manual exposure brightens or darkens
/// the picture by its difference from that in stops, which it reports as the meter offset.
@MainActor final class SyntheticFeed: FrameSource, LensCamera, FilmCamera {
    private(set) var status: FeedStatus = .starting {
        didSet { if status != oldValue { onStatus?(status) } }
    }
    var onStatus: (@MainActor (FeedStatus) -> Void)?
    var onFrame: (@Sendable (CameraFrame) -> Void)? {
        get { painter.sink.withLock { $0.onFrame } }
        set { painter.sink.withLock { $0.onFrame = newValue } }
    }

    private let painter: Painter
    private var interval: DispatchTimeInterval
    private let still: (size: CGSize, interval: DispatchTimeInterval)     // the picture for photographs
    private var timer: DispatchSourceTimer?, voice: DispatchSourceTimer?
    private var isFilming = false
    private weak var previewLayer: CALayer?
    private var follow: Task<Void, Never>?

    private(set) var limits: CameraLimits {
        didSet { if limits != oldValue { onLimits?(limits) } }
    }
    var onLimits: (@MainActor (CameraLimits) -> Void)?     // called when the lens changes: the front camera's limits are narrower
    let lenses = Lens.synthetic
    let macro: Lens? = Lens.syntheticMacro
    private(set) var lens: Lens?
    var runs: String? { lens?.device }
    var onReadback: (@MainActor (CameraReadback) -> Void)?
    var onRefused: (@MainActor (ControlKey) -> Void)?
    private(set) var readback = CameraReadback(shutter: SyntheticFeed.autoShutter, iso: SyntheticFeed.autoISO, aperture: 1.78, lensPosition: SyntheticFeed.autoFocus,
                                               kelvin: SyntheticFeed.autoKelvin, meterOffset: 0, isLocked: false)
    private let refusesLockedISO: Bool
    private var exposure = ExposureCommand.automatic, focus: Double?, kelvin: Double?, tint = 0.0, locked = false, bias = 0.0
    private var landing: Task<Void, Never>?   // the next readback; commands given before it lands land together, the latest of each

    private static let autoShutter = 1.0 / 60, autoISO = 100.0, autoFocus = 0.5, autoKelvin = 5500.0

    /// No RAW here: every still is the processed HEIF or JPEG. The back lenses claim 48 MP so the full-resolution setting can be shown.
    var stillAbilities: StillAbilities { StillAbilities(sensorRAW: false, proRAW: false, fullMegapixels: lens?.front == true ? 12 : 48, flash: true, torch: lens?.front != true) }
    var failNextCapture: StillError?                                         // the next capture throws this, once
    private let stills = OneAtATime()

    init(size: CGSize = CGSize(width: 1440, height: 1920), framesPerSecond: Int = 30, refusesLockedISO: Bool = false) {
        painter = Painter(width: Int(size.width), height: Int(size.height))
        interval = .nanoseconds(1_000_000_000 / max(framesPerSecond, 1))
        still = (size, interval)
        self.refusesLockedISO = refusesLockedISO
        let chosen = Lens.chosen(id: Preferences.lens, in: Lens.synthetic)
        limits = Self.limits(front: chosen?.front == true, refusesLockedISO: refusesLockedISO)
        lens = chosen
        painter.sink.withLock { $0.mirrored = chosen?.front == true }
        #if DEBUG
        if ProcessInfo.processInfo.environment["LAT2_FAIL_CAPTURE"] == "1" { failNextCapture = .interrupted("A call is using the camera.") }
        #endif
    }

    /// The front camera has a narrower ISO range and a fixed focus, so a lens change moves the ladders as a real camera's does.
    /// LAT2_APERTURE=1 (debug builds, as a launch argument or in the environment) gives the back lens a variable aperture, as the
    /// iPhone 18 Pro's, for screenshots; the front stays fixed.
    private static func limits(front: Bool, refusesLockedISO: Bool) -> CameraLimits {
        let variable = !front && variableAperture
        return CameraLimits(
            abilities: ExposureAbilities(canLockISO: !refusesLockedISO, canSetShutterWithAutoISO: false, hasVariableAperture: variable),
            shutterFastest: 1.0 / 8000, shutterSlowest: 1, isoLowest: 32, isoHighest: front ? 2000 : 6400,
            apertureStops: variable ? [1.4, 2, 2.8, 4, 5.6] : [front ? 1.9 : 1.78], kelvinCoolest: 2800, kelvinWarmest: 8400, canSetFocus: !front)
    }

    private static var variableAperture: Bool {
        #if DEBUG
        let p = ProcessInfo.processInfo
        return p.environment["LAT2_APERTURE"] == "1" || p.arguments.contains("LAT2_APERTURE=1")
        #else
        return false
        #endif
    }

    /// The front camera's picture is mirrored, as the system camera's preview is.
    func choose(_ lens: Lens) {
        guard lenses.contains(lens) || lens == macro, lens != self.lens else { return }
        self.lens = lens
        if lens != macro { Preferences.lens = lens.id }
        painter.sink.withLock { $0.mirrored = lens.front }
        limits = Self.limits(front: lens.front, refusesLockedISO: refusesLockedISO)
        land()   // the last commands again, within the new limits
    }

    /// The drawn scene has one field: only the lens is followed.
    func zoom(to zoom: Double, settled: Bool) {
        if let at = Lens.at(zoom, in: lenses.filter { !$0.front }, running: lens?.device, settled: settled) { choose(at.counts) }
    }

    // MARK: Filming: a 1080p picture, which the Mac can paint in time, and a hum that swells and fades.

    var onSound: (@Sendable (CMSampleBuffer, [Float]) -> Void)? {
        get { painter.sink.withLock { $0.onSound } }
        set { painter.sink.withLock { $0.onSound = newValue } }
    }
    var levelling: (turn: CGFloat, mirrored: Bool) { (0, lens?.front == true) }
    func askForSound() async -> Bool { true }
    func hold(_ on: Bool) {}
    func roll(_ on: Bool) {}
    /// HEVC alone, as on most phones; LAT2_PRO=1 (debug builds) films as an 18 Pro does, its Log in greys.
    var offers: [ClipKind] = {
        #if DEBUG
        if ProcessInfo.processInfo.environment["LAT2_PRO"] == "1" { return ClipKind.allCases }
        #endif
        return [.hevc]
    }()
    func kinds(at rate: Int) -> [ClipKind] { offers }
    func film(at rate: Int?, log: Bool) {
        isFilming = rate != nil
        interval = rate.map { .nanoseconds(1_000_000_000 / $0) } ?? still.interval
        let size = rate == nil ? still.size : CGSize(width: 1080, height: 1920)
        painter.sink.withLock { $0.size = size; $0.inLog = log && rate != nil }
        if timer != nil { stop(); start() }
    }

    /// The picture as it is now, as a HEIF (or a JPEG where the format asks), with the simulated exposure as its metadata.
    func capture(_ size: StillSize, _ format: StillFormat) async throws -> CapturedStill {
        try await stills.run { [self] in
            guard timer != nil else { throw StillError.notReady }
            if let failure = failNextCapture { failNextCapture = nil; throw failure }
            let r = readback
            let metadata = CaptureMetadata(shotAt: Date(), exposureSeconds: r.shutter, iso: r.iso, fNumber: r.aperture, model: "Simulator")
            let jpeg = StillPlan.plan(format, size, abilities: stillAbilities).processed == .jpeg
            return CapturedStill(files: [.processed: try await painter.still(jpeg: jpeg)], metadata: metadata)
        }
    }

    /// A value that is not finite and above zero is dropped, as the camera feed drops it.
    func setExposure(_ command: ExposureCommand) {
        if case let .manual(shutter, iso, aperture) = command {
            for case let .value(v) in [shutter, iso, aperture] where !(v.isFinite && v > 0) { return }
        }
        exposure = command; land()
    }
    func setBias(_ stops: Double) { guard stops.isFinite else { return }; bias = stops; land() }
    func setFocus(lensPosition: Double?) { guard lensPosition?.isFinite != false else { return }; focus = lensPosition; land() }
    func setWhiteBalance(kelvin: Double?, tint: Double) {
        guard kelvin.map({ $0.isFinite && $0 > 0 }) != false, tint.isFinite else { return }
        self.kelvin = kelvin; self.tint = kelvin == nil ? 0 : tint; land()
    }
    /// The simulated sensor has unit gains, so the card's ratios are the correction: a warm card needs blue boosted over red, which is a lower kelvin.
    func measureWhite(centre: SIMD3<Double>) async -> (kelvin: Double, tint: Double)? {
        guard let g = GreyCard.gains(current: [1, 1, 1], centre: centre, maxGain: 4) else { return nil }
        let k = min(max(Self.autoKelvin * g.x / g.z, limits.kelvinCoolest), limits.kelvinWarmest), t = 50 * log2(g.y)
        setWhiteBalance(kelvin: k, tint: t)
        return (k, t)
    }
    func setLocked(_ locked: Bool) { self.locked = locked; land() }

    private func land() {
        guard landing == nil else { return }
        landing = Task { [weak self] in self?.apply() }
    }

    /// The lens rest freezes exposure and focus; unlocking applies the last commands again.
    private func apply() {
        landing = nil
        var r = readback
        r.isLocked = locked
        if !locked {
            // A variable lens set to a stop reports it, and on automatic its widest; a fixed lens is told only `.held` and stays put.
            if limits.abilities.hasVariableAperture, let widest = limits.apertureStops.first {
                switch exposure {
                case let .manual(_, _, .value(a)): r.aperture = a
                case .manual(_, _, .held): break
                default: r.aperture = widest
                }
            }
            switch exposure {
            case .automatic:
                (r.shutter, r.iso) = (Self.autoShutter, Self.autoISO)
            case let .manual(shutter, iso, _):
                // Like a camera that can neither lock ISO nor choose it beside a set shutter: it refuses a set ISO, and then a set
                // shutter, and keeps on as it was.
                let refusedPart: ControlKey? = if case .value = iso { .iso } else if case .value = shutter { .shutter } else { nil }
                if refusesLockedISO, let part = refusedPart {
                    onRefused?(part)
                    break
                }
                if case let .value(s) = shutter { r.shutter = min(max(s, limits.shutterFastest), limits.shutterSlowest) }
                // An automatic ISO brings the meter back to zero as far as its range allows.
                let automatic = min(max(Self.autoISO * Self.autoShutter / r.shutter, limits.isoLowest), limits.isoHighest)
                switch iso {
                case .automatic: r.iso = automatic
                case .held: break
                case let .value(i): r.iso = min(max(i, limits.isoLowest), limits.isoHighest)
                }
            }
            r.lensPosition = focus.map { min(max($0, 0), 1) } ?? Self.autoFocus
        }
        r.tint = tint
        r.kelvin = kelvin.map { min(max($0, limits.kelvinCoolest), limits.kelvinWarmest) } ?? Self.autoKelvin
        r.meterOffset = log2(r.shutter * r.iso / (Self.autoShutter * Self.autoISO))
        readback = r
        // Automatic exposure aims off its meter by the bias, so the picture runs that much brighter; a set exposure ignores it.
        let lift = if case .automatic = exposure { bias } else { 0.0 }
        let (stops, warmth) = (r.meterOffset + lift, (r.kelvin - Self.autoKelvin) / (limits.kelvinWarmest - Self.autoKelvin))
        painter.sink.withLock { $0.stops = stops; $0.warmth = warmth }
        onReadback?(r)
    }

    func start() {
        guard timer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: painter.queue)
        timer.schedule(deadline: .now(), repeating: interval)
        timer.setEventHandler { @Sendable [painter] in painter.paint() }   // runs on the painter's queue, never the main actor
        timer.resume()
        self.timer = timer
        if isFilming {
            let voice = DispatchSource.makeTimerSource(queue: painter.queue)
            voice.schedule(deadline: .now(), repeating: .milliseconds(50))
            voice.setEventHandler { @Sendable [painter] in painter.hum() }
            voice.resume()
            self.voice = voice
        }
        follow = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }   // ends with the feed
                readShape()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        status = FeedState.next(status, .started)
        land()   // the last commands again, as a camera would after a restart
    }

    func stop() {
        timer?.cancel(); voice?.cancel()
        timer = nil; voice = nil
        follow?.cancel()
        follow = nil
        status = FeedState.next(status, .stopped)
    }

    /// No frames until the layer has a size: a frame of the wrong shape would set the layout, and the layout the layer.
    func attach(previewLayer: CALayer) {
        self.previewLayer = previewLayer
        painter.sink.withLock { $0.wide = nil }
        Task { [weak self] in self?.readShape() }   // next turn of the main actor, once the layer has been laid out
    }

    /// There is no camera to turn: the frames take the shape of the window the layer is shown in (wide bounds, wide frames).
    /// The window's, not the layer's own: the layout sizes the layer from the frames, so its own shape would never change.
    private func readShape() {
        var root = previewLayer
        while let up = root?.superlayer { root = up }
        guard let bounds = root?.bounds, bounds.width > 0, bounds.height > 0 else { return }
        painter.sink.withLock { $0.wide = bounds.width > bounds.height }
    }
}

/// Paints frames on its own queue.
// @unchecked: `pool`, `poolSize` and `context` are touched only on `queue`; what the main actor sets is in the `sink` Mutex.
private final class Painter: @unchecked Sendable {
    struct Sink {
        var onFrame: (@Sendable (CameraFrame) -> Void)?
        var onSound: (@Sendable (CMSampleBuffer, [Float]) -> Void)?
        var size: CGSize          // upright
        var wide: Bool? = false
        var stops = 0.0     // the exposure's difference from the meter
        var warmth = 0.0    // -1 (2800 K, blue) ... 0 (5500 K) ... 1 (8400 K, amber)
        var inLog = false      // 10-bit Apple Log frames
        var mirrored = false   // the front camera: the patches run the other way
    }

    let sink: Mutex<Sink>
    let queue = DispatchQueue(label: "Latitude2.synthetic.frames", qos: .userInitiated)   // the main actor waits on `sink`: no inversion
    private let started = Date()
    private var pool: CVPixelBufferPool?
    private var poolSize = (0, 0)
    private var sung = 0                // sound frames given so far
    private var failed = false          // the first failure is logged, later ones are not
    private lazy var context = CIContext()
    /// LAT2_FEED_IMAGE=<path> (debug builds): a picture shown in place of the test room, for App Store screenshots.
    private let scene: CGImage?

    init(width: Int, height: Int) {
        sink = Mutex(Sink(size: CGSize(width: width, height: height)))
        #if DEBUG
        scene = ProcessInfo.processInfo.environment["LAT2_FEED_IMAGE"].flatMap { path in
            CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
        }
        #else
        scene = nil
        #endif
    }

    func paint() {
        let (onFrame, wide) = sink.withLock { ($0.onFrame, $0.wide) }
        guard let onFrame, let wide, var buffer = draw(wide: wide) else { return }
        let log = sink.withLock { $0.inLog } ? Self.log(buffer) : nil
        if let log { buffer = log }
        onFrame(CameraFrame(buffer: buffer, colour: log == nil ? .sRGB : .appleLog, size: CGSize(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer)),
                            time: CMClockGetTime(CMClockGetHostTimeClock())))
    }

    /// The picture's greys as a phone's Log frame: 10-bit 4:2:2, labelled as the camera labels its own.
    private static func log(_ bgra: CVPixelBuffer) -> CVPixelBuffer? {
        let w = CVPixelBufferGetWidth(bgra), h = CVPixelBufferGetHeight(bgra)
        guard let made = SyntheticFeed.logFrame(w, h) else { return nil }
        CVPixelBufferLockBaseAddress(bgra, .readOnly); CVPixelBufferLockBaseAddress(made, [])
        defer { CVPixelBufferUnlockBaseAddress(made, []); CVPixelBufferUnlockBaseAddress(bgra, .readOnly) }
        guard let from = CVPixelBufferGetBaseAddress(bgra), let to = CVPixelBufferGetBaseAddressOfPlane(made, 0) else { return nil }
        let row = CVPixelBufferGetBytesPerRow(bgra), line = CVPixelBufferGetBytesPerRowOfPlane(made, 0)
        logCodes.withUnsafeBufferPointer { codes in
            for y in 0..<h {
                let p = (from + y * row).assumingMemoryBound(to: UInt8.self), q = (to + y * line).assumingMemoryBound(to: UInt16.self)
                for x in 0..<w { q[x] = codes[Int(p[x * 4 + 1])] }
            }
        }
        return made
    }
    private static let logCodes: [UInt16] = (0..<256).map { i in
        let v = Double(i) / 255, light = v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        return UInt16((64 + 876 * (light < 0.01 ? 47.28711236 * pow(light + 0.05641088, 2) : 0.08550479 * log2(light + 0.00964052) + 0.69336945)).rounded()) << 6
    }

    /// A twentieth of a second of a 220 Hz tone, stereo, the left a little louder.
    func hum() {
        guard let onSound = sink.withLock({ $0.onSound }) else { return }
        let swell = 0.25 + 0.2 * sin(Date().timeIntervalSince(started) * 2)
        if let made = SyntheticFeed.tone(from: sung, frames: 2400, loud: swell, at: CMClockGetTime(CMClockGetHostTimeClock())) {
            onSound(made, [Float(20 * log10(swell)), Float(20 * log10(swell * 0.6))])
        }
        sung += 2400
    }

    /// A frame painted now, written as a HEIF (or JPEG) to a new temporary file. Painted even when no one is watching the frames.
    func still(jpeg: Bool = false) async throws -> URL {
        try await withCheckedThrowingContinuation { done in
            queue.async { [self] in
                done.resume(with: Result {
                    guard let buffer = draw(wide: sink.withLock { $0.wide } ?? false, isStill: true) else { throw StillError.failed("The camera could not take the photograph.") }
                    let colour = CGColorSpace(name: CGColorSpace.sRGB)!   // a named system space: always there
                    var file: URL?
                    do {
                        let made = try StillFiles.make(jpeg ? "jpg" : "heic")
                        file = made
                        if jpeg {
                            try context.writeJPEGRepresentation(of: CIImage(cvPixelBuffer: buffer), to: made, colorSpace: colour)
                        } else {
                            try context.writeHEIFRepresentation(of: CIImage(cvPixelBuffer: buffer), to: made, format: .RGBA8, colorSpace: colour)
                        }
                        return made
                    } catch {
                        if let file { try? FileManager.default.removeItem(at: file) }   // nothing half-written is left behind
                        throw StillError.failed("The photograph could not be written.")
                    }
                })
            }
        }
    }

    /// The picture filling the frame (cropped to its shape), darkened by an exposure under the meter; over it is left as it is.
    private func paint(_ scene: CGImage, into buffer: CVPixelBuffer, w: Int, h: Int, stops: Double, mirrored: Bool) -> CVPixelBuffer? {
        let locked = CVPixelBufferLockBaseAddress(buffer, [])
        guard locked == kCVReturnSuccess else { fail("lock", locked); return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let cg = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: w, height: h, bitsPerComponent: 8,
                                 bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                 bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { fail("scene context", kCVReturnError); return nil }
        let scale = max(Double(w) / Double(scene.width), Double(h) / Double(scene.height))
        let (sw, sh) = (Double(scene.width) * scale, Double(scene.height) * scale)
        if mirrored { cg.translateBy(x: CGFloat(w), y: 0); cg.scaleBy(x: -1, y: 1) }
        cg.interpolationQuality = .high
        cg.draw(scene, in: CGRect(x: (Double(w) - sw) / 2, y: (Double(h) - sh) / 2, width: sw, height: sh))
        if stops < 0 {
            cg.setFillColor(CGColor(gray: 0, alpha: 1 - pow(2, stops)))
            cg.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }
        return buffer
    }

    /// A still is never mirrored, as the real front camera's is not.
    private func draw(wide: Bool, isStill: Bool = false) -> CVPixelBuffer? {
        let (stops, warmth, mirrored, size) = sink.withLock { ($0.stops, $0.warmth, $0.mirrored && !isStill, $0.size) }
        let (w, h) = wide ? (Int(size.height), Int(size.width)) : (Int(size.width), Int(size.height))
        guard let buffer = makeBuffer(w, h) else { return nil }
        if let scene { return paint(scene, into: buffer, w: w, h: h, stops: stops, mirrored: mirrored) }

        // A room shading from 1 stop under mid grey at the top to 6 under at the bottom, a soft-edged window that swings
        // between +0.5 and +2.5 stops over six seconds (8-bit sRGB tops out at +2.47), and five fixed patches below it at
        // -4, -2, 0, +2 and full white (+2.47, near the limit). Levels are sRGB codes for 0.18 x 2^stop in linear light.
        let phase = Date().timeIntervalSince(started) * 2 * .pi / 6
        func level(_ stop: Double) -> Double { Self.level(stop + stops) }
        func pixel(_ level: Double) -> UInt32 { Self.pixel(level, warmth: warmth) }
        let window = level(1.5 + sin(phase))
        let (x0, x1, y0, y1) = (Double(w) * 0.3, Double(w) * 0.7, Double(h) / 6, Double(h) / 2)
        let edge = max(2, Double(min(w, h)) / 40)      // the window's soft edge, in pixels
        let patches = (mirrored ? [9.0, 2, 0, -2, -4] : [-4.0, -2, 0, 2, 9]).map(level)
        let side = Double(w) / 8, gap = (Double(w) - 5 * side) / 6
        let (py0, py1) = (Int(Double(h) * 0.66), Int(Double(h) * 0.66 + side))

        let locked = CVPixelBufferLockBaseAddress(buffer, [])
        guard locked == kCVReturnSuccess else { fail("lock", locked); return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { fail("base address", kCVReturnError); return nil }
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        func ramp(_ d: Double) -> Double { min(1, max(0, d / edge)) }   // 0 outside, 1 a full edge inside
        for y in 0..<h {
            let row = (base + y * stride).assumingMemoryBound(to: UInt32.self)
            let room = level(-1 - 5 * Double(y) / Double(h))
            var pattern = pixel(room)
            memset_pattern4(row, &pattern, w * 4)
            let fy = Double(y) + 0.5, wy = min(ramp(fy - y0 + edge / 2), ramp(y1 + edge / 2 - fy))
            if wy > 0 {
                let a = max(0, Int(x0 - edge / 2)), b = min(w, Int(x1 + edge / 2) + 1)
                let inner = room + (window - room) * wy
                pattern = pixel(inner)
                memset_pattern4(row + a, &pattern, (b - a) * 4)
                let e = Int(edge) + 1   // only the soft edge pixels at each end differ from the inner level
                for x in Array(a..<min(b, a + e)) + Array(max(a, b - e)..<b) {
                    let fx = Double(x) + 0.5, wx = min(ramp(fx - x0 + edge / 2), ramp(x1 + edge / 2 - fx))
                    row[x] = pixel(room + (window - room) * wy * wx)
                }
            }
            if y >= py0 && y < py1 {
                for (i, level) in patches.enumerated() {
                    let a = Int(gap + Double(i) * (side + gap)), b = min(w, Int(gap + Double(i) * (side + gap) + side))
                    pattern = pixel(level)
                    memset_pattern4(row + a, &pattern, (b - a) * 4)
                }
            }
        }
        return buffer
    }

    /// The sRGB code (0...255) of a grey `stop` stops from mid grey, clipped at white.
    private static func level(_ stop: Double) -> Double {
        let linear = min(1, 0.18 * pow(2, stop))
        return 255 * (linear <= 0.0031308 ? 12.92 * linear : 1.055 * pow(linear, 1 / 2.4) - 0.055)
    }

    /// BGRA in memory; `warmth` tints the grey towards amber (positive) or blue (negative).
    private static func pixel(_ level: Double, warmth: Double) -> UInt32 {
        func code(_ v: Double) -> UInt32 { UInt32(min(255, max(0, v.rounded()))) }
        return 0xFF00_0000 | code(level * (1 + 0.2 * warmth)) << 16 | code(level) << 8 | code(level * (1 - 0.2 * warmth))
    }

    private func makeBuffer(_ w: Int, _ h: Int) -> CVPixelBuffer? {
        if pool == nil || poolSize != (w, h) {
            let attributes: [CFString: Any] = [
                kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey: w, kCVPixelBufferHeightKey: h,
                kCVPixelBufferMetalCompatibilityKey: true,
                kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
            ]
            pool = nil
            let made = CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool)
            guard made == kCVReturnSuccess else { fail("pool", made); return nil }
            poolSize = (w, h)
        }
        guard let pool else { return nil }
        var buffer: CVPixelBuffer?
        let made = CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        guard made == kCVReturnSuccess else { fail("buffer", made); return nil }
        return buffer
    }

    private func fail(_ step: String, _ code: CVReturn) {
        guard !failed else { return }
        failed = true
        Logger(subsystem: "com.latitude.cam.two", category: "synthetic").error("synthetic feed \(step, privacy: .public) failed: \(code, privacy: .public)")
    }
}
extension SyntheticFeed {
    /// An Apple Log frame of the grey whose ten-bit code is `luma`, without colour.
    nonisolated static func logFrame(_ w: Int, _ h: Int, luma: UInt16 = 64) -> CVPixelBuffer? {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange, [kCVPixelBufferMetalCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &made)
        guard let made else { return nil }
        CVPixelBufferLockBaseAddress(made, []); defer { CVPixelBufferUnlockBaseAddress(made, []) }
        for (i, code) in [luma, 512].enumerated() {
            var pattern = UInt32(code << 6) << 16 | UInt32(code << 6)
            guard let base = CVPixelBufferGetBaseAddressOfPlane(made, i) else { return nil }
            memset_pattern4(base, &pattern, CVPixelBufferGetBytesPerRowOfPlane(made, i) * CVPixelBufferGetHeightOfPlane(made, i))
        }
        CVBufferSetAttachment(made, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_2020, .shouldPropagate)
        CVBufferSetAttachment(made, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_2020, .shouldPropagate)
        CVBufferSetAttachment(made, kCVImageBufferLogTransferFunctionKey, kCVImageBufferLogTransferFunction_AppleLog, .shouldPropagate)
        return made
    }
    /// 16-bit stereo, 48 kHz, 220 Hz, the right channel softer.
    nonisolated static func tone(from start: Int, frames: Int, loud: Double, at time: CMTime) -> CMSampleBuffer? {
        var kind = AudioStreamBasicDescription(mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
                                               mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 2, mBitsPerChannel: 16, mReserved: 0)
        let samples = (0..<frames).flatMap { i -> [Int16] in
            let v = sin(Double(start + i) * 2 * .pi * 220 / 48_000) * loud * 32_000
            return [Int16(v), Int16(v * 0.6)]
        }
        var format: CMAudioFormatDescription?, block: CMBlockBuffer?, made: CMSampleBuffer?
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &kind, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &format)
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: samples.count * 2, blockAllocator: nil, customBlockSource: nil, offsetToData: 0,
                                           dataLength: samples.count * 2, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
        guard let format, let block else { return nil }
        CMBlockBufferReplaceDataBytes(with: samples, blockBuffer: block, offsetIntoDestination: 0, dataLength: samples.count * 2)
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: frames, presentationTimeStamp: time,
                                                             packetDescriptions: nil, sampleBufferOut: &made)
        return made
    }
}
