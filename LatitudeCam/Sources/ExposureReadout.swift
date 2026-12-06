//
//  ExposureReadout.swift
//  LatitudeCam
//
//  What the meter says and where the iris actually is. Its own leaf object,
//  like FrameBuffer: KVO on the capture device fires far faster than any view
//  should redraw, so values are coalesced here and published on main at most
//  five times a second. CameraManager itself still publishes only `status`.
//

import Foundation

public final class ExposureReadout: ObservableObject {
    /// MatchMeter.needle(device.exposureTargetOffset): stops off the meter's target.
    @Published public private(set) var meterStops: Double = 0
    /// device.lensAperture: where the iris physically is, not where it was asked to go.
    @Published public private(set) var lensAperture: Float = 0
    /// device.exposureDuration in seconds (0 until the first report): the speed
    /// the meter actually chose, shown on A and made explicit by an AE lock.
    @Published public private(set) var exposureDuration: Double = 0
    /// device.lensPosition (0 near … 1 far): where AF has put the lens, so a
    /// half-press can lock focus exactly there.
    @Published public private(set) var lensPosition: Float = 1
    /// The active format as an ApertureCapability. Set on main by CameraManager,
    /// so the UI never touches `videoDevice` off the camera queue.
    @Published private(set) var capability: DeviceApertureCapability?

    static let minInterval: TimeInterval = 0.2   // 5 Hz

    // Written from the camera's KVO callbacks (any thread), drained on main.
    private let lock = NSLock()
    private var pendingOffset: Float?
    private var pendingAperture: Float?
    private var pendingDuration: Double?
    private var pendingLensPosition: Float?
    private var publishScheduled = false
    private var lastPublish: TimeInterval = 0

    public init() {}

    /// Safe from any thread. Keeps only the latest value of each; one main-queue
    /// publish is in flight at a time, spaced at least `minInterval` apart.
    func ingest(targetOffset: Float? = nil, lensAperture: Float? = nil,
                exposureDuration: Double? = nil, lensPosition: Float? = nil) {
        lock.lock()
        if let targetOffset { pendingOffset = targetOffset }
        if let lensAperture { pendingAperture = lensAperture }
        if let exposureDuration { pendingDuration = exposureDuration }
        if let lensPosition { pendingLensPosition = lensPosition }
        guard !publishScheduled else { lock.unlock(); return }
        publishScheduled = true
        let delay = max(0, lastPublish + Self.minInterval - ProcessInfo.processInfo.systemUptime)
        lock.unlock()

        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.publish()
        }
    }

    private func publish() {
        lock.lock()
        let offset = pendingOffset
        let aperture = pendingAperture
        let duration = pendingDuration
        let position = pendingLensPosition
        pendingOffset = nil
        pendingAperture = nil
        pendingDuration = nil
        pendingLensPosition = nil
        publishScheduled = false
        lastPublish = ProcessInfo.processInfo.systemUptime
        lock.unlock()

        // Assign only on change: an unchanged @Published write still fires
        // objectWillChange and redraws the observer.
        if let offset {
            let needle = MatchMeter.needle(targetOffset: offset)
            if needle != meterStops { meterStops = needle }
        }
        if let aperture, aperture != lensAperture { lensAperture = aperture }
        if let duration, duration != exposureDuration { exposureDuration = duration }
        if let position, position != lensPosition { lensPosition = position }
    }

    /// Main queue only.
    func adopt(_ capability: DeviceApertureCapability) {
        self.capability = capability
    }
}

enum MatchMeter {
    static let limit: Double = 3

    /// rounded to 1/3 stop, clamped to ±3
    static func needle(targetOffset: Float) -> Double {
        let stops = Double(targetOffset)
        guard !stops.isNaN else { return 0 }   // ±inf pins to the stops below
        let thirds = (stops * 3).rounded() / 3
        return min(max(thirds, -limit), limit)
    }
}
