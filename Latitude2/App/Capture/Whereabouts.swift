import CoreLocation
import LatitudeKit
import Observation

/// Where the phone is, for the photographs of an owner who turned location on. Read only while the camera is up; never sent anywhere.
@MainActor @Observable final class Whereabouts: NSObject, CLLocationManagerDelegate {
    static let shared = Whereabouts()
    private(set) var isRefused = false
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var isUp = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        manager.distanceFilter = 10
        read()
    }

    /// The switch: iOS asks the first time it is turned on.
    func set(_ on: Bool) {
        Preferences.location = on
        if on, manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        follow()
    }
    /// The camera came up or went away.
    func camera(_ up: Bool) { isUp = up; follow() }

    private func follow() {
        if isUp, Preferences.location, !isRefused { manager.startUpdatingLocation() } else { manager.stopUpdatingLocation() }
    }
    private func read() { isRefused = [.denied, .restricted].contains(manager.authorizationStatus) }

    /// Nil when off, not allowed, or not known in the last two minutes: a wrong place is worse than none.
    var place: Place? { Preferences.location ? Self.place(manager.location, now: Date()) : nil }
    static func place(_ l: CLLocation?, now: Date) -> Place? {
        guard let l, l.horizontalAccuracy >= 0, now.timeIntervalSince(l.timestamp) < 120 else { return nil }
        return Place(latitude: l.coordinate.latitude, longitude: l.coordinate.longitude, altitude: l.verticalAccuracy > 0 ? l.altitude : nil,
                     accuracy: l.horizontalAccuracy, at: l.timestamp)
    }

    // Core Location calls back on the thread the manager was made on: the main one.
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { MainActor.assumeIsolated { read(); follow() } }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {}
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}     // the next fix is waited for
}
