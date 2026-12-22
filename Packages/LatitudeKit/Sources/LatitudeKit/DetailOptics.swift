import Foundation

/// Sharpening, local contrast, noise and lens blur. `sharpen`, `noise`, `colourNoise` and `blur` are 0...1; `clarity`, `texture` and
/// `dehaze` are -1...1. `blur` needs the frame's depth and does nothing without it; `focus` is the depth kept sharp, 1 the nearest.
public struct Detail: Codable, Equatable, Sendable {
    public static let neutral = Detail()
    public var sharpen = 0.0, clarity = 0.0, texture = 0.0, dehaze = 0.0, noise = 0.0, colourNoise = 0.0
    // Format 11. Written only when set.
    public var blur = 0.0, focus = 1.0
    public var unknown: [String: JSONValue] = [:]

    public init(sharpen: Double = 0, clarity: Double = 0, texture: Double = 0, dehaze: Double = 0,
                noise: Double = 0, colourNoise: Double = 0, blur: Double = 0, focus: Double = 1, unknown: [String: JSONValue] = [:]) {
        self.sharpen = sharpen; self.clarity = clarity; self.texture = texture; self.dehaze = dehaze
        self.noise = noise; self.colourNoise = colourNoise; self.blur = blur; self.focus = focus; self.unknown = unknown
    }

    /// The focus is ignored: with no blur it changes nothing.
    public var isNeutral: Bool { sharpen == 0 && clarity == 0 && texture == 0 && dehaze == 0 && noise == 0 && colourNoise == 0 && blur == 0 }

    init?(json: JSONValue) {
        guard case .object(var rest) = json,
              let sharpen = take("sharpen", from: &rest), let clarity = take("clarity", from: &rest),
              let texture = take("texture", from: &rest), let dehaze = take("dehaze", from: &rest),
              let noise = take("noise", from: &rest), let colourNoise = take("colourNoise", from: &rest),
              let blur = take("blur", from: &rest), let focus = number("focus", 1, from: &rest) else { return nil }
        self.init(sharpen: sharpen, clarity: clarity, texture: texture, dehaze: dehaze, noise: noise, colourNoise: colourNoise, blur: blur, focus: focus, unknown: rest)
    }

    public init(from decoder: Decoder) throws { self = try decodeObject(decoder) { Detail(json: $0) } }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        for (k, v) in unknown { try c.encode(v, forKey: Key(k)) }
        try c.encode(sharpen, forKey: Key("sharpen"))
        try c.encode(clarity, forKey: Key("clarity"))
        try c.encode(texture, forKey: Key("texture"))
        try c.encode(dehaze, forKey: Key("dehaze"))
        try c.encode(noise, forKey: Key("noise"))
        try c.encode(colourNoise, forKey: Key("colourNoise"))
        if blur != 0 { try c.encode(blur, forKey: Key("blur")); try c.encode(focus, forKey: Key("focus")) }
    }
}

/// Lens corrections. `fringe` and `midpoint` are 0...1; `distortion` and `vignette` are -1...1.
public struct Optics: Codable, Equatable, Sendable {
    public var lensCorrection = true
    public var fringe = 0.0, distortion = 0.0, vignette = 0.0, midpoint = 0.5
    public var unknown: [String: JSONValue] = [:]

    public init(lensCorrection: Bool = true, fringe: Double = 0, distortion: Double = 0, vignette: Double = 0,
                midpoint: Double = 0.5, unknown: [String: JSONValue] = [:]) {
        self.lensCorrection = lensCorrection; self.fringe = fringe; self.distortion = distortion
        self.vignette = vignette; self.midpoint = midpoint; self.unknown = unknown
    }

    /// The midpoint is ignored: with no vignette it changes nothing.
    public var isNeutral: Bool { lensCorrection && fringe == 0 && distortion == 0 && vignette == 0 }
    public var warps: Bool { fringe != 0 || distortion != 0 }

    init?(json: JSONValue) {
        guard case .object(var rest) = json else { return nil }
        var lens = true
        switch rest.removeValue(forKey: "lensCorrection") {
        case nil: break
        case .bool(let b)?: lens = b
        default: return nil
        }
        func number(_ key: String, _ fallback: Double) -> Double? { rest[key] == nil ? fallback : take(key, from: &rest) }
        guard let fringe = number("fringe", 0), let distortion = number("distortion", 0),
              let vignette = number("vignette", 0), let midpoint = number("midpoint", 0.5) else { return nil }
        self.init(lensCorrection: lens, fringe: fringe, distortion: distortion, vignette: vignette, midpoint: midpoint, unknown: rest)
    }

    public init(from decoder: Decoder) throws { self = try decodeObject(decoder) { Optics(json: $0) } }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        for (k, v) in unknown { try c.encode(v, forKey: Key(k)) }
        try c.encode(lensCorrection, forKey: Key("lensCorrection"))
        try c.encode(fringe, forKey: Key("fringe"))
        try c.encode(distortion, forKey: Key("distortion"))
        try c.encode(vignette, forKey: Key("vignette"))
        try c.encode(midpoint, forKey: Key("midpoint"))
    }
}
