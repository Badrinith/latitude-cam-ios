import Foundation

public enum MaskKind: String, CaseIterable, Sendable {
    case brightness, colour, brush, subject, depth, linear, radial

    /// Only drawn masks belong to one photo; every other kind travels with a pasted or named look.
    public var carriesWithLook: Bool { self != .brush && self != .linear && self != .radial }

    public var title: String {
        switch self {
        case .brightness: "Brightness"
        case .colour: "Colour"
        case .brush: "Brush"
        case .subject: "Subject"
        case .depth: "Depth"
        case .linear: "Gradient"
        case .radial: "Oval"
        }
    }
}

/// A non-finite value reads as `fallback`; a finite one is held inside `range`.
func fit(_ v: Double, _ range: ClosedRange<Double>, _ fallback: Double) -> Double {
    v.isFinite ? min(max(v, range.lowerBound), range.upperBound) : fallback
}

/// Removes a number from `rest`: `fallback` when the key is missing, nil when it is there but not a number.
func number(_ key: String, _ fallback: Double, from rest: inout [String: JSONValue]) -> Double? {
    rest[key] == nil ? fallback : take(key, from: &rest)
}

private func flag(_ key: String, from rest: inout [String: JSONValue]) -> Bool? {
    switch rest.removeValue(forKey: key) {
    case nil: return false
    case .bool(let b)?: return b
    default: return nil
    }
}

/// One brush stroke. `points` are x, y pairs normalised to the upright source's width and height; `radius` is a fraction of
/// its long edge.
public struct BrushStroke: Codable, Equatable, Sendable {
    public var points: [Double] = []
    public var radius = 0.05      // 0.002...0.25
    public var feather = 0.5      // 0...1
    public var flow = 1.0         // 0...1
    public var erase = false
    public var unknown: [String: JSONValue] = [:]

    public init(points: [Double] = [], radius: Double = 0.05, feather: Double = 0.5, flow: Double = 1, erase: Bool = false,
                unknown: [String: JSONValue] = [:]) {
        self.points = points; self.radius = radius; self.feather = feather; self.flow = flow; self.erase = erase; self.unknown = unknown
    }

    /// Every value in range; a pair with a non-finite value is dropped.
    public func clamped() -> BrushStroke {
        var s = self
        s.radius = fit(radius, 0.002...0.25, 0.05); s.feather = fit(feather, 0...1, 0.5); s.flow = fit(flow, 0...1, 1)
        s.points = stride(from: 0, to: points.count - 1, by: 2)
            .filter { points[$0].isFinite && points[$0 + 1].isFinite }
            .flatMap { [points[$0], points[$0 + 1]] }
        return s
    }

    init?(json: JSONValue) {
        guard case .object(var rest) = json else { return nil }
        var points: [Double] = []
        switch rest.removeValue(forKey: "points") {
        case nil: break
        case .array(let a)?:
            for case .number(let v) in a { points.append(v) }
            guard points.count == a.count, a.count % 2 == 0 else { return nil }
        default: return nil
        }
        guard let radius = number("radius", 0.05, from: &rest), let feather = number("feather", 0.5, from: &rest),
              let flow = number("flow", 1, from: &rest), let erase = flag("erase", from: &rest) else { return nil }
        self.init(points: points, radius: radius, feather: feather, flow: flow, erase: erase, unknown: rest)
    }

    public init(from decoder: Decoder) throws { self = try decodeObject(decoder) { BrushStroke(json: $0) } }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        for (k, v) in unknown { try c.encode(v, forKey: Key(k)) }
        try c.encode(points, forKey: Key("points"))
        try c.encode(radius, forKey: Key("radius"))
        try c.encode(feather, forKey: Key("feather"))
        try c.encode(flow, forKey: Key("flow"))
        try c.encode(erase, forKey: Key("erase"))
    }
}

/// The changes a mask makes, as deltas on the base recipe. `exposure` is -3...3 stops, `sharpen` 0...1, the rest -1...1.
/// `temperature` is in units of 40 mireds from the base white; `curve` applies after the base curve.
public struct LocalAdjustments: Codable, Equatable, Sendable {
    public var exposure = 0.0
    public var contrast = 0.0, highlights = 0.0, shadows = 0.0, whites = 0.0, blacks = 0.0
    public var temperature = 0.0, tint = 0.0, vibrance = 0.0, saturation = 0.0
    public var curve = ToneCurves.neutral
    public var sharpen = 0.0
    public var brightness = 0.0      // format 11; 0 is not written
    public var clarity = 0.0, texture = 0.0, dehaze = 0.0
    public var unknown: [String: JSONValue] = [:]

    private static var unitKeys: [(String, WritableKeyPath<LocalAdjustments, Double>)] { [
        ("contrast", \.contrast), ("highlights", \.highlights), ("shadows", \.shadows), ("whites", \.whites), ("blacks", \.blacks),
        ("temperature", \.temperature), ("tint", \.tint), ("vibrance", \.vibrance), ("saturation", \.saturation),
        ("clarity", \.clarity), ("texture", \.texture), ("dehaze", \.dehaze), ("brightness", \.brightness),
    ] }

