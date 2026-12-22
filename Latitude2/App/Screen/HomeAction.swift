import Observation
import UIKit

/// The shortcuts a long press on the app's icon offers. The menu itself (words, symbols) is in Info.plist, under these types.
enum HomeAction: String, CaseIterable {
    case selfie, film, pro, last

    init?(_ item: UIApplicationShortcutItem) { self.init(rawValue: item.type) }

    /// The shortcut chosen, until the camera can act on it.
    @MainActor @Observable final class Box { var action: HomeAction? }
    @MainActor static let waiting = Box()
}

/// Hears the shortcuts: one that opens the app arrives with the scene, one chosen while it runs through the delegate.
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ scene: UIWindowScene, performActionFor item: UIApplicationShortcutItem) async -> Bool {
        HomeAction.waiting.action = HomeAction(item)
        return HomeAction.waiting.action != nil
    }
}
