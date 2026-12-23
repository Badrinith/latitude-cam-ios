import LatitudeKit
import SwiftUI

/// A tool's icon that draws the tool's own value: the sun grows with Exposure, the thermometer fills with Temperature. On the app's
/// 24-unit grid, in its one thin line. `v` runs −1…1 for a tool with a middle, 0…1 for one that starts at nothing.
struct ToolGlyph: View, Equatable {
    enum Kind: String, CaseIterable {
        case strength, push, grain, grainSize, roughness, fade, halation, glow, leak, dust
        case exposure, contrast, brightness, highlights, shadows, whites, blacks, point
        case temperature, tint, vibrance, saturation, colours, band, grading, zone, mono
        case sharpen, texture, clarity, dehaze, noise, colourNoise, blur
        case straighten, shape, vertical, horizontal, distortion, vignette, vignetteSize, lens, fringe, border, date
    }
    let kind: Kind
    var v = 0.0
    /// The colours of a band, a zone or the grading's three.
    var tints: [Color] = []
    var place = 0                // which of the curve's five points
    var side: CGFloat = 25

    var body: some View {
        Canvas { ctx, size in
            ctx.scaleBy(x: size.width / 24, y: size.height / 24)
            draw(&ctx, v.isFinite ? min(1, max(-1, v)) : 0)
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }

    private func draw(_ c: inout GraphicsContext, _ v: Double) {
        let ink = GraphicsContext.Shading.foreground, card = "R3.4 5 17.2 14 2.4"
        func f(_ x: Double) -> String { String(format: "%.2f", x) }
        func line(_ s: String, _ o: Double = 1, _ w: Double = 1.5, _ colour: Color? = nil) {
            var d = c; d.opacity = min(1, max(0, o))
            d.stroke(Mark.path(s), with: colour.map { .color($0) } ?? ink, style: StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round))
        }
        func fill(_ s: String, _ o: Double = 1, _ colour: Color? = nil) {
            var d = c; d.opacity = min(1, max(0, o)); d.fill(Mark.path(s), with: colour.map { .color($0) } ?? ink)
        }
        func rays(_ inner: Double, _ outer: Double) -> String {
            (0..<8).map { i in let a = Double(i) * .pi / 4; return "M\(f(12 + inner * cos(a))) \(f(12 + inner * sin(a))) L\(f(12 + outer * cos(a))) \(f(12 + outer * sin(a)))" }.joined(separator: " ")
        }
        /// Specks spread evenly over a disc, each in its place whatever their number.
        func specks(_ n: Int, _ r: Double, coloured: Double = 0) {
            for i in 0..<n {
                let a = Double(i) * 2.4, q = 8.6 * (Double(i) + 0.5).squareRoot() / Double(n).squareRoot()
                fill("O\(f(12 + q * cos(a))) \(f(12 + q * sin(a))) \(f(r))", 1, coloured > 0 ? Color(hue: (Double(i) * 0.13).truncatingRemainder(dividingBy: 1), saturation: 0.75 * coloured, brightness: 1) : nil)
            }
        }
        /// A disc with one level of its height lit: which tones the tool moves.
        func level(_ y: Double) {
            line("O12 12 9")
            var d = c; d.clip(to: Mark.path("O12 12 7.6")); d.opacity = 0.6 + 0.4 * v
            d.fill(Path(CGRect(x: 3, y: y, width: 18, height: 4.6)), with: ink)
        }
        let drop = "M12 2.8 C8.6 7.6 5.2 11.2 5.2 14.8 C5.2 18.6 8.2 21.2 12 21.2 C15.8 21.2 18.8 18.6 18.8 14.8 C18.8 11.2 15.4 7.6 12 2.8 Z"
        let tint = tints.first ?? .white
        switch kind {
        case .strength: line("R6 5.4 12 15.2 2.4 M9.6 5.4 L9.6 3 L14.4 3 L14.4 5.4"); fill("R7.8 \(f(18.8 - 11.6 * v)) 8.4 \(f(max(0.01, 11.6 * v))) 0.8")
        case .push: line("M4 12 L20 12", 0.45); if v != 0 { let y = 12 - 8 * v, s = v > 0 ? 3.0 : -3; line("M12 12 L12 \(f(y)) M9 \(f(y + s)) L12 \(f(y)) L15 \(f(y + s))") } else { line("M12 8 L12 16") }
        case .grain: specks(5 + Int(v * 30), 0.9)
        case .grainSize: specks(9, 0.7 + v * 1.6)
        case .roughness: line("M3 12 " + (0..<9).map { "L\(5 + $0 * 2) \(f(12 + ($0 % 2 == 0 ? -1 : 1) * (1 + v * 6.5)))" }.joined(separator: " "))
        case .fade: line(card); fill("R5.2 6.8 13.6 10.4 1", 0.08 + 0.6 * v)
        case .halation: fill("O12 12 3.6"); line("O12 12 \(f(5 + 4 * v))", 0.45 + 0.55 * v, 1.4 + 2 * v, Color(hex: 0xFF5A3C))
        case .glow: line("O12 12 3 " + rays(5.4, 6.8 + 3.6 * v))
        case .leak: line(card); fill("M19.2 6.6 L19.2 17.4 L\(f(16.6 - 10 * v)) 6.6 Z", 0.45 + 0.5 * v, Color(hex: 0xFF8A3C))
        case .dust: line(card); line("M7 9 L8 9.6 M15 8 C17 9 17 11 15.6 12 M9.4 15.4 L10.1 14.7 M12.4 11.2 L12.9 11.6", 0.35 + 0.65 * v)
        case .exposure: line("O12 12 \(f(3.7 + 1.4 * v)) " + rays(7, 8.8 + 2 * v))
        case .contrast: line("O12 12 9"); fill("A12 12 7.4 -90 90 Z", 0.55 + 0.45 * v)
        case .brightness: line("O12 12 9"); fill("O12 12 \(f(4 + 3 * v))")
        case .highlights: level(7.2)
        case .shadows: level(12.6)
        case .whites: level(4)
        case .blacks: level(15.6)
        case .point: line("M5 19 L19 5", 0.35); let i = Double(place) / 4; fill("O\(f(5 + 14 * i)) \(f(19 - 14 * v)) 2.6")
        case .temperature:
            line("M14.6 13.6 L14.6 5.4 C14.6 2 9.4 2 9.4 5.4 L9.4 13.6 C6.6 15.4 6.8 21.4 12 21.4 C17.2 21.4 17.4 15.4 14.6 13.6 Z")
            line("M12 17 L12 \(f(12.4 - 5 * v))", 1, 2.6, v < -0.02 ? Color(hex: 0x6FA8FF) : v > 0.02 ? Color(hex: 0xFF9D45) : nil)
        case .tint: if v != 0 { fill(drop, abs(v), v < 0 ? Color(hex: 0x50C86E) : Color(hex: 0xF05AC8)) }; line(drop)
        case .vibrance: for (i, p) in ["O12 8.6 5.2", "O8.4 14.8 5.2", "O15.6 14.8 5.2"].enumerated() { fill(p, 0.18 + 0.6 * v, Color(hue: [0, 0.36, 0.63][i], saturation: 0.75, brightness: 1)); line(p) }
        case .saturation: line(drop); line("M7.4 \(f(15.2 - 4.6 * v)) L16.6 \(f(15.2 - 4.6 * v))", 1, 1.5, .accent)
        case .colours: for i in 0..<8 { let a = Double(i) * .pi / 4; fill("O\(f(12 + 7.6 * cos(a))) \(f(12 + 7.6 * sin(a))) 2.4", 1, i < tints.count ? tints[i] : nil) }
        case .band: fill("O12 12 8.4", 1, tint)
        case .grading: for (i, p) in ["O8 15 4.8", "O16 15 4.8", "O12 8 4.8"].enumerated() { if i < tints.count { fill(p, 0.9, tints[i]) }; line(p) }
        case .zone: fill("O12 12 8.4", 0.9, tint); line("O12 12 8.4")
        case .mono: fill("A12 12 9 90 270 Z", 0.8, Color(hue: 0.08, saturation: 0.75 * (1 - v), brightness: 0.95)); fill("A12 12 9 -90 90 Z", v); line("O12 12 9 M12 3 L12 21")
        case .sharpen: let y = f(5 - 1.4 * v); line("M12 \(y) L20 19 L4 19 Z"); fill("M12 \(y) L20 19 L12 19 Z", 0.2 + 0.8 * v)
        case .texture: line([6.0, 10, 14, 18].map { y in "M4 \(f(y)) Q8 \(f(y - 4 - 4 * v)) 12 \(f(y)) Q16 \(f(y + 4 + 4 * v)) 20 \(f(y))" }.joined(separator: " "), 0.65 + 0.35 * v)
        case .clarity: line("M12 3 L20.4 12 L12 21 L3.6 12 Z"); fill("M12 \(f(7.4 - 2 * v)) L\(f(16 + 2 * v)) 12 L12 \(f(16.6 + 2 * v)) L\(f(8 - 2 * v)) 12 Z", 0.5 + 0.5 * v)
        case .dehaze: line("M3 19 L9 8 L12.6 14 L15 11 L21 19 Z"); line("M3 9 L8 9 M13 6 L21 6", 0.5 - 0.5 * v)
        case .noise: specks(18, 1.1 * (1 - 0.8 * v)); line("O12 12 9.6", v)
        case .colourNoise: specks(16, 1.4 - 0.6 * v, coloured: max(0.02, 1 - v))
        case .blur:
            let r = 2.4 + 5 * v
            line("O12 12 9 " + (0..<6).map { i in let a = Double(i) * .pi / 3; return "\(i == 0 ? "M" : "L")\(f(12 + r * cos(a))) \(f(12 + r * sin(a)))" }.joined(separator: " ") + " Z")
        case .straighten: line("M2 12 L22 12", 0.45); var d = c; d.translateBy(x: 12, y: 12); d.rotate(by: .degrees(v * 45)); d.translateBy(x: -12, y: -12); d.stroke(Mark.path("R4 5.4 16 13.2 2"), with: ink, lineWidth: 1.5)
        case .shape: let w = 16 * min(1, max(0.3, v)), h = 16 / max(1, v); line("R\(f(12 - w / 2)) \(f(12 - h / 2)) \(f(w)) \(f(h)) 1.8")      // v: width over height
        case .vertical: let a = 3 * max(0, -v), b = 3 * max(0, v); line("M\(f(5 + a)) 5 L\(f(19 - a)) 5 L\(f(19 - b)) 19 L\(f(5 + b)) 19 Z"); line("M10 10.4 L12 8.4 L14 10.4 M10 13.6 L12 15.6 L14 13.6")
        case .horizontal: let a = 3 * max(0, v), b = 3 * max(0, -v); line("M5 \(f(5 + a)) L5 \(f(19 - a)) L19 \(f(19 - b)) L19 \(f(5 + b)) Z"); line("M10.4 10 L8.4 12 L10.4 14 M13.6 10 L15.6 12 L13.6 14")
        case .distortion: let k = 5 * v; line("M5 5 Q12 \(f(5 - k)) 19 5 Q\(f(19 + k)) 12 19 19 Q12 \(f(19 + k)) 5 19 Q\(f(5 - k)) 12 5 5 Z"); line("M12 5 L12 19 M5 12 L19 12", 0.5)
        case .vignette: line(card); fill("M4.4 9.6 L4.4 6 L9.4 6 Z M14.6 6 L19.6 6 L19.6 9.6 Z M4.4 14.4 L4.4 18 L9.4 18 Z M19.6 14.4 L19.6 18 L14.6 18 Z", 0.25 + 0.75 * abs(v))
        case .vignetteSize: line(card + " E12 12 \(f(3 + 4 * v)) \(f(2 + 3.2 * v))")
        case .lens: line("M8 3.6 Q3.8 12 8 20.4 L16 20.4 Q20.2 12 16 3.6 Z"); if v > 0.5 { line("M9 12.2 L11.2 14.4 L15 9.8") }
        case .fringe: line("O\(f(12 - 2.6 * (1 - v))) 12 6.4", 1, 1.5, Color(hex: 0xC06CFF)); line("O\(f(12 + 2.6 * (1 - v))) 12 6.4", 1, 1.5, Color(hex: 0x5FD08A))
        case .border: line("R3 4 18 16 1.8"); if v > 0 { line("R6.2 7.2 11.6 9.6 0.8") }; if v > 0.9 { line("M4.6 9 L4.6 9 M4.6 12 L4.6 12 M4.6 15 L4.6 15 M19.4 9 L19.4 9 M19.4 12 L19.4 12 M19.4 15 L19.4 15", 1, 1.6) }
        case .date: line(card); line("M12.6 15.6 L13.6 15.6 M16 15.6 L17.4 15.6", 0.35 + 0.65 * v, 2.4, Color(hex: 0xFF8A3C))
        }
    }
}
