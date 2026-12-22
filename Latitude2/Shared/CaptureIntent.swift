import AppIntents

/// Opens Film-Prograph's camera from the Lock Screen, Control Center or the Action button: the app itself, or on a locked phone the
/// locked camera. In the app and in both extensions, as iOS asks.
struct CaptureIntent: CameraCaptureIntent {
    /// What the locked camera cannot read for itself: iOS keeps it from the app's settings and files.
    struct AppContext: Codable, Sendable { var film: String, places: Bool }
    static let title: LocalizedStringResource = "Open Film-Prograph"
    static let description = IntentDescription("Take photographs with Film-Prograph.")
    @MainActor func perform() async throws -> some IntentResult { .result() }
}
