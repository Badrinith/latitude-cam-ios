import Observation
import SwiftUI
import UIKit

/// Which orientations the interface may take, by screen. The outer screen of the iPhone Duo (and any phone) is held to portrait, and the
/// text turns in place instead (`DeviceTurn`); the inner screen, 600 pt or more on its short side, rotates with the device.
enum OrientationPolicy {
    static let largeShortSide: CGFloat = 600

    static func isLarge(_ screen: CGSize) -> Bool { min(screen.width, screen.height) >= largeShortSide }
    static func supported(screen: CGSize, page: Bool = false) -> UIInterfaceOrientationMask { isLarge(screen) ? .all : page ? .allButUpsideDown : .portrait }

    /// The gallery, the editor or settings is over the camera: those turn with the phone; the camera itself stays put.
    @MainActor static var pageIsUp = false { didSet { if pageIsUp != oldValue { refresh() } } }

    /// Asks UIKit to ask again, as the Duo folds or unfolds, and turns an outer screen that was left sideways back to portrait.
    @MainActor static func refresh() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            let mask = supported(screen: scene.screen.bounds.size, page: pageIsUp)
            if mask == .portrait, scene.effectiveGeometry.interfaceOrientation.isLandscape {
                // UIKit calls the handler off the main thread: @Sendable keeps it from being taken as main-actor isolated (a runtime trap).
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { @Sendable _ in }
            }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        OrientationPolicy.supported(screen: (window?.screen ?? UIScreen.main).bounds.size, page: OrientationPolicy.pageIsUp)
    }
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem { HomeAction.waiting.action = HomeAction(item) }
        let made = UISceneConfiguration(name: nil, sessionRole: session.role)
        made.delegateClass = SceneDelegate.self
        return made
    }
}

/// How the phone is really held, which the interface does not follow while it is locked.
enum DeviceTurn {
    /// Degrees clockwise to turn upright content so it reads upright with the phone held `orientation`: a phone turned left (its top to
    /// the left, UIDeviceOrientation.landscapeLeft) needs the content turned a quarter clockwise. Face up, face down and unknown keep `last`.
    static func angle(for orientation: UIDeviceOrientation, keeping last: Double) -> Double {
        switch orientation {
        case .portrait: 0
        case .landscapeLeft: 90
        case .landscapeRight: -90
        case .portraitUpsideDown: 180
        default: last
        }
    }

    /// What the screen applies: the held angle while the interface is locked; 0 where the interface itself rotates.
    static func shown(_ held: Double, locked: Bool) -> Double { locked ? held : 0 }
}

/// The device's orientation as an angle, from UIDevice notifications, which keep coming while the interface is locked.
@MainActor @Observable final class DeviceTurnSource {
    private(set) var degrees = 0.0
    @ObservationIgnored private var watching: Task<Void, Never>?

    func start() {
        guard watching == nil else { return }
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        update(UIDevice.current.orientation)
        watching = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: UIDevice.orientationDidChangeNotification) {
                self?.update(UIDevice.current.orientation)
            }
        }
    }

    func stop() {
        guard watching != nil else { return }
        watching?.cancel(); watching = nil
        UIDevice.current.endGeneratingDeviceOrientationNotifications()
    }

    func update(_ orientation: UIDeviceOrientation) {
        degrees = DeviceTurn.angle(for: orientation, keeping: degrees)
        #if DEBUG
        // LAT2_TURN=90 or -90 holds the content turned, for screenshots: simctl cannot turn a simulator.
        if let held = ProcessInfo.processInfo.environment["LAT2_TURN"].flatMap(Double.init) { degrees = held }
        #endif
    }
}

extension EnvironmentValues {
    /// Degrees to turn the text and glyphs of the camera screen so they read upright; 0 unless the interface is locked.
    @Entry var uprightDegrees = 0.0
}

/// Turns what is inside an element, never its frame or hit area. `fit` shrinks it when the phone is on its side, for content
/// whose width would not fit the element's height.
private struct Upright: ViewModifier {
    var fit: CGFloat
    @Environment(\.uprightDegrees) private var degrees
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(Int(degrees) % 180 == 0 ? 1 : fit)
            .rotationEffect(.degrees(degrees))
            .animation(reduceMotion ? nil : Motion.slide, value: degrees)
    }
}

extension View {
    func upright(fit: CGFloat = 1) -> some View { modifier(Upright(fit: fit)) }
}
