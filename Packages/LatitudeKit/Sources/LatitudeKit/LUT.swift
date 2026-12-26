import CryptoKit
import Foundation
import Metal
import simd
import Synchronization

/// A 3D table from display colour to display colour: `size` steps an edge, red running fastest, values 0...1.
public struct Cube: Sendable, Equatable {
    public let size: Int
    public let values: [SIMD4<Float16>]
    /// The most steps kept; a finer file is read down to it. 33 is what most LUTs are made with.
    static let most = 33

    /// What a file is refused for, as it is told.
    public enum Refusal: Error, Equatable { case notALUT, oneDimensional, tooLarge }

    init(size: Int, values: [SIMD4<Float16>]) { self.size = size; self.values = values }
    /// The table of a function.
    init(size: Int = most, _ f: (SIMD3<Float>) -> SIMD3<Float>) {
        var v: [SIMD4<Float16>] = []
        v.reserveCapacity(size * size * size)
        let top = Float(size - 1)
        for b in 0..<size { for g in 0..<size { for r in 0..<size {
            let c = simd_clamp(f(SIMD3(Float(r), Float(g), Float(b)) / top), .zero, .one)
            v.append(SIMD4(Float16(c.x), Float16(c.y), Float16(c.z), 1))
        } } }
        self.init(size: size, values: v)
    }

    /// The text of a .cube file: a 3D table, with its domain if it has one.
    public init(text: Data) throws {
        var size = 0, low = SIMD3<Float>.zero, high = SIMD3<Float>.one, read: [SIMD4<Float16>] = [], isFlat = false
        for line in String(decoding: text, as: UTF8.self).trimmingPrefix("\u{FEFF}").split(whereSeparator: \.isNewline) {
            let words = line.split(whereSeparator: \.isWhitespace)
            guard let first = words.first, !first.hasPrefix("#") else { continue }
            func three() throws -> SIMD3<Float> {
                let n = words.suffix(3).compactMap { Float($0) }
                guard n.count == 3, n.allSatisfy(\.isFinite) else { throw Refusal.notALUT }
                return SIMD3(n[0], n[1], n[2])
            }
            switch first {
            case "LUT_3D_SIZE":
                guard size == 0, words.count == 2, let n = Int(words[1]), n >= 2 else { throw Refusal.notALUT }
                guard n <= 65 else { throw Refusal.tooLarge }
                size = n; read.reserveCapacity(n * n * n)
            case "LUT_1D_SIZE": isFlat = true
            case "DOMAIN_MIN": low = try three()
            case "DOMAIN_MAX": high = try three()
            case "LUT_3D_INPUT_RANGE":
                guard words.count == 3, let a = Float(words[1]), let b = Float(words[2]), a.isFinite, b.isFinite else { throw Refusal.notALUT }
                low = SIMD3(repeating: a); high = SIMD3(repeating: b)
            case let word where word.first?.isLetter == true && Float(word) == nil: continue      // TITLE, and whatever else a maker adds
            default:
                if isFlat && size == 0 { continue }
                guard words.count == 3, size > 0, read.count < size * size * size else { throw Refusal.notALUT }
                let c = simd_clamp(try three(), .zero, .one)
                read.append(SIMD4(Float16(c.x), Float16(c.y), Float16(c.z), 1))
            }
        }
        if size == 0, isFlat { throw Refusal.oneDimensional }
        guard size > 0, read.count == size * size * size, all(high .> low) else { throw Refusal.notALUT }
        let whole = Cube(size: size, values: read)
        // Read down to `most`, and over 0...1 where the file covers another range.
        self = size <= Self.most && low == .zero && high == .one ? whole : Cube { whole.sample(($0 - low) / (high - low)) }
    }

    /// As it is kept in a file: the values alone, which tell the size.
    public var data: Data { values.withUnsafeBytes { Data($0) } }
    public init?(data: Data) {
        let count = data.count / 8, size = Int(cbrt(Double(count)).rounded())
        guard size >= 2, size <= Self.most, size * size * size * 8 == data.count else { return nil }
        var v = [SIMD4<Float16>](repeating: .zero, count: count)
        _ = v.withUnsafeMutableBytes { data.copyBytes(to: $0) }
        self.init(size: size, values: v)
    }
    /// The same table has the same name on every phone, so a shared look finds it.
    public var id: String { "lut-" + SHA256.hash(data: data).prefix(6).map { String(format: "%02x", $0) }.joined() }

