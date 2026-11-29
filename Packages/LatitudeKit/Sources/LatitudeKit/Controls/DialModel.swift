import Foundation

/// What the hand should feel. The app turns each into a haptic; nothing else may start one.
public enum ControlFeel: Sendable, Equatable { case tick, fullStop, autoStop, wall, keyClick, lockBump, shutterSnap, refused }

/// The control dial's behaviour: which key is lit, which stop each key is on, and how a finger, a flick
/// or the camera's refusals move it. Pure and deterministic; time arrives only through `coast(seconds:)`.
public struct DialModel: Sendable, Equatable {
    public private(set) var lit: ControlKey
    public private(set) var ladders: [ControlKey: Ladder]
    public private(set) var index: [ControlKey: Int]            // the stop each key is on
    public private(set) var allowed: [ControlKey: Set<Int>]     // stops the camera accepts; missing means all
    public private(set) var turn: Double                         // degrees past the current stop while a finger is down; 0 at rest
    public private(set) var isCoasting: Bool

    private var velocity: Double = 0        // degrees per second while coasting
    private var pastEnd: Double = 0         // raw finger movement beyond an end; turn is its resisted shadow
    private var wallFelt = false            // .wall already given for this visit to the end (or this drag, if fixed)

    private static let blank = Stop(label: "", value: nil, isWhole: false)

    public init(ladders: [ControlKey: Ladder], lit: ControlKey = .shutter) {
        self.lit = lit
        self.ladders = ladders
        self.index = ladders.mapValues { $0.autoIndex ?? 0 }
        self.allowed = [:]
        self.turn = 0
        self.isCoasting = false
    }

    public var stop: Stop { stop(for: lit) }

    public func stop(for key: ControlKey) -> Stop {
        guard let ladder = ladders[key], !ladder.stops.isEmpty else { return Self.blank }
        return ladder.stops[min(max(current(key), 0), ladder.stops.count - 1)]
    }

    /// The rim's rotation in degrees, for drawing: it moves with the value and with a finger between stops.
    public var rotation: Double { -(Double(current(lit)) * degreesPerStop + turn) }

    public mutating func light(_ key: ControlKey) -> [ControlFeel] {
        guard key != lit else { return [] }
        lit = key
        rest()
        return [.keyClick]
    }

    public mutating func setLadder(_ ladder: Ladder) -> [ControlFeel] {
        let old = stop(for: ladder.key)
        ladders[ladder.key] = ladder
        index[ladder.key] = old.value.map { ladder.index(nearest: $0) } ?? ladder.autoIndex ?? 0
        if ladder.key == lit { turn = 0; pastEnd = 0 }
        return []
    }

    public mutating func setAllowed(_ stops: Set<Int>?, for key: ControlKey) -> [ControlFeel] {
        allowed[key] = stops
        guard let stops, let ladder = ladders[key], !ladder.stops.isEmpty, !stops.contains(current(key)) else { return [] }
        let here = current(key)
        if let auto = ladder.autoIndex, stops.contains(auto) || stops.isEmpty {
            index[key] = auto
        } else if let nearest = stops.filter({ ladder.stops.indices.contains($0) }).min(by: { (abs($0 - here), $0) < (abs($1 - here), $1) }) {
            index[key] = nearest
        }
        if key == lit { turn = 0; pastEnd = 0 }
        return [.refused]
    }

    public mutating func beginDrag() -> [ControlFeel] {
        isCoasting = false
        velocity = 0
        wallFelt = false
        return []
    }

    public mutating func drag(byDegrees delta: Double) -> [ControlFeel] {
        move(by: Self.finite(delta))
    }

    public mutating func endDrag(velocity degreesPerSecond: Double, reduceMotion: Bool) -> [ControlFeel] {
        let v = Self.finite(degreesPerSecond)
        // A release against an end, or a slow one, settles; only a free flick coasts.
        guard !reduceMotion, !isFixed, pastEnd == 0, abs(v) >= 216 * scale else { return settle() }
        velocity = v
        isCoasting = true
        return []
    }