    public init(exposure: Double = 0, contrast: Double = 0, highlights: Double = 0, shadows: Double = 0, whites: Double = 0,
                blacks: Double = 0, temperature: Double = 0, tint: Double = 0, vibrance: Double = 0, saturation: Double = 0,
                curve: ToneCurves = .neutral, sharpen: Double = 0, clarity: Double = 0, texture: Double = 0, dehaze: Double = 0,
                unknown: [String: JSONValue] = [:]) {
        self.exposure = exposure; self.contrast = contrast; self.highlights = highlights; self.shadows = shadows
        self.whites = whites; self.blacks = blacks; self.temperature = temperature; self.tint = tint
        self.vibrance = vibrance; self.saturation = saturation; self.curve = curve; self.sharpen = sharpen
        self.clarity = clarity; self.texture = texture; self.dehaze = dehaze; self.unknown = unknown
    }

    public var isNeutral: Bool {
        exposure == 0 && sharpen == 0 && curve.isIdentity && Self.unitKeys.allSatisfy { self[keyPath: $0.1] == 0 }
    }

    public var hasDetail: Bool {
        let c = clamped()
        return c.sharpen != 0 || c.clarity != 0 || c.texture != 0 || c.dehaze != 0
    }

    /// Every value in range, each curve point in 0...1; a non-finite value reads as its default.
    public func clamped() -> LocalAdjustments {
        var l = self
        l.exposure = fit(exposure, -3...3, 0); l.sharpen = fit(sharpen, 0...1, 0)
        for (_, k) in Self.unitKeys { l[keyPath: k] = fit(self[keyPath: k], -1...1, 0) }
        func points(_ p: [Double]) -> [Double] { zip(p, ToneCurves.identity).map { fit($0, 0...1, $1) } }
        l.curve.all = points(curve.all); l.curve.red = points(curve.red)
        l.curve.green = points(curve.green); l.curve.blue = points(curve.blue)
        return l
    }

    init?(json: JSONValue) {
        guard case .object(var rest) = json, let exposure = take("exposure", from: &rest),
              let sharpen = take("sharpen", from: &rest) else { return nil }
        var l = LocalAdjustments(exposure: exposure, sharpen: sharpen)
        for (key, k) in Self.unitKeys {
            guard let v = take(key, from: &rest) else { return nil }
            l[keyPath: k] = v
        }
        if let c = rest.removeValue(forKey: "curve") {
            guard let curve = ToneCurves(json: c) else { return nil }
            l.curve = curve
        }
        l.unknown = rest
        self = l
    }

    public init(from decoder: Decoder) throws { self = try decodeObject(decoder) { LocalAdjustments(json: $0) } }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        for (k, v) in unknown { try c.encode(v, forKey: Key(k)) }
        try c.encode(exposure, forKey: Key("exposure"))
        for (key, k) in Self.unitKeys where key != "brightness" || brightness != 0 { try c.encode(self[keyPath: k], forKey: Key(key)) }
        try c.encode(curve, forKey: Key("curve"))
        try c.encode(sharpen, forKey: Key("sharpen"))
    }
}

/// A part of the picture, chosen by brightness, colour, brush, shape or a matte, and the changes made there.
public struct Mask: Codable, Equatable, Sendable, Identifiable {
    /// The renderer uses the first `limit` masks; a recipe may hold more.
    public static let limit = 8

    public var id: UUID
    public var kind: MaskKind
    public var invert = false
    public var amount = 1.0                       // 0...1
    public var low = 0.6, high = 1.0, feather = 0.3  // brightness 0...1; feather also softens colour
    public var hue = 220.0, range = 30.0          // colour: degrees, and half-width 1...90
    public var strokes: [BrushStroke] = []
    /// Format 11: two points, normalised to the upright source like a stroke's. A gradient is full at the first and gone at the
    /// second; an oval's first is its centre and its second its half width and half height.
    public var shape = SIMD4(0.5, 0.1, 0.5, 0.55)
    public var local = LocalAdjustments()
    public var unknown: [String: JSONValue] = [:]

    public init(id: UUID = UUID(), kind: MaskKind) { self.id = id; self.kind = kind }

    /// A depth mask starts on the near half.
    public static func newDepth(id: UUID = UUID()) -> Mask { var m = Mask(id: id, kind: .depth); m.low = 0.5; m.high = 1; return m }

    /// A gradient from the top, or an oval in the middle.
    public static func newShape(_ kind: MaskKind, id: UUID = UUID()) -> Mask {
        var m = Mask(id: id, kind: kind)
        if kind == .radial { m.shape = SIMD4(0.5, 0.45, 0.3, 0.25); m.feather = 0.5 }
        return m
    }

    /// Every value in range, `low <= high`; a non-finite value reads as its default.
    public func clamped() -> Mask {
        var m = self
        m.amount = fit(amount, 0...1, 1); m.feather = fit(feather, 0...1, 0.3)
        let a = fit(low, 0...1, 0.6), b = fit(high, 0...1, 1)
        m.low = min(a, b); m.high = max(a, b)
        m.hue = hue.isFinite ? (hue.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) : 220
        m.range = fit(range, 1...90, 30)
        m.strokes = strokes.map { $0.clamped() }
        let fallback = Mask.newShape(kind).shape
        for i in 0..<4 { m.shape[i] = kind == .radial && i > 1 ? fit(shape[i], 0.01...3, fallback[i]) : fit(shape[i], -2...3, fallback[i]) }
        m.local = local.clamped()
        return m
    }

