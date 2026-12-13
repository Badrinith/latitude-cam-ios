import Observation

/// Loaded's wind lever: after each shot the shutter refuses until a thumb stroke winds the film on, unless it winds on by itself.
/// A new winder is wound: the camera always opens ready to shoot.
@MainActor @Observable final class Winder {
    static let windOn = "Wind on first."
    private(set) var wound = true
    /// "Wind on automatically": a shot never leaves it unwound.
    var auto: Bool { didSet { if auto { wound = true } } }
    var refusal: String? { wound ? nil : Self.windOn }

    init(auto: Bool) { self.auto = auto }

    func fired() { if !auto { wound = false } }

    /// A stroke `progress` of the way along the lever's arc; from 0.8 on it winds. Returns whether it is wound.
    @discardableResult func wind(progress: Double) -> Bool {
        if progress >= 0.8 { wound = true }
        return progress >= 0.8
    }

    /// The screen's own refusal first, then the winder's: what the lens and the Camera Control button refuse with while Loaded is up.
    func guarding(_ refusal: @escaping @MainActor () -> String?) -> @MainActor () -> String? {
        { refusal() ?? self.refusal }
    }
}