    public mutating func coast(seconds dt: Double) -> [ControlFeel] {
        guard isCoasting else { return [] }
        let dt = min(max(Self.finite(dt), 0), 0.04)
        wallFelt = false                                 // a coast that reaches the end always ends on a wall
        var feels = move(by: velocity * dt)
        velocity *= pow(0.994, dt * 1000)
        if pastEnd != 0 {
            _ = settle()
            if feels.last != .wall { feels.append(.wall) }
        } else if abs(velocity) < 144 * scale {
            feels += settle()
        }
        return feels
    }

    public mutating func step(_ by: Int) -> [ControlFeel] {
        let direction = by.signum()
        var feels: [ControlFeel] = []
        for _ in 0..<by.magnitude {
            guard let next = neighbour(direction) else { feels.append(.wall); break }
            index[lit] = next
            feels.append(feel(next))
        }
        return feels
    }

    public mutating func cancel() -> [ControlFeel] {
        rest()
        return []
    }

    // MARK: - Mechanics

    private var ladder: Ladder? { ladders[lit] }
    private var isFixed: Bool { ladder?.isFixed ?? true }
    private var degreesPerStop: Double { isFixed ? 0 : ladder!.degreesPerStop }
    private var scale: Double { degreesPerStop / 6 }

    private func current(_ key: ControlKey) -> Int { index[key] ?? ladders[key]?.autoIndex ?? 0 }

    private static func finite(_ x: Double) -> Double { x.isFinite ? x : 0 }

    /// The next allowed stop in a direction from the lit key's stop, or nil at an end.
    private func neighbour(_ direction: Int) -> Int? {
        guard let ladder, !ladder.isFixed, direction != 0 else { return nil }
        let accepted = allowed[lit]
        var i = current(lit) + direction
        while ladder.stops.indices.contains(i) {
            if accepted?.contains(i) ?? true { return i }
            i += direction
        }
        return nil
    }

    private func feel(_ i: Int) -> ControlFeel {
        if i == ladder?.autoIndex { return .autoStop }
        return ladder?.stops[i].isWhole == true ? .fullStop : .tick
    }

    private mutating func rest() {
        turn = 0
        pastEnd = 0
        velocity = 0
        isCoasting = false
        wallFelt = false
    }

    /// Turns the lit key by `delta` degrees of finger movement: detents, then the rubber band at an end.
    private mutating func move(by delta: Double) -> [ControlFeel] {
        guard delta != 0 else { return [] }
        guard !isFixed else {
            if wallFelt { return [] }
            wallFelt = true
            return [.wall]
        }
        let step = degreesPerStop
        var remaining = delta
        if pastEnd != 0 {
            let pushed = pastEnd + remaining
            if pushed.sign == pastEnd.sign && pushed != 0 {
                pastEnd = pushed
                turn = Self.resisted(pushed, step)
                return []
            }
            pastEnd = 0                                  // the finger has left the end
            turn = 0
            wallFelt = false
            remaining = pushed
        }
        turn += remaining
        var feels: [ControlFeel] = []
        while turn != 0 {
            let direction = turn > 0 ? 1 : -1
            guard let next = neighbour(direction) else {
                pastEnd = turn
                turn = Self.resisted(turn, step)
                if !wallFelt { wallFelt = true; feels.append(.wall) }
                break
            }
            guard abs(turn) >= step else { break }
            index[lit] = next
            turn -= Double(direction) * step
            feels.append(feel(next))
        }
        return feels
    }

    private static func resisted(_ past: Double, _ step: Double) -> Double {
        min(max(0.22 * past, -step / 2), step / 2)
    }

    /// Comes to rest on the nearer of the current stop and the next one the turn points at.
    private mutating func settle() -> [ControlFeel] {
        var feels: [ControlFeel] = []
        if pastEnd == 0, !isFixed, abs(turn) >= degreesPerStop / 2, let next = neighbour(turn > 0 ? 1 : -1) {
            index[lit] = next
            feels.append(feel(next))
        }
        rest()
        return feels
    }
}
