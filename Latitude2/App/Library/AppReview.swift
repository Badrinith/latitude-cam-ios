import Foundation

/// When Latitude asks for an App Store review on its own: at most once per app version, only from the 10th photo kept and at least
/// three days after first use, and never while a still is being saved. The system may still decide not to show it.
enum AppReview {
    nonisolated(unsafe) static var defaults: UserDefaults = .standard
    static let photosNeeded = 10
    static let daysNeeded: TimeInterval = 3

    static func shouldAsk(kept: Int, since first: Date, now: Date, askedVersion: String?, version: String, saving: Bool) -> Bool {
        !saving && kept >= photosNeeded && now.timeIntervalSince(first) >= daysNeeded * 86_400 && askedVersion != version
    }

    /// Counts a photo kept; true when the review prompt should show now, which is then recorded for this version.
    static func photoKept(saving: Bool, now: Date = .now, version: String = shortVersion) -> Bool {
        let kept = defaults.integer(forKey: "latitude2.review.kept") + 1
        defaults.set(kept, forKey: "latitude2.review.kept")
        // shortcut: "first use" is the first photo kept, never earlier than first launch, so the prompt is never early.
        let first = defaults.object(forKey: "latitude2.review.first") as? Date ?? now
        if defaults.object(forKey: "latitude2.review.first") == nil { defaults.set(now, forKey: "latitude2.review.first") }
        guard shouldAsk(kept: kept, since: first, now: now, askedVersion: defaults.string(forKey: "latitude2.review.askedVersion"),
                        version: version, saving: saving) else { return false }
        defaults.set(version, forKey: "latitude2.review.askedVersion")
        return true
    }

    static var shortVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0" }
}