    /// Between the steps as the shader reads it.
    public func sample(_ c: SIMD3<Float>) -> SIMD3<Float> {
        let p = simd_clamp(c, .zero, .one) * Float(size - 1), lo = simd_min(p.rounded(.down), SIMD3(repeating: Float(size - 2))), f = p - lo
        let x = Int(lo.x), y = Int(lo.y), z = Int(lo.z)
        func at(_ i: Int, _ j: Int, _ k: Int) -> SIMD3<Float> {
            let v = values[((z + k) * size + y + j) * size + x + i]
            return SIMD3(Float(v.x), Float(v.y), Float(v.z))
        }
        func along(_ j: Int, _ k: Int) -> SIMD3<Float> { simd_mix(at(0, j, k), at(1, j, k), SIMD3(repeating: f.x)) }
        return simd_mix(simd_mix(along(0, 0), along(1, 0), SIMD3(repeating: f.y)), simd_mix(along(0, 1), along(1, 1), SIMD3(repeating: f.y)), SIMD3(repeating: f.z))
    }
}

/// A film's table, read when it is first wanted and then kept: about 0.3 MB each, twice.
public struct LUT: Sendable, Equatable {
    public let id: String
    let load: @Sendable () -> Cube?
    public init(id: String, load: @escaping @Sendable () -> Cube?) { self.id = id; self.load = load }
    public static func == (a: LUT, b: LUT) -> Bool { a.id == b.id }

    private struct Kept: @unchecked Sendable { var cube: Cube, texture: MTLTexture? = nil }        // the texture is never written after it is made
    private static let kept = Mutex<[String: Kept]>([:])

    public var cube: Cube? {
        if let k = Self.kept.withLock({ $0[id] }) { return k.cube }
        guard let made = load() else { return nil }
        Self.kept.withLock { if $0[id] == nil { $0[id] = Kept(cube: made) } }
        return made
    }
    func texture(_ gpu: GPU) -> MTLTexture? {
        guard let cube else { return nil }
        if let t = Self.kept.withLock({ $0[id] })?.texture { return t }
        guard let t = Self.texture(cube, gpu) else { return nil }
        let k = Kept(cube: cube, texture: t)
        Self.kept.withLock { $0[id] = k }
        return t
    }
    static func texture(_ cube: Cube, _ gpu: GPU) -> MTLTexture? {
        let n = cube.size, d = MTLTextureDescriptor()
        d.textureType = .type3D; d.pixelFormat = .rgba16Float; d.width = n; d.height = n; d.depth = n
        d.usage = .shaderRead; d.storageMode = .shared
        guard let t = gpu.device.makeTexture(descriptor: d) else { return nil }
        cube.values.withUnsafeBytes {
            t.replace(region: MTLRegionMake3D(0, 0, 0, n, n, n), mipmapLevel: 0, slice: 0, withBytes: $0.baseAddress!, bytesPerRow: n * 8, bytesPerImage: n * n * 8)
        }
        return t
    }
}

// MARK: Our own

