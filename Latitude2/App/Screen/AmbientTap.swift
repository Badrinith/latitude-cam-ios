import CoreImage
import LatitudeKit
import Metal
import Synchronization

/// Passes a source through unchanged, keeping a small copy of one frame every half second for the ambient layer.
@MainActor final class AmbientTap: FrameSource {
    private let inner: FrameSource
    private let sampler: Sampler
    var onAmbient: (@MainActor @Sendable (CGImage) -> Void)? {
        didSet { sampler.deliver.withLock { $0 = onAmbient } }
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
                sampler.offer(frame)
            }
        }
    }
    func start() { inner.start() }
    func stop() { inner.stop() }
    func setInterfaceRotation(degreesFromPortrait: Double) { inner.setInterfaceRotation(degreesFromPortrait: degreesFromPortrait) }
}

/// Shrinks a frame to 64 pixels wide off the camera's queue, at most twice a second.
private final class Sampler: Sendable {
    let deliver = Mutex<(@MainActor @Sendable (CGImage) -> Void)?>(nil)
    private let last = Mutex(Date.distantPast)
    private let queue = DispatchQueue(label: "Latitude2.ambient", qos: .utility)
    private let context: CIContext

    init(context: CIContext) { self.context = context }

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
