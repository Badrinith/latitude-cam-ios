import CoreGraphics
import Foundation

/// How close the viewfinder was to the developed still: the mean CIE ΔE 2000 over a 32 × 24 thumbnail of each.
public enum MatchFigure {
    /// sRGB (0…1, encoded) to CIE L*a*b* under D65.
    public static func lab(sRGB c: SIMD3<Double>) -> SIMD3<Double> {
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let r = linear(c.x), g = linear(c.y), b = linear(c.z)
        let x = (0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047
        let y = 0.2126729 * r + 0.7151522 * g + 0.0721750 * b
        let z = (0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / 1.08883
        func f(_ t: Double) -> Double { t > 216.0 / 24389 ? cbrt(t) : (24389.0 / 27 * t + 16) / 116 }
        let fx = f(x), fy = f(y), fz = f(z)
        return SIMD3(116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))
    }

    /// CIEDE2000 (Sharma, Wu & Dalal 2005), with kL = kC = kH = 1.
    public static func deltaE2000(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double {
        func rad(_ d: Double) -> Double { d * .pi / 180 }
        func deg(_ r: Double) -> Double { r * 180 / .pi }
        let c1 = hypot(a.y, a.z), c2 = hypot(b.y, b.z), cBar = (c1 + c2) / 2
        let g = 0.5 * (1 - sqrt(pow(cBar, 7) / (pow(cBar, 7) + pow(25.0, 7))))
        let a1 = (1 + g) * a.y, a2 = (1 + g) * b.y
        let cp1 = hypot(a1, a.z), cp2 = hypot(a2, b.z)
        func hue(_ y: Double, _ x: Double) -> Double { (x == 0 && y == 0) ? 0 : (deg(atan2(y, x)) + 360).truncatingRemainder(dividingBy: 360) }
        let h1 = hue(a.z, a1), h2 = hue(b.z, a2)
        let dL = b.x - a.x, dC = cp2 - cp1
        var dh = 0.0
        if cp1 * cp2 != 0 {
            dh = h2 - h1
            if dh > 180 { dh -= 360 } else if dh < -180 { dh += 360 }
        }
        let dH = 2 * sqrt(cp1 * cp2) * sin(rad(dh / 2))
        let lBar = (a.x + b.x) / 2, cpBar = (cp1 + cp2) / 2
        var hBar = h1 + h2
        if cp1 * cp2 != 0 {
            if abs(h1 - h2) <= 180 { hBar /= 2 } else { hBar = (hBar + (h1 + h2 < 360 ? 360 : -360)) / 2 }
        }
        let t = 1 - 0.17 * cos(rad(hBar - 30)) + 0.24 * cos(rad(2 * hBar)) + 0.32 * cos(rad(3 * hBar + 6)) - 0.20 * cos(rad(4 * hBar - 63))
        let sl = 1 + 0.015 * pow(lBar - 50, 2) / sqrt(20 + pow(lBar - 50, 2))
        let sc = 1 + 0.045 * cpBar, sh = 1 + 0.015 * cpBar * t
        let rc = 2 * sqrt(pow(cpBar, 7) / (pow(cpBar, 7) + pow(25.0, 7)))
        let rt = -sin(rad(60 * exp(-pow((hBar - 275) / 25, 2)))) * rc
        let l = dL / sl, c = dC / sc, h = dH / sh
        return sqrt(l * l + c * c + h * h + rt * c * h)
    }

    /// Both pictures drawn into 32 × 24 sRGB and compared pixel by pixel; nil when their shapes differ by more than 2 %.
    public static func figure(live: CGImage, still: CGImage) -> Double? {
        let la = Double(live.width) / Double(live.height), sa = Double(still.width) / Double(still.height)
        guard la.isFinite, sa.isFinite, la > 0, sa > 0, abs(la / sa - 1) <= 0.02,
              let a = pixels(live), let b = pixels(still) else { return nil }
        var sum = 0.0
        for i in 0..<(width * height) {
            func lab(_ p: [UInt8]) -> SIMD3<Double> { MatchFigure.lab(sRGB: SIMD3(Double(p[i * 4]), Double(p[i * 4 + 1]), Double(p[i * 4 + 2])) / 255) }
            sum += deltaE2000(lab(a), lab(b))
        }
        return sum / Double(width * height)
    }

    private static let width = 32, height = 24

    private static func pixels(_ image: CGImage) -> [UInt8]? {
        var data = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = data.withUnsafeMutableBytes { raw -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? data : nil
    }
}
