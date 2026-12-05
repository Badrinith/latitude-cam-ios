import CoreGraphics
import Foundation

/// The crop's fixed aspect ratios. The raw value is the JSON value.
public enum CropAspect: String, CaseIterable, Sendable {
    case original, square, twoThree = "2:3", fourFive = "4:5", nineSixteen = "9:16"

    /// Long edge over short edge; nil for the picture's own aspect.
    public var ratio: Double? {
        switch self {
        case .original: nil
        case .square: 1
        case .twoThree: 3.0 / 2
        case .fourFive: 5.0 / 4
        case .nineSixteen: 16.0 / 9
        }
    }

    public var title: String {
        switch self {
        case .original: "Original"
        case .square: "Square"
        default: rawValue
        }
    }
}

/// The crop, rotate, flip, straighten and perspective of a frame. Applied in that order from the source: flip, quarter turns,
/// perspective, straighten, then `rect`. `straighten` is in degrees, -45...45; `vertical` and `horizontal` are -1...1.
public struct Crop: Codable, Equatable, Sendable {
    public var aspect = CropAspect.original
    /// The ratio swapped against the picture's orientation (a 4:5 crop of a landscape picture made tall).
    public var turned = false
    /// Normalized, top-left origin, in the bounding box of the picture after flip, turns, perspective and straighten.
    public var rect = CGRect(x: 0, y: 0, width: 1, height: 1)
    /// Clockwise.
    public var quarterTurns = 0
    /// Horizontal, before the turns.
    public var flipped = false
    public var straighten = 0.0
    /// Perspective: `vertical` > 0 widens the top, `horizontal` > 0 makes the right edge taller.
    public var vertical = 0.0, horizontal = 0.0
    public var unknown: [String: JSONValue] = [:]

    public init(aspect: CropAspect = .original, turned: Bool = false, rect: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1),
                quarterTurns: Int = 0, flipped: Bool = false, straighten: Double = 0, vertical: Double = 0, horizontal: Double = 0,
                unknown: [String: JSONValue] = [:]) {
        self.aspect = aspect; self.turned = turned; self.rect = rect; self.quarterTurns = quarterTurns; self.flipped = flipped
        self.straighten = straighten; self.vertical = vertical; self.horizontal = horizontal; self.unknown = unknown
    }

    public var isNeutral: Bool {
        aspect == .original && !turned && rect == CGRect(x: 0, y: 0, width: 1, height: 1) && quarterTurns == 0 && !flipped
            && straighten == 0 && vertical == 0 && horizontal == 0
    }

    /// Every value inside its range, whatever a file held: the rectangle inside 0...1 and at least 0.05 a side.
    public func clamped() -> Crop {
        func clamp(_ v: Double, _ lo: Double, _ hi: Double, _ fallback: Double) -> Double { v.isFinite ? min(max(v, lo), hi) : fallback }
        var c = self
        // The raw components: CGRect's width and minX would read a negative width as a positive one at another origin.
        let w = clamp(rect.size.width, 0.05, 1, 1), h = clamp(rect.size.height, 0.05, 1, 1)
        c.rect = CGRect(x: clamp(rect.origin.x, 0, 1 - w, 0), y: clamp(rect.origin.y, 0, 1 - h, 0), width: w, height: h)
        c.quarterTurns = (quarterTurns % 4 + 4) % 4
        c.straighten = clamp(straighten, -45, 45, 0)
        c.vertical = clamp(vertical, -1, 1, 0); c.horizontal = clamp(horizontal, -1, 1, 0)
        return c
    }

    init?(json: JSONValue) {
        guard case .object(var rest) = json else { return nil }
        func bool(_ key: String) -> Bool? {
            switch rest.removeValue(forKey: key) {
            case nil: return false
            case .bool(let b)?: return b
            default: return nil
            }
        }
        var aspect = CropAspect.original
        switch rest.removeValue(forKey: "aspect") {
        case nil: break
        case .string(let s)?: guard let a = CropAspect(rawValue: s) else { return nil }; aspect = a
        default: return nil
        }
        var rect = CGRect(x: 0, y: 0, width: 1, height: 1)
        switch rest.removeValue(forKey: "rect") {
        case nil: break
        case .array(let a)?:
            let n = a.compactMap { if case .number(let v) = $0 { v } else { nil } }
            guard a.count == 4, n.count == 4 else { return nil }
            rect = CGRect(x: n[0], y: n[1], width: n[2], height: n[3])
        default: return nil
        }
        guard let turned = bool("turned"), let flipped = bool("flipped"),
              let turns = take("quarterTurns", from: &rest), let straighten = take("straighten", from: &rest),
              let vertical = take("vertical", from: &rest), let horizontal = take("horizontal", from: &rest) else { return nil }
        self.init(aspect: aspect, turned: turned, rect: rect, quarterTurns: Int(min(max(turns, -1e6), 1e6).rounded()), flipped: flipped,
                  straighten: straighten, vertical: vertical, horizontal: horizontal, unknown: rest)
        self = clamped()
    }

    public init(from decoder: Decoder) throws { self = try decodeObject(decoder) { Crop(json: $0) } }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        for (k, v) in unknown { try c.encode(v, forKey: Key(k)) }
        try c.encode(aspect.rawValue, forKey: Key("aspect"))
        try c.encode(turned, forKey: Key("turned"))
        try c.encode([rect.minX, rect.minY, rect.width, rect.height].map(Double.init), forKey: Key("rect"))
        try c.encode(quarterTurns, forKey: Key("quarterTurns"))
        try c.encode(flipped, forKey: Key("flipped"))
        try c.encode(straighten, forKey: Key("straighten"))
        try c.encode(vertical, forKey: Key("vertical"))
        try c.encode(horizontal, forKey: Key("horizontal"))
    }
}
