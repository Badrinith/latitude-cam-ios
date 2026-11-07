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

    static let minInterval: TimeInterval = 0.2   // 5 Hz

    // Written from the camera's KVO callbacks (any thread), drained on main.
    private let lock = NSLock()
    private var pendingOffset: Float?
    private var pendingAperture: Float?
    private var publishScheduled = false
    private var lastPublish: TimeInterval = 0

    public init() {}

    /// Safe from any thread. Keeps only the latest value of each; one main-queue
    /// publish is in flight at a time, spaced at least `minInterval` apart.
    func ingest(targetOffset: Float? = nil, lensAperture: Float? = nil) {
        lock.lock()
        if let targetOffset { pendingOffset = targetOffset }
        if let lensAperture { pendingAperture = lensAperture }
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
        pendingOffset = nil
        pendingAperture = nil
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
