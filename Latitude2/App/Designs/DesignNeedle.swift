import Foundation

/// The match-needle meter's reading, for the designs that draw one.
@MainActor enum DesignNeedle {
    /// What the needle reads, in stops (up is over), and its label. While exposure is automatic (auto, or Pro with shutter and ISO
    /// both on auto) the camera's meter offset settles near 0 whatever the bias, so the needle shows the bias. Once shutter or ISO is
    /// set, the meter offset says how far over or under the set exposure is.
    static func reading(pro: Bool, exposureAuto: Bool, bias: Double, meter: Double?, ev: String) -> (stops: Double, label: String) {
        if !pro || exposureAuto { return (bias, ControlsModel.biasNumber(Int((bias * 3).rounded()))) }
        return (meter ?? 0, ev.replacingOccurrences(of: "EV ", with: ""))
    }
}
