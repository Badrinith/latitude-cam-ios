import CoreLocation
import Foundation
import ImageIO

/// Where a frame was taken. Kept in the frame's record only when the owner has turned location on.
public struct Place: Codable, Equatable, Sendable {
    public var latitude, longitude: Double
    public var altitude: Double?       // metres above the sea
    public var accuracy: Double?       // metres, sideways
    public var at: Date
    /// Nil for what is not a place on Earth.
    public init?(latitude: Double, longitude: Double, altitude: Double? = nil, accuracy: Double? = nil, at: Date) {
        guard abs(latitude) <= 90, abs(longitude) <= 180 else { return nil }     // NaN fails too
        self.latitude = latitude; self.longitude = longitude; self.altitude = altitude; self.accuracy = accuracy; self.at = at
    }

    /// The phone's last known place; nil when it is older than two minutes: a wrong place is worse than none.
    public init?(_ l: CLLocation?, now: Date) {
        guard let l, l.horizontalAccuracy >= 0, now.timeIntervalSince(l.timestamp) < 120 else { return nil }
        self.init(latitude: l.coordinate.latitude, longitude: l.coordinate.longitude, altitude: l.verticalAccuracy > 0 ? l.altitude : nil,
                  accuracy: l.horizontalAccuracy, at: l.timestamp)
    }

    /// Where a photograph's own file says it was taken; nil when it does not say.
    public init?(file: URL, at: Date) {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let all = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let gps = all[kCGImagePropertyGPSDictionary] as? [CFString: Any] else { return nil }
        func number(_ tag: CFString) -> Double? { (gps[tag] as? NSNumber)?.doubleValue }
        guard let lat = number(kCGImagePropertyGPSLatitude), let long = number(kCGImagePropertyGPSLongitude) else { return nil }
        self.init(latitude: gps[kCGImagePropertyGPSLatitudeRef] as? String == "S" ? -lat : lat, longitude: gps[kCGImagePropertyGPSLongitudeRef] as? String == "W" ? -long : long,
                  altitude: number(kCGImagePropertyGPSAltitude).map { number(kCGImagePropertyGPSAltitudeRef) == 1 ? -$0 : $0 },
                  accuracy: number(kCGImagePropertyGPSHPositioningError), at: at)
    }

    /// The GPS tags. They hold no signs: a letter says which side of the equator and of Greenwich. The time is in UTC.
    public var gps: [CFString: Any] {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian); f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy:MM:dd"; let day = f.string(from: at)
        f.dateFormat = "HH:mm:ss"; let time = f.string(from: at)
        var tags: [CFString: Any] = [kCGImagePropertyGPSLatitude: abs(latitude), kCGImagePropertyGPSLatitudeRef: latitude < 0 ? "S" : "N",
                                     kCGImagePropertyGPSLongitude: abs(longitude), kCGImagePropertyGPSLongitudeRef: longitude < 0 ? "W" : "E",
                                     kCGImagePropertyGPSDateStamp: day, kCGImagePropertyGPSTimeStamp: time]
        if let altitude { tags[kCGImagePropertyGPSAltitude] = abs(altitude); tags[kCGImagePropertyGPSAltitudeRef] = altitude < 0 ? 1 : 0 }
        if let accuracy { tags[kCGImagePropertyGPSHPositioningError] = accuracy }
        return tags
    }
}
