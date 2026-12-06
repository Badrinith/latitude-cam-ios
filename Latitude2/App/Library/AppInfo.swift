import Foundation

/// Everything about the app and its maker that Settings, the review prompt and the support pages show, in one place.
/// Values the owner has not given yet are nil or empty, and whatever shows them stays hidden until they are filled in.
enum AppInfo {
    static let name = "Latitude"
    /// The App Store id (the digits in the app's apps.apple.com link): the Rate row opens its write-a-review page. Nil until published.
    static let appStoreID: String? = nil
    /// Where support mail goes; nil hides the "Email support" row.
    static let supportEmail: String? = "badrinathgovindan2026@gmail.com"
    /// The maker's name, as the App Store shows it.
    static let developer = "Badrinath G"
    /// A web page for the privacy policy and one for support, once hosted; nil keeps them in the app only.
    static let privacyURL: URL? = nil
    static let supportURL: URL? = nil

    struct OtherApp: Identifiable, Sendable {
        let name: String, blurb: String, symbol: String   // symbol: an SF Symbol for the row
        let url: URL                                        // its apps.apple.com page
        var id: String { name }
    }
    /// The owner's other apps, for "More apps"; empty hides the row.
    static let otherApps: [OtherApp] = [
        OtherApp(name: "Kidooks", blurb: "Bedtime stories that come alive as picture books.", symbol: "book.closed",
                 url: URL(string: "https://apps.apple.com/app/id6829489694")!),
        OtherApp(name: "KidDrop", blurb: "Days out with the kids, found in one place.", symbol: "figure.and.child.holdinghands",
                 url: URL(string: "https://apps.apple.com/app/id6790133756")!),
        OtherApp(name: "ParkGlas", blurb: "Somewhere to park in Ireland, on a map.", symbol: "parkingsign.circle",
                 url: URL(string: "https://apps.apple.com/app/id6834864910")!),
        OtherApp(name: "Lucarne", blurb: "A new painted wallpaper, every day.", symbol: "photo.artframe",
                 url: URL(string: "https://apps.apple.com/app/id6831792769")!),
    ]
    /// The maker's App Store page, for "See all apps".
    static let developerPage = URL(string: "https://apps.apple.com/developer/id6790133758")!

    struct Section: Identifiable, Sendable {
        let title: String, body: String
        var id: String { title }
    }
    /// The privacy policy, shown in Settings. Written in docs/privacy.md too, for hosting.
    static let privacy: [Section] = []
    /// Support: questions and answers, shown in Settings. Written in docs/support.md too.
    static let support: [Section] = []
    /// The date the privacy policy was last changed, as shown at its top ("6 December 2026").
    static let privacyUpdated = ""

    static var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "1.0") (\(info?["CFBundleVersion"] as? String ?? "1"))"
    }
}
