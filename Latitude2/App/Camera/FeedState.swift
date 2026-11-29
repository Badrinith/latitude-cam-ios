/// What the viewfinder should show about the camera.
enum FeedStatus: Equatable, Sendable { case starting, running, paused(reason: String), refused, noCamera, failed(String) }

/// What happened to the camera. The strings are plain sentences, never error codes.
enum FeedEvent: Equatable, Sendable { case authorised, refusedByUser, noDevice, started, interrupted(String), interruptionEnded, runtimeError(String), restarted, stopped, setupFailed }

enum FeedState {
    static let restarting = "The camera stopped. Restarting."

    static func next(_ status: FeedStatus, _ event: FeedEvent) -> FeedStatus {
        switch (status, event) {
        case (.refused, .authorised): return .starting        // allowed in Settings, then came back
        case (.refused, _), (.noCamera, _): return status      // final until asked again
        case (_, .authorised): return status
        case (_, .refusedByUser): return .refused
        case (_, .noDevice): return .noCamera
        case (_, .setupFailed): return .failed("The camera could not be set up.")
        case (.failed, .started): return .running
        case (.failed, _): return event == .stopped ? .starting : status   // interruptions and errors cannot hide it
        case (_, .started), (.paused, .interruptionEnded), (.paused, .restarted): return .running
        case (_, .interrupted(let reason)): return .paused(reason: reason)
        case (.paused(restarting), .runtimeError): return .failed("The camera could not be restarted.")
        case (_, .runtimeError): return .paused(reason: restarting)
        case (_, .stopped): return .starting
        case (_, .interruptionEnded), (_, .restarted): return status
        }
    }
}
