import Foundation

public enum FilmBorder: String, CaseIterable, Sendable {
    case none, black, white, film

    public var title: String {
        switch self {
        case .none: "None"
        case .black: "Black"
        case .white: "White"
        case .film: "Film"
        }
    }
}

/// The film-look effects. Each amount is 0...1; neutral is all zero, no border, no stamp.
public struct Effects: Codable, Equatable, Sendable {
    public var leak = 0.0, dust = 0.0, glow = 0.0
    /// Format 11, added to the stock's own; 0 is not written.
    public var halation = 0.0
    public var border = FilmBorder.none
    public var dateStamp = false
    public var unknown: [String: JSONValue] = [:]

    public init(leak: Double = 0, dust: Double = 0, glow: Double = 0, border: FilmBorder = .none, dateStamp: Bool = false, halation: Double = 0,
                unknown: [String: JSONValue] = [:]) {
        self.leak = leak; self.dust = dust; self.glow = glow; self.border = border; self.dateStamp = dateStamp; self.halation = halation; self.unknown = unknown
    }

    public var isNeutral: Bool { leak == 0 && dust == 0 && glow == 0 && halation == 0 && border == .none && !dateStamp }

    /// Every amount inside 0...1; a non-finite one reads as 0.
    public func clamped() -> Effects {
        func unit(_ v: Double) -> Double { v.isFinite ? min(max(v, 0), 1) : 0 }
        var e = self
        e.leak = unit(leak); e.dust = unit(dust); e.glow = unit(glow); e.halation = unit(halation)
        return e
    }

    init?(json: JSONValue) {
        guard case .object(var rest) = json else { return nil }
        var border = FilmBorder.none
        switch rest.removeValue(forKey: "border") {
        case nil: break
        case .string(let s)?: guard let b = FilmBorder(rawValue: s) else { return nil }; border = b
        default: return nil
        }
        var stamp = false
        switch rest.removeValue(forKey: "dateStamp") {
        case nil: break
        case .bool(let b)?: stamp = b
        default: return nil
        }
        guard let leak = take("leak", from: &rest), let dust = take("dust", from: &rest), let glow = take("glow", from: &rest),
              let halation = take("halation", from: &rest) else { return nil }
        self.init(leak: leak, dust: dust, glow: glow, border: border, dateStamp: stamp, halation: halation, unknown: rest)
        self = clamped()
    }

    public init(from decoder: Decoder) throws { self = try decodeObject(decoder) { Effects(json: $0) } }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        for (k, v) in unknown { try c.encode(v, forKey: Key(k)) }
        try c.encode(leak, forKey: Key("leak"))
        try c.encode(dust, forKey: Key("dust"))
        try c.encode(border.rawValue, forKey: Key("border"))
        try c.encode(dateStamp, forKey: Key("dateStamp"))
        try c.encode(glow, forKey: Key("glow"))
        if halation != 0 { try c.encode(halation, forKey: Key("halation")) }
    }
}

/// The day a photo was taken, as the date stamp prints it.
public struct StampDate: Equatable, Sendable {
    public let year: Int, month: Int, day: Int

    /// Nil for a date outside 1905...2254 (a seven-segment stamp has two year digits).
    public init?(_ date: Date, calendar: Calendar = StampDate.gregorian) {
        guard (-3.0e9...8.0e9).contains(date.timeIntervalSinceReferenceDate) else { return nil }
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        guard let y = c.year, let m = c.month, let d = c.day else { return nil }
        year = y % 100; month = m; day = d
    }

    /// `DD MM 'YY`, for example "05 12 '26".
    public var text: String { String(format: "%02ld %02ld '%02ld", day, month, year) }

    /// The phone's time zone, but always the Gregorian year: a Buddhist or Japanese calendar would print the wrong two digits.
    public static var gregorian: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = .current; return c }
}
