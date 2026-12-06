//
//  ExposureResolver.swift
//  LatitudeCam
//
//  Decides which exposure the camera may be asked for. A simulated aperture
//  never reaches the device, and nothing is clamped: an out-of-range ISO or
//  index resolves to nil, validated against the capability before AVFoundation.
//

import CoreMedia

enum ShutterStop: Equatable {
    case auto
    case speed(denominator: Int)   // 1 = 1s

    static let ladder: [ShutterStop] =
        [.auto] + [1, 2, 4, 8, 15, 30, 60, 125, 250, 500, 1000].map { .speed(denominator: $0) }

    var duration: CMTime? {
        switch self {
        case .auto: return nil
        case .speed(let denominator):
            return CMTime(value: 1, timescale: CMTimeScale(denominator))
        }
    }

    var label: String {
        switch self {
        case .auto: return "A"
        case .speed(let denominator): return denominator == 1 ? "1s" : "1/\(denominator)"
        }
    }
}

protocol ApertureCapability {
    var isVariable: Bool { get }
    var recommendedStops: [Float] { get }   // empty when fixed
    /// aperture nil = leave the iris where it is; duration nil = auto (aperture priority)
    func supports(aperture: Float?, duration: CMTime?, iso: Float) -> Bool
}

enum ApertureWheel: Equatable {
    case real(stops: [Float])
    case simulated(stops: [Double])

    static let simulatedStops: [Double] = [2, 2.8, 4, 5.6, 8, 11, 16]

    var count: Int {
        switch self {
        case .real(let stops): return stops.count
        case .simulated(let stops): return stops.count
        }
    }

    var isSimulated: Bool {
        if case .simulated = self { return true }
        return false
    }
}

struct ExposureRequest: Equatable {
    var lensAperture: Float?   // nil = don't touch the iris
    var duration: CMTime?      // nil = auto
    var iso: Float
}

enum ExposureResolver {
    static func wheel(for capability: ApertureCapability) -> ApertureWheel {
        capability.isVariable
            ? .real(stops: capability.recommendedStops)
            : .simulated(stops: ApertureWheel.simulatedStops)
    }

    /// nil when the index is out of range or the capability rejects the combination
    static func request(shutter: ShutterStop, apertureIndex: Int, iso: Int,
                        capability: ApertureCapability) -> ExposureRequest? {
        let wheel = wheel(for: capability)
        guard apertureIndex >= 0, apertureIndex < wheel.count else { return nil }
        let aperture: Float?
        switch wheel {
        case .real(let stops): aperture = stops[apertureIndex]
        case .simulated: aperture = nil
        }
        let candidate = ExposureRequest(lensAperture: aperture, duration: shutter.duration, iso: Float(iso))
        guard capability.supports(aperture: candidate.lensAperture,
                                  duration: candidate.duration,
                                  iso: candidate.iso) else { return nil }
        return candidate
    }

    static func landableApertureIndices(shutter: ShutterStop, iso: Int,
                                        capability: ApertureCapability) -> [Int] {
        (0..<wheel(for: capability).count).filter {
            request(shutter: shutter, apertureIndex: $0, iso: iso, capability: capability) != nil
        }
    }

    static func landableShutterStops(apertureIndex: Int, iso: Int,
                                     capability: ApertureCapability) -> [ShutterStop] {
        ShutterStop.ladder.filter {
            request(shutter: $0, apertureIndex: apertureIndex, iso: iso, capability: capability) != nil
        }
    }
}
