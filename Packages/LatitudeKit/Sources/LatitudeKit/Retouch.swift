import Foundation

public enum SpotKind: String, Codable, Sendable { case heal, clone }

/// One retouch spot. `x`, `y` (the destination) and `sx`, `sy` (the source) are normalised to the upright source's width and
/// height, like `BrushStroke.points`; `radius` is a fraction of its long edge. `id` belongs to this session: it is not written.
public struct RetouchSpot: Codable, Equatable, Sendable, Identifiable {
    public var id = UUID()
    public var kind = SpotKind.heal
    public var x = 0.5, y = 0.5, sx = 0.5, sy = 0.5
    public var radius = 0.02
    /// Format 11, 0...1; 1 is not written.
    public var opacity = 1.0
    public var unknown: [String: JSONValue] = [:]

    /// A recipe holds at most this many spots.
    public static let limit = 100
    public static let radii = 0.002...0.1

    public init(id: UUID = UUID(), kind: SpotKind = .heal, x: Double = 0.5, y: Double = 0.5, sx: Double = 0.5, sy: Double = 0.5,
                radius: Double = 0.02, opacity: Double = 1, unknown: [String: JSONValue] = [:]) {
        self.id = id; self.kind = kind; self.x = x; self.y = y; self.sx = sx; self.sy = sy; self.radius = radius; self.opacity = opacity; self.unknown = unknown
    }

    /// Equal when they say the same thing: a decoded spot has a new `id`.
    public static func == (a: RetouchSpot, b: RetouchSpot) -> Bool {
        a.kind == b.kind && a.x == b.x && a.y == b.y && a.sx == b.sx && a.sy == b.sy && a.radius == b.radius && a.opacity == b.opacity && a.unknown == b.unknown
    }

    /// Every value in range; nil when a centre or the radius is not finite.
    public func clamped() -> RetouchSpot? {
        guard [x, y, sx, sy, radius].allSatisfy(\.isFinite) else { return nil }
        var s = self
        s.x = fit(x, 0...1, 0.5); s.y = fit(y, 0...1, 0.5); s.sx = fit(sx, 0...1, 0.5); s.sy = fit(sy, 0...1, 0.5)
        s.radius = fit(radius, Self.radii, 0.02); s.opacity = fit(opacity, 0...1, 1)
        return s
    }

    /// Nil when `kind` is missing or unknown, or any known field is mistyped.
    init?(json: JSONValue) {
        guard case .object(var rest) = json,
              case .string(let k)? = rest.removeValue(forKey: "kind"), let kind = SpotKind(rawValue: k),
              let x = number("x", 0.5, from: &rest), let y = number("y", 0.5, from: &rest),
              let sx = number("sx", 0.5, from: &rest), let sy = number("sy", 0.5, from: &rest),
              let radius = number("radius", 0.02, from: &rest), let opacity = number("opacity", 1, from: &rest) else { return nil }
        self.init(kind: kind, x: x, y: y, sx: sx, sy: sy, radius: radius, opacity: opacity, unknown: rest)
    }

    public init(from decoder: Decoder) throws { self = try decodeObject(decoder) { RetouchSpot(json: $0) } }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        for (k, v) in unknown { try c.encode(v, forKey: Key(k)) }
        try c.encode(kind, forKey: Key("kind"))
        try c.encode(x, forKey: Key("x")); try c.encode(y, forKey: Key("y"))
        try c.encode(sx, forKey: Key("sx")); try c.encode(sy, forKey: Key("sy"))
        try c.encode(radius, forKey: Key("radius"))
        if opacity != 1 { try c.encode(opacity, forKey: Key("opacity")) }
    }
}

extension Recipe {
    /// The spots clamped, the non-finite ones dropped, and the first `RetouchSpot.limit` kept.
    public func clamped() -> Recipe {
        var r = self
        r.spots = Array(spots.compactMap { $0.clamped() }.prefix(RetouchSpot.limit))
        return r
    }
}
