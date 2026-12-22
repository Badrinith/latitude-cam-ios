import Foundation

/// The eight colour bands of the mixer. The raw value is the JSON key.
public enum MixerBand: String, CaseIterable, Sendable {
    case red, orange, yellow, green, aqua, blue, purple, magenta

    public var title: String { rawValue.capitalized }
    /// The band's centre in OKLCH degrees.
    public var hue: Double {
        switch self {
        case .red: 29
        case .orange: 60
        case .yellow: 110
        case .green: 142
        case .aqua: 195
        case .blue: 264
        case .purple: 300
        case .magenta: 328
        }
    }
}

struct Key: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(_ s: String) { stringValue = s }
    init?(stringValue: String) { self.init(stringValue) }
    init?(intValue: Int) { nil }
}

/// Removes a number from `rest`: 0 when the key is missing, nil when it is there but not a number.
func take(_ key: String, from rest: inout [String: JSONValue]) -> Double? {
    switch rest.removeValue(forKey: key) {
    case nil: return 0
    case .number(let v)?: return v
    default: return nil
    }
}

func decodeObject<T>(_ decoder: Decoder, _ make: (JSONValue) -> T?) throws -> T {
    let json = JSONValue.object(try decoder.singleValueContainer().decode([String: JSONValue].self))
    guard let value = make(json) else {
        throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "bad \(T.self)"))
    }
    return value
}

/// One band's shift. Each value is -1...1.
public struct MixerShift: Codable, Equatable, Sendable {
    public var hue = 0.0, saturation = 0.0, brightness = 0.0
    /// Fields this version does not know, kept verbatim; a key named like a known field is dropped on write (known wins).
    public var unknown: [String: JSONValue] = [:]

    public init(hue: Double = 0, saturation: Double = 0, brightness: Double = 0, unknown: [String: JSONValue] = [:]) {
        self.hue = hue; self.saturation = saturation; self.brightness = brightness; self.unknown = unknown
    }

    public var isNeutral: Bool { hue == 0 && saturation == 0 && brightness == 0 }

    init?(json: JSONValue) {
        guard case .object(var rest) = json,
              let hue = take("hue", from: &rest), let saturation = take("saturation", from: &rest),
              let brightness = take("brightness", from: &rest) else { return nil }
        self.init(hue: hue, saturation: saturation, brightness: brightness, unknown: rest)
    }

    public init(from decoder: Decoder) throws { self = try decodeObject(decoder) { MixerShift(json: $0) } }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        for (k, v) in unknown { try c.encode(v, forKey: Key(k)) }
        try c.encode(hue, forKey: Key("hue"))
        try c.encode(saturation, forKey: Key("saturation"))
        try c.encode(brightness, forKey: Key("brightness"))
    }
}

/// Per-band hue, saturation and brightness shifts. A missing band reads as neutral.
public struct Mixer: Codable, Equatable, Sendable {
    public static let neutral = Mixer()
    private var shifts: [MixerBand: MixerShift] = [:]
    /// Bands this version does not know, kept verbatim.
    public var unknown: [String: JSONValue] = [:]

    public init(unknown: [String: JSONValue] = [:]) { self.unknown = unknown }

    public subscript(_ band: MixerBand) -> MixerShift {
        get { shifts[band] ?? MixerShift() }
        set { shifts[band] = newValue }
    }

    public var isNeutral: Bool { MixerBand.allCases.allSatisfy { self[$0].isNeutral } }

    // Equality ignores a stored neutral band: it reads the same as a missing one.
    public static func == (a: Mixer, b: Mixer) -> Bool {
        a.unknown == b.unknown && MixerBand.allCases.allSatisfy { a[$0] == b[$0] }
    }

    init?(json: JSONValue) {
        guard case .object(var rest) = json else { return nil }
        var mixer = Mixer()
        for band in MixerBand.allCases {
            guard let v = rest.removeValue(forKey: band.rawValue) else { continue }
            guard let shift = MixerShift(json: v) else { return nil }
            mixer[band] = shift
        }
        mixer.unknown = rest
        self = mixer
    }

    public init(from decoder: Decoder) throws { self = try decodeObject(decoder) { Mixer(json: $0) } }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        for (k, v) in unknown { try c.encode(v, forKey: Key(k)) }
        for band in MixerBand.allCases { try c.encode(self[band], forKey: Key(band.rawValue)) }
    }
}

/// One colour wheel of the grade: hue in OKLCH degrees 0..<360, amount 0...1, brightness -1...1 (format 11; 0 is not written).
public struct GradeWheel: Codable, Equatable, Sendable {
    public var hue = 0.0, amount = 0.0, brightness = 0.0
    public var unknown: [String: JSONValue] = [:]

    public init(hue: Double = 0, amount: Double = 0, brightness: Double = 0, unknown: [String: JSONValue] = [:]) {
        self.hue = hue; self.amount = amount; self.brightness = brightness; self.unknown = unknown
    }

    init?(json: JSONValue) {
        guard case .object(var rest) = json,
              let hue = take("hue", from: &rest), let amount = take("amount", from: &rest),
              let brightness = take("brightness", from: &rest) else { return nil }
        self.init(hue: hue, amount: amount, brightness: brightness, unknown: rest)
    }

    public init(from decoder: Decoder) throws { self = try decodeObject(decoder) { GradeWheel(json: $0) } }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        for (k, v) in unknown { try c.encode(v, forKey: Key(k)) }
        try c.encode(hue, forKey: Key("hue"))
        try c.encode(amount, forKey: Key("amount"))
        if brightness != 0 { try c.encode(brightness, forKey: Key("brightness")) }
    }
}

/// Three-way colour grade. `balance` is -1...1.
public struct Grade: Codable, Equatable, Sendable {
    public static let neutral = Grade()
    public var shadows = GradeWheel(), midtones = GradeWheel(), highlights = GradeWheel()
    public var balance = 0.0
    public var unknown: [String: JSONValue] = [:]

    public init(shadows: GradeWheel = GradeWheel(), midtones: GradeWheel = GradeWheel(), highlights: GradeWheel = GradeWheel(),
                balance: Double = 0, unknown: [String: JSONValue] = [:]) {
        self.shadows = shadows; self.midtones = midtones; self.highlights = highlights
        self.balance = balance; self.unknown = unknown
    }

    /// The picture is unchanged unless a wheel has an amount above 0 or a brightness: a wheel's hue, and the balance, move nothing on their own.
    /// The renderer skips the grade on this, and the digest drops it on this, so the two always agree.
    public var isNeutral: Bool { ![shadows, midtones, highlights].contains { $0.amount > 0 || $0.brightness != 0 } }

    init?(json: JSONValue) {
        guard case .object(var rest) = json else { return nil }
        func wheel(_ key: String) -> GradeWheel? {
            guard let v = rest.removeValue(forKey: key) else { return GradeWheel() }
            return GradeWheel(json: v)
        }
        guard let s = wheel("shadows"), let m = wheel("midtones"), let h = wheel("highlights"),
              let balance = take("balance", from: &rest) else { return nil }
        self.init(shadows: s, midtones: m, highlights: h, balance: balance, unknown: rest)
    }

    public init(from decoder: Decoder) throws { self = try decodeObject(decoder) { Grade(json: $0) } }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        for (k, v) in unknown { try c.encode(v, forKey: Key(k)) }
        try c.encode(shadows, forKey: Key("shadows"))
        try c.encode(midtones, forKey: Key("midtones"))
        try c.encode(highlights, forKey: Key("highlights"))
        try c.encode(balance, forKey: Key("balance"))
    }
}