    public var isNeutral: Bool { let c = clamped(); return c.amount == 0 || c.local.isNeutral }

    /// Nil when `id` or `kind` is missing (a mask has no meaning without them) or any known field is mistyped.
    init?(json: JSONValue) {
        guard case .object(var rest) = json,
              case .string(let s)? = rest.removeValue(forKey: "id"), let id = UUID(uuidString: s),
              case .string(let k)? = rest.removeValue(forKey: "kind"), let kind = MaskKind(rawValue: k),
              let invert = flag("invert", from: &rest),
              let amount = number("amount", 1, from: &rest), let low = number("low", 0.6, from: &rest),
              let high = number("high", 1, from: &rest), let feather = number("feather", 0.3, from: &rest),
              let hue = number("hue", 220, from: &rest), let range = number("range", 30, from: &rest) else { return nil }
        var m = Mask(id: id, kind: kind)
        m.invert = invert; m.amount = amount; m.low = low; m.high = high; m.feather = feather; m.hue = hue; m.range = range
        switch rest.removeValue(forKey: "strokes") {
        case nil: break
        case .array(let a)?:
            for s in a {
                guard let stroke = BrushStroke(json: s) else { return nil }
                m.strokes.append(stroke)
            }
        default: return nil
        }
        switch rest.removeValue(forKey: "shape") {
        case nil: break
        case .array(let a)?:
            guard a.count == 4 else { return nil }
            for (i, v) in a.enumerated() { guard case .number(let n) = v else { return nil }; m.shape[i] = n }
        default: return nil
        }
        if let l = rest.removeValue(forKey: "local") {
            guard let local = LocalAdjustments(json: l) else { return nil }
            m.local = local
        }
        m.unknown = rest
        self = m
    }

    public init(from decoder: Decoder) throws { self = try decodeObject(decoder) { Mask(json: $0) } }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        for (k, v) in unknown { try c.encode(v, forKey: Key(k)) }
        try c.encode(id.uuidString, forKey: Key("id"))
        try c.encode(kind.rawValue, forKey: Key("kind"))
        try c.encode(invert, forKey: Key("invert"))
        try c.encode(amount, forKey: Key("amount"))
        try c.encode(low, forKey: Key("low"))
        try c.encode(high, forKey: Key("high"))
        try c.encode(feather, forKey: Key("feather"))
        try c.encode(hue, forKey: Key("hue"))
        try c.encode(range, forKey: Key("range"))
        try c.encode(strokes, forKey: Key("strokes"))
        if kind == .linear || kind == .radial { try c.encode((0..<4).map { shape[$0] }, forKey: Key("shape")) }
        try c.encode(local, forKey: Key("local"))
    }
}

extension Recipe {
    /// The mask with `id`, else a neutral brush with that id; setting a mask that is not there does nothing.
    public subscript(mask id: UUID) -> Mask {
        get { masks.first { $0.id == id } ?? Mask(id: id, kind: .brush) }
        set { if let i = masks.firstIndex(where: { $0.id == id }) { masks[i] = newValue } }
    }

    /// The base recipe plus the mask's deltas, with no masks. The curve stays the base's (`ToneCurve.composed` adds the mask's).
    public func applying(_ m: Mask, asShot: WhitePoint = .d65) -> Recipe {
        let l = m.clamped().local
        var r = self
        r.masks = []
        func add(_ k: WritableKeyPath<Recipe, Double>, _ d: Double, _ range: ClosedRange<Double> = -1...1) {
            r[keyPath: k] = min(max(r[keyPath: k] + d, range.lowerBound), range.upperBound)
        }
        add(\.exposure, l.exposure, -3...3)
        add(\.brightness, l.brightness)
        add(\.contrast, l.contrast); add(\.highlights, l.highlights); add(\.shadows, l.shadows)
        add(\.whites, l.whites); add(\.blacks, l.blacks)
        add(\.tint, l.tint); add(\.vibrance, l.vibrance); add(\.saturation, l.saturation)
        add(\.detail.sharpen, l.sharpen, 0...1)
        add(\.detail.clarity, l.clarity); add(\.detail.texture, l.texture); add(\.detail.dehaze, l.dehaze)
        if l.temperature != 0 {
            let mired = min(max(1e6 / (temperature ?? asShot.kelvin) - 40 * l.temperature, 40), 667)
            r.temperature = 1e6 / mired
        }
        return r
    }

    /// The first `Mask.limit` masks, clamped, without the neutral ones, each with its index in `masks`.
    public var renderedMasks: [(index: Int, mask: Mask)] {
        masks.prefix(Mask.limit).enumerated().compactMap { i, m in
            let c = m.clamped()
            return c.isNeutral ? nil : (index: i, mask: c)
        }
    }
}
