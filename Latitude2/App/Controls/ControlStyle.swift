import LatitudeKit
import SwiftUI

/// The controls' shared geometry, words and finish.
enum ControlStyle {
    /// The dial's drag: the signed angle in degrees a finger moved around `centre` from `from` to `to`, wrapped to ±180.
    /// Positive is clockwise on screen (y grows downward).
    static func turn(from: CGPoint, to: CGPoint, about centre: CGPoint) -> Double {
        let a = atan2(from.y - centre.y, from.x - centre.x), b = atan2(to.y - centre.y, to.x - centre.x)
        let d = remainder(Double(b - a), 2 * .pi)       // wraps to ±π
        return d.isFinite ? d * 180 / .pi : 0
    }

    /// True when a touch at `point` is on the dial's ring (between the label band's inner edge and the rim + 12 pt) and not on a key or the lens.
    static func isOnRing(_ point: CGPoint, layout: CameraLayout) -> Bool {
        let c = layout.dialCentre, r = hypot(point.x - c.x, point.y - c.y)
        return r >= layout.labelBandInner && r <= layout.dialRadius + 12
            && !layout.keys.contains { $0.contains(point) } && !layout.lens.contains(point)
    }

    static func markText(_ mark: KeyMark) -> String? {
        switch mark {
        case .none: nil
        case .auto: "AUTO"
        case .held: "HELD"
        case .fixed: "FIXED"
        }
    }

    /// The mark a face shows: none where the value already says automatic ("AF").
    static func markText(for face: KeyFace) -> String? {
        face.mark == .auto && (face.value == "AF" || face.value == "A") ? nil : markText(face.mark)
    }

    /// The full name VoiceOver reads for a key's short name.
    static func fullName(_ name: String) -> String {
        ["SHUTTER": "Shutter", "ISO": "ISO", "APERTURE": "Aperture", "FOCUS": "Focus", "WB": "White balance"][name] ?? name
    }

    /// A value as it is shown ("1/60", "400", "5200K", "ƒ1.8", "AF", "45%") in the words VoiceOver should say.
    static func spoken(_ value: String, iso: Bool = false) -> String {
        switch value {
        case "A": return "automatic"
        case "AF": return "autofocus"
        case "NEAR", "FAR": return value.lowercased()
        case "—", "": return "not known yet"
        default: break
        }
        if value.hasPrefix("1/"), let n = Int(value.dropFirst(2)) {
            // "one 60th" is read as "one sixtieth".
            return "one \(n.formatted(.number.grouping(.never)))\(ordinalSuffix(n)) of a second"
        }
        if value.hasSuffix("K"), let k = Int(value.dropLast()) { return "\(k) kelvin" }
        if value.hasSuffix("s"), let n = Double(value.dropLast()) { return "\(value.dropLast()) second" + (n == 1 ? "" : "s") }
        if value.hasPrefix("ƒ") { return "f " + value.dropFirst() }
        return iso ? "ISO \(value)" : value
    }

    private static func ordinalSuffix(_ n: Int) -> String {
        if (11...13).contains(n % 100) { return "th" }
        return [1: "st", 2: "nd", 3: "rd"][n % 10] ?? "th"
    }

    static func spoken(_ mark: KeyMark) -> String? {
        switch mark {
        case .none: nil
        case .auto: "automatic"
        case .held: "held"
        case .fixed: "fixed"
        }
    }

    static let plate = Color(hex: 0x15171C)          // Reduce Transparency: solid plates instead of glass
}

extension View {
    /// Puts the view at `rect`, in the coordinates of a top-leading, full-screen ZStack.
    func place(_ rect: CGRect) -> some View {
        frame(width: max(0, rect.width), height: max(0, rect.height)).offset(x: rect.minX, y: rect.minY)
    }

    /// A soft shadow cast only outside `shape`, so it never darkens the glass it belongs to.
    /// No shadow at all when `color` is nil (Increase Contrast).
    func outerShadow<S: Shape>(_ shape: S, color: Color?, radius: CGFloat, y: CGFloat) -> some View {
        background {
            if let color {
                shape.fill(color)
                .blur(radius: radius)
                .offset(y: y)
                .mask {
                    Rectangle().padding(-4 * radius - abs(y))
                        .overlay { shape.blendMode(.destinationOut) }
                        .compositingGroup()
                }
                .allowsHitTesting(false)
            }
        }
    }
}
