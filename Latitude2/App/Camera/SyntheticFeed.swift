import CoreVideo
import Foundation
import LatitudeKit
import os
import Synchronization

/// A moving test picture for the simulator and for tests: a dim room with a bright window that slowly brightens and dims.
@MainActor final class SyntheticFeed: FrameSource {
    private(set) var status: FeedStatus = .starting {
        didSet { if status != oldValue { onStatus?(status) } }
    }
    var onStatus: (@MainActor (FeedStatus) -> Void)?
    var onFrame: (@Sendable (CameraFrame) -> Void)? {
        get { painter.sink.withLock { $0.onFrame } }
        set { painter.sink.withLock { $0.onFrame = newValue } }
    }

    private let painter: Painter
    private let interval: DispatchTimeInterval
    private var timer: DispatchSourceTimer?

    init(size: CGSize = CGSize(width: 1440, height: 1920), framesPerSecond: Int = 30) {
        painter = Painter(width: Int(size.width), height: Int(size.height))
        interval = .nanoseconds(1_000_000_000 / max(framesPerSecond, 1))
    }

    func start() {
        guard timer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: painter.queue)
        timer.schedule(deadline: .now(), repeating: interval)
        timer.setEventHandler { [painter] in painter.paint() }
        timer.resume()
        self.timer = timer
        status = FeedState.next(status, .started)
    }

    func stop() {
        timer?.cancel()
        timer = nil
        status = FeedState.next(status, .stopped)
    }

    /// Landscape (90 or 270) turns the frames wide, as the camera does.
    func setInterfaceRotation(degreesFromPortrait: Double) {
        let wide = Int(degreesFromPortrait.rounded()) % 180 != 0
        painter.sink.withLock { $0.wide = wide }
    }
}

/// Paints frames on its own queue.
// @unchecked: `pool` and `poolSize` are touched only on `queue`; what the main actor sets is in the `sink` Mutex.
private final class Painter: @unchecked Sendable {
    struct Sink { var onFrame: (@Sendable (CameraFrame) -> Void)?; var wide = false }

    let sink = Mutex(Sink())
    let queue = DispatchQueue(label: "Latitude2.synthetic.frames")
    private let width: Int, height: Int
    private let started = Date()
    private var pool: CVPixelBufferPool?
    private var poolSize = (0, 0)
    private var failed = false          // the first failure is logged, later ones are not

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    func paint() {
        let (onFrame, wide) = sink.withLock { ($0.onFrame, $0.wide) }
        guard let onFrame else { return }
        let (w, h) = wide ? (height, width) : (width, height)
        guard let buffer = makeBuffer(w, h) else { return }

        // The window's sRGB level swings between 120 and 255 over six seconds; the room stays at 46.
        let phase = Date().timeIntervalSince(started) * 2 * .pi / 6
        let window = UInt8(187.5 + 67.5 * sin(phase))
        let room: UInt32 = 0xFF2E_2E2E, light = 0xFF00_0000 | UInt32(window) * 0x01_0101
        let (x0, x1, y0, y1) = (w * 3 / 10, w * 7 / 10, h / 6, h / 2)

        let locked = CVPixelBufferLockBaseAddress(buffer, [])
        guard locked == kCVReturnSuccess else { return fail("lock", locked) }
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return fail("base address", kCVReturnError) }
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<h {
            let row = base + y * stride
            var pattern = room
            memset_pattern4(row, &pattern, w * 4)
            if y >= y0 && y < y1 {
                pattern = light
                memset_pattern4(row + x0 * 4, &pattern, (x1 - x0) * 4)
            }
        }
        onFrame(CameraFrame(buffer: buffer, colour: .sRGB, size: CGSize(width: w, height: h)))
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
