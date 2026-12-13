import CoreImage
import LatitudeKit
import Metal
import QuartzCore
import Synchronization

/// Passes a source through unchanged, keeping a small copy of one frame every half second for the ambient layer
/// and saying, on the main actor, when the frames' size changes (wide to tall or back, or another camera's shape).
@MainActor final class AmbientTap: FrameSource {
    private let inner: FrameSource
    private let sampler: Sampler
    var onAmbient: (@MainActor @Sendable (CGImage) -> Void)? {
        didSet { sampler.deliver.withLock { $0 = onAmbient } }
    }
    var onShape: (@MainActor @Sendable (_ size: CGSize) -> Void)? {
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
    let deliverShape = Mutex<(@MainActor @Sendable (CGSize) -> Void)?>(nil)
    private let last = Mutex(Date.distantPast)
    private let seen = Mutex<CGSize?>(nil)     // the frame size last seen
    private let queue = DispatchQueue(label: "Latitude2.ambient", qos: .utility)
    private let context: CIContext

    init(context: CIContext) { self.context = context }

    func noteShape(_ frame: CameraFrame) {
        guard let deliver = deliverShape.withLock({ $0 }) else { return }
        let size = frame.size
        let changed = seen.withLock { last in
            defer { last = size }
            return last != size
        }
        // Tasks are not ordered: each delivers the latest shape, not its own, so a stale one can never win.
        if changed { Task { @MainActor [self] in if let latest = seen.withLock({ $0 }) { deliver(latest) } } }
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
