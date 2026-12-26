import Foundation
import simd

/// A Swift copy of Develop.metal's stage 6 S-curve, scene linear to display linear, for a shoulder white point `white`.
func displayCurve(white: Double) -> (Double) -> Double {
    let c = 1.5, a = pow(0.18, c), b = pow(white, c), k = 0.82 * a * b / (0.18 * b - a)
    return { x in let xc = pow(x, c); return min(max(xc / (xc + k) * ((b + k) / b), 0), 1) }
}

/// The sRGB encoding of a display-linear value, as the kernel writes it.
func srgbEncode(_ y: Double) -> Double { y <= 0.0031308 ? 12.92 * y : 1.055 * pow(y, 1 / 2.4) - 0.055 }

extension FilmStock {
    /// The film's latitude: the range of grey it prints with detail, in stops from mid grey, black limit to white limit.
    /// A Swift copy of Develop.metal's stages 4 (exposure by push, colour balance, contrast round the pushed pivot or the film model, mono)
    /// and 6 (the display S-curve), run over a wedge from −10 to +6 stops in 1/16 steps. The black limit is the first stop
    /// whose encoded print is at least 0.02, the white limit the last at most 0.98. Both are measured against the print's own
    /// black and white: the fade (and print tints) only lift black and lower white, the negative still holding the detail,
    /// and on a faded stock such as Snap 640 an absolute 0.02 or 0.98 is never reached.
    /// shortcut: not cached; 257 evaluations take microseconds. Cache per stock if it ever shows in a profile.
    public func latitude(strength: Double = 1, push: Double = 0, whites: Double = 0) -> ClosedRange<Double> {
        let s = min(max(strength, 0), 1), push = min(max(push, -2), 2), whites = min(max(whites, -1), 1)
        let gains = (1 - s) + self.gains * s
        let contrast = (1 + (self.contrast - 1) * s) * (1 + push * 0.08), pivot = 0.18 * pow(2, push)
        let curve = displayCurve(white: max(shoulder(at: s) * 0.18 * pow(2, -whites), 0.6))
        let luma = SIMD3(0.2290, 0.6917, 0.0793)
        // A modelled stock develops through its model instead of the gains and power curve, as the kernel does; off at strength 0.
        let film = s > 0 ? model.map { m in let t = m.table().map(Double.init); return (m, t, FilmModel.gamma(t)) } : nil   // once per call
        let table = s > 0 ? lut?.cube : nil
        func printed(_ stop: Double) -> Double {
            var rgb: SIMD3<Double>
            if let (m, table, gamma) = film {
                rgb = m.apply(SIMD3(repeating: 0.18 * pow(2, stop + push)), strength: s, table: table, gamma: gamma)
            } else {
                rgb = 0.18 * pow(2, stop + push) * gains
                rgb = SIMD3(pivot * pow(rgb.x / pivot, contrast), pivot * pow(rgb.y / pivot, contrast), pivot * pow(rgb.z / pivot, contrast))
            }
            rgb = simd_clamp(rgb, .zero, SIMD3(repeating: 65504))
            if let m = mono { rgb += ((rgb * luma).sum() * m - rgb) * s }
            let shown = SIMD3(curve(rgb.x), curve(rgb.y), curve(rgb.z))
            guard let table else { return srgbEncode((shown * luma).sum()) }
            let e = SIMD3<Float>(Float(srgbEncode(shown.x)), Float(srgbEncode(shown.y)), Float(srgbEncode(shown.z)))
            return (SIMD3<Double>(simd_mix(e, table.sample(e), SIMD3(repeating: Float(s)))) * luma).sum()
        }
        let wedge = (-160...96).map { Double($0) / 16 }
        let black = wedge.first { printed($0) >= 0.02 } ?? wedge.last!
        let white = wedge.last { printed($0) <= 0.98 } ?? wedge.first!
        return min(black, white)...max(black, white)
    }
}

extension Recipe {
    /// The recipe's film latitude in stops of the negative from mid grey: exposure moves it the other way.
    public var latitude: ClosedRange<Double> {
        let e = min(max(exposure, -8), 8)
        let r = FilmStock.stock(id: film.stockID).latitude(strength: film.strength, push: film.push, whites: whites)
        return (r.lowerBound - e)...(r.upperBound - e)
    }
}

extension MeterReading {
    /// The scene's range in stops from mid grey: the stops of the bins at the low and high percentiles holding `coverage`
    /// of the frame between them (1st to 99th at 0.98). Nil for an empty reading.
    public func span(coverage: Double = 0.98) -> ClosedRange<Double>? {
        let total = Double(bins.reduce(0, +))
        guard total > 0, total.isFinite else { return nil }
        let tail = total * (1 - min(max(coverage, 0), 1)) / 2
        var sum = 0.0, low: Int?, high = bins.count - 1
        for (i, b) in bins.enumerated() {
            sum += Double(b)
            if low == nil, sum > tail { low = i }
            if sum >= total - tail { high = i; break }
        }
        func stop(_ i: Int) -> Double { Self.lowestStop + Double(i) / Double(Self.binsPerStop) }
        let lo = low ?? high
        return stop(lo)...stop(max(high, lo))
    }
}