/// Colour moves a film's curve and dyes cannot make, worked out here and kept as tables: no maker's LUT is in the app.
private enum Look {
    static func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float { let t = min(max((x - a) / (b - a), 0), 1); return t * t * (3 - 2 * t) }
    private static func decode(_ v: SIMD3<Float>) -> SIMD3<Float> {
        func one(_ x: Float) -> Float { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return SIMD3(one(v.x), one(v.y), one(v.z))
    }
    private static func encode(_ v: SIMD3<Float>) -> SIMD3<Float> {
        func one(_ x: Float) -> Float { let x = min(max(x, 0), 1); return x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055 }
        return SIMD3(one(v.x), one(v.y), one(v.z))
    }
    /// 0 far from a hue in degrees, 1 on it.
    private static func near(_ h: Float, _ at: Float, _ width: Float) -> Float {
        let d = abs((h - at + 540).truncatingRemainder(dividingBy: 360) - 180)
        return 1 - smooth(0, width, d)
    }
    /// A display colour as lightness, chroma and hue, changed, and back. `tint` is added to a and b.
    private static func moved(_ rgb: SIMD3<Float>, _ change: (_ l: inout Float, _ c: inout Float, _ h: inout Float, _ tint: inout SIMD2<Float>) -> Void) -> SIMD3<Float> {
        let lab = OKLab.lab(decode(rgb))
        var l = lab.x, c = hypot(lab.y, lab.z), h = atan2(lab.z, lab.y) * 180 / .pi, tint = SIMD2<Float>.zero
        if h < 0 { h += 360 }
        change(&l, &c, &h, &tint)
        let a = h * .pi / 180
        return encode(OKLab.p3(SIMD3(l, c * cos(a) + tint.x, c * sin(a) + tint.y)))
    }
    private static func contrast(_ l: Float, _ by: Float) -> Float { l + by * (l - 0.55) * l * (1 - l) * 4 }

    /// Teal in the dark, warm in the light, greens held back so skin leads.
    static func afterglow(_ v: SIMD3<Float>) -> SIMD3<Float> {
        moved(v) { l, c, h, tint in
            let dark = 1 - smooth(0.15, 0.62, l), light = smooth(0.5, 0.95, l)
            c *= 1.06 - 0.38 * near(h, 135, 70) - 0.12 * near(h, 320, 50)
            h += 14 * near(h, 245, 60) * -1 + 8 * near(h, 100, 45) * -1
            l = contrast(l, 0.16)
            tint = SIMD2(-0.026, -0.022) * dark * smooth(0, 0.12, l) + SIMD2(0.012, 0.030) * light * (1 - smooth(0.94, 1, l))
        }
    }
    /// Silver left in the print: hard, grey and metallic.
    static func silverBath(_ v: SIMD3<Float>) -> SIMD3<Float> {
        moved(v) { l, c, _, tint in c *= 0.42; l = contrast(l, 0.42); tint = SIMD2(-0.004, -0.006) * (1 - smooth(0.2, 0.8, l)) * smooth(0, 0.1, l) }
    }
    /// Daylight seen as night: dark, blue, only lamps stay warm.
    static func moonlit(_ v: SIMD3<Float>) -> SIMD3<Float> {
        moved(v) { l, c, h, tint in
            let lamp = near(h, 70, 45) * smooth(0.08, 0.16, c) * smooth(0.62, 0.85, l)
            c *= 0.45 + 0.5 * lamp
            l = l * (0.74 + 0.2 * lamp)
            tint = SIMD2(-0.010, -0.052) * (1 - lamp) * smooth(0, 0.25, l) * (1 - 0.35 * smooth(0.55, 0.9, l))
        }
    }
    /// Reds and skin keep their colour while everything else quietens.
    static func rosewood(_ v: SIMD3<Float>) -> SIMD3<Float> {
        moved(v) { l, c, h, tint in
            let warm = near(h, 32, 62)
            c *= 0.46 + 0.62 * warm
            h -= 7 * near(h, 60, 35)
            l = contrast(l, 0.12) * (1 - 0.05 * warm * smooth(0.05, 0.2, c))
            tint = SIMD2(0.010, 0.004) * (1 - smooth(0.3, 0.9, l)) * smooth(0, 0.15, l)
        }
    }
    /// The wrong bath on purpose: yellow-green lights over blue shadows.
    static func crossfade(_ v: SIMD3<Float>) -> SIMD3<Float> {
        func s(_ x: Float, _ k: Float) -> Float { x + k * (x - 0.5) * x * (1 - x) * 4 }
        let crossed = SIMD3(s(v.x, 0.40), s(v.y, 0.26), 0.10 + 0.78 * v.z)
        return moved(crossed) { _, c, _, _ in c *= 1.04 }
    }
    /// Matt paper: lifted blacks, a soft white and quiet, dusty colour.
    static func linen(_ v: SIMD3<Float>) -> SIMD3<Float> {
        moved(v) { l, c, h, tint in
            c *= 0.74 - 0.16 * near(h, 135, 60)
            h += 10 * near(h, 135, 60) * -1
            l = 0.17 + 0.79 * contrast(l, -0.05)
            tint = SIMD2(0.004, 0.012)
        }
    }
}

extension FilmStock {
    private init(_ name: String, grain: Double, _ character: String, _ f: @escaping @Sendable (SIMD3<Float>) -> SIMD3<Float>) {
        let id = name.lowercased().replacingOccurrences(of: " ", with: "-")
        self.init(id: id, name: name, contrast: 1, shoulder: 8, gains: .one, family: .lut, character: character, grain: grain, lut: LUT(id: id) { Cube(f) })
    }
    /// The app's own LUTs, each a film like the rest.
    public static let luts = [
        FilmStock("Afterglow", grain: 0.12, "Teal shadows, warm light, for people at dusk", Look.afterglow),
        FilmStock("Silver Bath", grain: 0.26, "Hard, grey and metallic, for grit", Look.silverBath),
        FilmStock("Moonlit", grain: 0.16, "Turns day into blue night", Look.moonlit),
        FilmStock("Rosewood", grain: 0.12, "Keeps reds and skin, quietens the rest", Look.rosewood),
        FilmStock("Crossfade", grain: 0.2, "Yellow-green lights over blue shadows", Look.crossfade),
        FilmStock("Linen", grain: 0.1, "Matt and dusty, like soft paper", Look.linen),
    ]
    /// A LUT its owner brought in.
    public static func own(id: String, name: String, load: @escaping @Sendable () -> Cube?) -> FilmStock {
        FilmStock(id: id, name: name, contrast: 1, shoulder: 8, gains: .one, family: .own, character: "Your own LUT", grain: 0, lut: LUT(id: id, load: load))
    }

    private static let brought = Mutex<(shown: [FilmStock], away: [FilmStock])>(([], []))
    /// The owner's LUTs: those in the list, and those taken off it, which their photos still need.
    public static func bring(_ shown: [FilmStock], away: [FilmStock] = []) { brought.withLock { $0 = (shown, away) } }
    public static var own: [FilmStock] { brought.withLock { $0.shown } }
    static func brought(_ id: String) -> FilmStock? { brought.withLock { b in b.shown.first { $0.id == id } ?? b.away.first { $0.id == id } } }
    /// Every film there is to choose.
    public static var every: [FilmStock] { all + luts + own }
}
