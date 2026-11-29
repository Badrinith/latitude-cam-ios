import CoreImage
import LatitudeKit
import Metal
import QuartzCore
import Synchronization

/// Passes a source through unchanged, keeping a small copy of one frame every half second for the ambient layer
/// and saying, on the main actor, when the frames turn from wide to tall or back.
@MainActor final class AmbientTap: FrameSource {
    private let inner: FrameSource
    private let sampler: Sampler
    var onAmbient: (@MainActor @Sendable (CGImage) -> Void)? {
        didSet { sampler.deliver.withLock { $0 = onAmbient } }
    }
    var onShape: (@MainActor @Sendable (_ wide: Bool) -> Void)? {
        didSet { sampler.deliverShape.withLock { $0 = onShape } }
    }

    init(_ inner: FrameSource, device: MTLDevice?) {
        self.inner = inner
        sampler = Sampler(context: device.map { CIContext(mtlDevice: $0) } ?? CIContext())
    }

    var status: FeedStatus { inner.status }
    var onStatus: (@MainActor (FeedStatus) -> Void)? {
        get { inner.onStatus }
        set { inner.onStatus = newValue }
    }
    var onFrame: (@Sendable (CameraFrame) -> Void)? {
        get { inner.onFrame }
        set {
            guard let draw = newValue else { inner.onFrame = nil; return }
            let sampler = sampler
            inner.onFrame = { frame in
                draw(frame)
                sampler.noteShape(frame)
                sampler.offer(frame)
            }
        }
    }
    func start() { inner.start() }
    func stop() { inner.stop() }
    func attach(previewLayer: CALayer) { inner.attach(previewLayer: previewLayer) }
}

/// Shrinks a frame to 64 pixels wide off the camera's queue, at most twice a second.
private final class Sampler: Sendable {
    let deliver = Mutex<(@MainActor @Sendable (CGImage) -> Void)?>(nil)
    let deliverShape = Mutex<(@MainActor @Sendable (Bool) -> Void)?>(nil)
    private let last = Mutex(Date.distantPast)
    private let wide = Mutex<Bool?>(nil)       // the shape last delivered
    private let queue = DispatchQueue(label: "Latitude2.ambient", qos: .utility)
    private let context: CIContext

    init(context: CIContext) { self.context = context }

    func noteShape(_ frame: CameraFrame) {
        guard let deliver = deliverShape.withLock({ $0 }) else { return }
        let isWide = frame.size.width > frame.size.height
        let changed = wide.withLock { last in
            defer { last = isWide }
            return last != isWide
        }
        // Tasks are not ordered: each delivers the latest shape, not its own, so a stale one can never win.
        if changed { Task { @MainActor [self] in if let latest = wide.withLock({ $0 }) { deliver(latest) } } }
    }

    func offer(_ frame: CameraFrame) {
        let due = last.withLock { last in
            guard Date().timeIntervalSince(last) >= 0.5 else { return false }
            last = Date()
            return true
        }
        guard due else { return }
        queue.async { [self] in
            // shortcut: the frame's own colour space is ignored; the copy is blurred and dimmed past telling. Upgrade if it is ever shown sharp.
            let image = CIImage(cvPixelBuffer: frame.buffer)
            let small = image.transformed(by: CGAffineTransform(scaleX: 64 / image.extent.width, y: 64 / image.extent.width))
            guard let picture = context.createCGImage(small, from: small.extent) else { return }
            let deliver = deliver.withLock { $0 }
            Task { @MainActor in deliver?(picture) }
        }
    }
}
