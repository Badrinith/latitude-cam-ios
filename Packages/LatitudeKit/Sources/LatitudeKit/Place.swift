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

    /// The GPS tags. They hold no signs: a letter says which side of the equator and of Greenwich. The time is in UTC.
    var gps: [CFString: Any] {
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
