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
        // Whether it is allowed is told to the delegate at once. Asked here, a busy iOS would hold up the launch until it answered.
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

    /// Nil when off, not allowed, or not known in the last two minutes.
    var place: Place? { Preferences.location ? Place(manager.location, now: Date()) : nil }

    // Core Location calls back on the thread the manager was made on: the main one.
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { MainActor.assumeIsolated { read(); follow() } }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {}
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}     // the next fix is waited for
}
