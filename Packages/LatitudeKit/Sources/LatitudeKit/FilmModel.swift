import Foundation
import simd

/// A film stock modelled on a real film: one characteristic curve per dye layer from the published data sheet, a 3x3
/// sensitivity matrix `S` and a 3x3 dye matrix `C` (both row-major, rows summing to 1). Stored data; `FilmModels.json` ships it.
public struct FilmModel: Codable, Equatable, Sendable {
    public struct Curves: Codable, Equatable, Sendable {
        /// Each curve is `[logH, density above base]` points, logH 0 being the exposure that gives mid grey.
        public var r: [[Double]], g: [[Double]], b: [[Double]]
        public init(r: [[Double]], g: [[Double]], b: [[Double]]) { self.r = r; self.g = g; self.b = b }
        var all: [[[Double]]] { [r, g, b] }
    }

    public var stockID: String
    public var realName: String
    /// Set by the owner by hand, after their own name check; the tool never sets it.
    public var cleared: Bool
    /// The publication the curves were read from: title, number and date.
    public var dataSheet: String
    public var curves: Curves
    public var sensitivity: [Double]
    public var dye: [Double]
    public var meanDeltaE: Double
    public var worstDeltaE: Double
    public var shots: Int
    /// "YYYY-MM-DD"
    public var fitted: String
    public var passed: Bool

    public init(stockID: String, realName: String, cleared: Bool, dataSheet: String, curves: Curves, sensitivity: [Double], dye: [Double],
                meanDeltaE: Double, worstDeltaE: Double, shots: Int, passed: Bool, fitted: String) {
        self.stockID = stockID; self.realName = realName; self.cleared = cleared; self.dataSheet = dataSheet
        self.curves = curves; self.sensitivity = sensitivity; self.dye = dye
        self.meanDeltaE = meanDeltaE; self.worstDeltaE = worstDeltaE; self.shots = shots; self.passed = passed; self.fitted = fitted
    }

    public static let tableSize = 256, tableMin = -3.0, tableMax = 2.0

    /// 3x256 densities (R then G then B) over L in [-3, 2], linearly interpolated and clamped at the curve ends.
    /// The curves are stored relative, so L = 0 is already mid grey.
    public func table() -> [Float] {
        var out: [Float] = []
        out.reserveCapacity(3 * Self.tableSize)
        for pts in curves.all {
            for k in 0..<Self.tableSize {
                let l = Self.tableMin + (Self.tableMax - Self.tableMin) * Double(k) / Double(Self.tableSize - 1)
                out.append(Float(Self.interpolate(pts, at: l)))
            }
        }
        return out
    }

    static func interpolate(_ pts: [[Double]], at l: Double) -> Double {
        guard let first = pts.first, let last = pts.last else { return 0 }
        if l <= first[0] { return first[1] }
        if l >= last[0] { return last[1] }
        let i = pts.firstIndex { $0[0] >= l }!
        let (a, b) = (pts[i - 1], pts[i])
        return a[1] + (b[1] - a[1]) * (l - a[0]) / (b[0] - a[0])
    }

    /// Layer `ch`'s density at log exposure `l`, read off a `table()` with linear interpolation, clamped at the ends.
    static func density(_ t: [Double], _ ch: Int, _ l: Double) -> Double {
        let x = min(max((l - tableMin) / (tableMax - tableMin), 0), 1) * Double(tableSize - 1)
        let i = min(Int(x), tableSize - 2), f = x - Double(i)
        return t[ch * tableSize + i] * (1 - f) + t[ch * tableSize + i + 1] * f
    }

    /// γ: the green curve's slope at mid grey (L = 0), a central difference over ±0.1 in L on a `table()`.
    static func gamma(_ t: [Double]) -> Double { (density(t, 1, 0.1) - density(t, 1, -0.1)) / 0.2 }

    /// The CPU reference of the develop kernel's film model, on linear P3 `rgb`. `strength` blends linearly. Negative light is
    /// floored at 0 first, for the exposure and the blend alike, as the kernel's `scene` is.
    public func apply(_ rgb: SIMD3<Double>, strength: Double) -> SIMD3<Double> {
        let t = table().map(Double.init)
        return apply(rgb, strength: strength, table: t, gamma: Self.gamma(t))
    }

    /// As above, with `table()` and its γ already built, so a caller evaluating many colours builds them once.
    /// The print is a positive: negative density rises with exposure, so out = 0.18 · 10^(+(D' − G) / γ), contrast 1 at mid grey.
    func apply(_ rgb: SIMD3<Double>, strength: Double, table t: [Double], gamma: Double) -> SIMD3<Double> {
        let rgb = simd_max(rgb, .zero)
        func density(_ ch: Int, _ l: Double) -> Double { Self.density(t, ch, l) }
        func mul(_ m: [Double], _ v: SIMD3<Double>) -> SIMD3<Double> {
            SIMD3(m[0] * v.x + m[1] * v.y + m[2] * v.z, m[3] * v.x + m[4] * v.y + m[5] * v.z, m[6] * v.x + m[7] * v.y + m[8] * v.z)
        }
        let e = mul(sensitivity, rgb)
        let l = SIMD3((0..<3).map { log10(max(e[$0], 1e-6) / 0.18) })
        let d = mul(dye, SIMD3(density(0, l.x), density(1, l.y), density(2, l.z)))
        let g = mul(dye, SIMD3(density(0, 0), density(1, 0), density(2, 0)))
        let out = SIMD3((0..<3).map { 0.18 * pow(10, (d[$0] - g[$0]) / gamma) })
        return rgb + (out - rgb) * strength
    }
}

public enum FilmModels {
    /// The passed, valid models in `FilmModels.json`, loaded once. A missing or unreadable file reads as none.
    public static let shipped: [FilmModel] = {
        guard let url = Bundle.module.url(forResource: "FilmModels", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return load(data)
    }()

    /// Valid models in a JSON array. Each element is decoded on its own, so one bad entry never drops the rest.
    static func load(_ data: Data) -> [FilmModel] {
        guard let items = (try? JSONSerialization.jsonObject(with: data)) as? [Any] else { return [] }
        return items.compactMap { item in
            guard JSONSerialization.isValidJSONObject(item), let d = try? JSONSerialization.data(withJSONObject: item) else { return nil }
            return try? JSONDecoder().decode(FilmModel.self, from: d)
        }.filter(isValid)
    }

    /// Usable: passed, a known stock, every number finite, nine entries in each matrix, curves of 4 or more
    /// `[logH, D]` points with logH strictly increasing, and γ ≥ 0.1: density rising with exposure at mid grey, a negative.
    public static func isValid(_ m: FilmModel) -> Bool {
        let curvesOK = m.curves.all.allSatisfy { pts in
            pts.count >= 4 && pts.allSatisfy { $0.count == 2 && $0.allSatisfy(\.isFinite) }
                && zip(pts, pts.dropFirst()).allSatisfy { $0[0] < $1[0] }
        }
        return m.passed && FilmStock.base.contains { $0.id == m.stockID } && curvesOK
            && m.sensitivity.count == 9 && m.dye.count == 9 && (m.sensitivity + m.dye).allSatisfy(\.isFinite)
            && m.meanDeltaE.isFinite && m.worstDeltaE.isFinite
            && FilmModel.gamma(m.table().map(Double.init)) >= 0.1
    }
}
