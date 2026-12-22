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
    private var isDragging = false          // a finger is down on the dial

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

    /// Where a key's ring stands, in stops and parts of a stop, for drawing: it moves with the value and with a finger between stops.
    public func position(of key: ControlKey) -> Double {
        Double(current(key)) + (key == lit && degreesPerStop > 0 ? turn / degreesPerStop : 0)
    }

    /// Puts a key straight on a stop, as when a turn takes over from automatic. A stop the camera does not accept changes nothing.
    public mutating func place(_ key: ControlKey, at i: Int) {
        guard ladders[key]?.stops.indices.contains(i) == true, allowed[key]?.contains(i) ?? true else { return }
        index[key] = i
        if key == lit { turn = 0; pastEnd = 0 }
    }

    /// Back to the automatic stop (or 0 for exposure and tint).
    public mutating func home(_ key: ControlKey) {
        if key == lit { rest() }
        if let auto = ladders[key]?.autoIndex { index[key] = auto }
    }

    public mutating func light(_ key: ControlKey) -> [ControlFeel] {
        guard key != lit else { return [] }
        lit = key
        rest()                                           // ends a drag silently, so the old finger's flick cannot coast the new key
        isDragging = false
        return [.keyClick]
    }

    /// Clears the key's allowed stops, whose indices belonged to the old ladder: callers must re-send `setAllowed` after it.
    public mutating func setLadder(_ ladder: Ladder) -> [ControlFeel] {
        // A lens with one aperture states it without anyone having set it: that is not a choice to carry over.
        let wasFixed = ladders[ladder.key]?.isFixed ?? true, old = stop(for: ladder.key)
        ladders[ladder.key] = ladder
        index[ladder.key] = (wasFixed ? nil : old.value.map { ladder.index(nearest: $0) }) ?? ladder.autoIndex ?? 0
        allowed[ladder.key] = nil
        if ladder.key == lit { rest() }
        return []
    }

    public mutating func setAllowed(_ stops: Set<Int>?, for key: ControlKey) -> [ControlFeel] {
        allowed[key] = stops
        if key == lit { wallFelt = false }
        guard let stops, let ladder = ladders[key], !ladder.stops.isEmpty, !stops.contains(current(key)) else { return [] }
        let here = current(key)
        if let auto = ladder.autoIndex, stops.contains(auto) || stops.isEmpty {
            index[key] = auto
        } else if let nearest = stops.filter({ ladder.stops.indices.contains($0) }).min(by: { (abs($0 - here), $0) < (abs($1 - here), $1) }) {
            index[key] = nearest
        }
        guard current(key) != here else { return [] }
        if key == lit { turn = 0; pastEnd = 0 }
        return [.refused]
    }

    public mutating func beginDrag() -> [ControlFeel] {
        isCoasting = false
        velocity = 0
        wallFelt = false
        isDragging = true
        return []
    }

    public mutating func drag(byDegrees delta: Double) -> [ControlFeel] {
        move(by: Self.finite(delta))
    }

    public mutating func endDrag(velocity degreesPerSecond: Double, reduceMotion: Bool) -> [ControlFeel] {
        // Stopped under the finger (the shutter was pressed) and turned on since: it still ends in a detent.
        guard isDragging else { return isCoasting ? [] : settle() }
        isDragging = false
        let v = Self.finite(degreesPerSecond)
        if pastEnd != 0, v != 0, v.sign != pastEnd.sign { pastEnd = 0; turn = 0 }   // a flick away from an end leaves it at once
        // A release against an end, or a slow one, settles; only a free flick coasts.
        guard !reduceMotion, !isFixed, pastEnd == 0, abs(v) >= 216 * scale else { return settle() }
        velocity = v
        isCoasting = true
        return []
    }

    public mutating func coast(seconds dt: Double) -> [ControlFeel] {
        guard isCoasting else { return [] }
        guard !isFixed else { rest(); return [] }
        let dt = min(max(Self.finite(dt), 0), 0.04)
        wallFelt = false                                 // a coast that reaches the end always ends on a wall
        var feels = move(by: velocity * dt)
        velocity *= pow(0.985, dt * 1000)              // the spec's decelerationRate: a light, quick coast
        if pastEnd != 0 {
            _ = settle()
            if feels.last != .wall { feels.append(.wall) }
        } else if abs(velocity) < 20 * scale {          // about three stops a second: a flick runs down through its last detents
            feels += settle()
        }
        return feels
    }

    public mutating func step(_ by: Int) -> [ControlFeel] {
        rest()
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
        isDragging = false
        return []
    }

    // MARK: - Mechanics

    private var ladder: Ladder? { ladders[lit] }
    private var isFixed: Bool { ladder?.isFixed ?? true }
    private var degreesPerStop: Double { ladder.map { $0.isFixed ? 0 : $0.degreesPerStop } ?? 0 }
    private var scale: Double { degreesPerStop / 6 }

    private func current(_ key: ControlKey) -> Int { index[key] ?? ladders[key]?.autoIndex ?? 0 }

    private static func finite(_ x: Double) -> Double { x.isFinite ? x : 0 }

    /// The next allowed stop with a value in a direction from the lit key's stop, or nil at an end: a ring never turns onto automatic.
    private func neighbour(_ direction: Int) -> Int? {
        guard let ladder, !ladder.isFixed, direction != 0 else { return nil }
        let accepted = allowed[lit]
        var i = current(lit) + direction
        while ladder.stops.indices.contains(i) {
            if ladder.stops[i].value != nil, accepted?.contains(i) ?? true { return i }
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
                pastEnd = Self.bounded(pushed, step)
                turn = Self.resisted(pushed, step)
                return []
            }
            pastEnd = 0                                  // the finger has left the end; .wall re-arms half a stop later
            turn = 0
            remaining = pushed
        }
        turn += remaining
        var feels: [ControlFeel] = []
        while turn != 0 {
            let direction = turn > 0 ? 1 : -1
            guard let next = neighbour(direction) else {
                pastEnd = Self.bounded(turn, step)
                turn = Self.resisted(turn, step)
                if !wallFelt { wallFelt = true; feels.append(.wall) }
                break
            }
            guard abs(turn) >= step else { break }
            index[lit] = next
            turn -= Double(direction) * step
            wallFelt = false
            feels.append(feel(next))
        }
        if pastEnd == 0, abs(turn) >= step / 2 { wallFelt = false }
        return feels
    }

    /// The raw push beyond an end goes no deeper than the point where the resisted turn stops growing.
    private static func bounded(_ past: Double, _ step: Double) -> Double {
        let limit = step / 2 / 0.22
        return min(max(past, -limit), limit)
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
