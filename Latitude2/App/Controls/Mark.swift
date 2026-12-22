import SwiftUI

/// The app's own icons, one family: a line of one weight on a 24-unit grid, a solid part for what matters in it, and every arrow's head the index
/// triangle of a lens ring. Each is drawn from something a photographer has handled.
enum Mark: String, CaseIterable, Sendable {
    // Getting about
    case back, forward, close, check, plus, more, outside
    // Doing
    case undo, redo, reset, share, load, bin, select, copy, paste, compare, edit, recipe
    // Places
    case camera, menu, settings, slide, caption, photo
    // Shooting
    case film, negative, size, flipCamera, timer, bracket, peaking, grid, zebra, depth, duo, leftHand, lock, greyCard
    // Editing
    case light, colour, crop, area, heal, clone, curve, mixer, grade, turn, rotate, flip, drop, brush, subject, erase, clear, invert, eye
    // Settings
    case shutter, screen, haptics, reel, speech, iris, contact, about, star, postcard
    // The maker's other apps
    case book, balloon, pin, window

    /// The line, then the solid part. M, L, C and Z as in SVG; O circle (x y r); R rounded rectangle (x y w h r); P pill (x y length width
    /// angle, about its middle); A arc (x y r from to, in degrees).
    private var drawing: (line: String, solid: String) {
        let corners = "M3.5 8 L3.5 5.5 C3.5 4.4 4.4 3.5 5.5 3.5 L8 3.5 M16 3.5 L18.5 3.5 C19.6 3.5 20.5 4.4 20.5 5.5 L20.5 8 M20.5 16 L20.5 18.5 C20.5 19.6 19.6 20.5 18.5 20.5 L16 20.5 M8 20.5 L5.5 20.5 C4.4 20.5 3.5 19.6 3.5 18.5 L3.5 16"
        return switch self {
        case .back: ("M15 4.5 L7.5 12 L15 19.5", "")
        case .forward: ("M9 4.5 L16.5 12 L9 19.5", "")
        case .close: ("M5.2 5.2 L18.8 18.8 M18.8 5.2 L5.2 18.8", "")
        case .check: ("M4 12.8 L9.6 18.4 L20 6", "")
        case .plus: ("M12 4 L12 20 M4 12 L20 12", "")
        case .more: ("", "R2.8 9.6 4.8 4.8 1.4 R9.6 9.6 4.8 4.8 1.4 R16.4 9.6 4.8 4.8 1.4")     // three perforations
        case .outside: ("M5 19 L13.5 10.5", "M19.8 4.2 L17.6 13 L11 6.4 Z")

        case .undo: ("M8.5 8.5 L14.5 8.5 C18 8.5 20.5 11 20.5 14.2 C20.5 17.4 18 19.8 14.5 19.8 L8 19.8", "M2.8 8.5 L9.6 4 L9.6 13 Z")
        case .redo: ("M15.5 8.5 L9.5 8.5 C6 8.5 3.5 11 3.5 14.2 C3.5 17.4 6 19.8 9.5 19.8 L16 19.8", "M21.2 8.5 L14.4 4 L14.4 13 Z")
        case .reset: ("A12 13 8 -62 242", "M12 8.6 L7.8 1.8 L16.2 1.8 Z")                         // a ring turned back to its index
        case .share: ("M12 8 L12 15 M7.5 11 L4.5 11 L4.5 21 L19.5 21 L19.5 11 L16.5 11", "M12 1.8 L16.5 8.8 L7.5 8.8 Z")
        case .load: ("M12 2.5 L12 9 M7.5 11 L4.5 11 L4.5 21 L19.5 21 L19.5 11 L16.5 11", "M12 16.4 L16.5 9.4 L7.5 9.4 Z")
        case .bin: ("M3.8 6.8 L20.2 6.8 M9 6.8 L9 3.5 L15 3.5 L15 6.8 M5.8 6.8 L6.9 20.8 L17.1 20.8 L18.2 6.8", "R10.6 10 2.8 2.8 0.8 R10.6 14.8 2.8 2.8 0.8")
        case .select: ("R3.5 3.5 17 17 3.5 M7.8 12.4 L10.9 15.5 L16.4 8.8", "")
        case .copy: ("M16 4 L6 4 C4.9 4 4 4.9 4 6 L4 16", "R8.2 8.2 12.6 12.6 2.4")
        case .paste: ("R4 5 16 16.2 2.6 M12 11 L12 17 M9 14 L15 14", "R8 2.2 8 5 1.4")
        case .compare: ("R3 5 18 14 2.4 M12 1.8 L12 22.2", "M12 5 L18.6 5 C20 5 21 6 21 7.4 L21 16.6 C21 18 20 19 18.6 19 L12 19 Z")
        case .edit: ("R2.5 10 19 10.5 2.4 M7 20 L7 16.6 M12 20 L12 14.6 M17 20 L17 16.6", "M12 8.6 L7.8 2 L16.2 2 Z")          // a ring under its index
        case .recipe: ("R3.5 4 17 16 2.6 M13 9.4 L16.8 9.4 M7.4 15 L16.8 15", "O8.6 9.4 2")

        case .camera: ("M8 7 L9.6 4 L14.4 4 L16 7 L19 7 C20.4 7 21.5 8.1 21.5 9.5 L21.5 17.5 C21.5 18.9 20.4 20 19 20 L5 20 C3.6 20 2.5 18.9 2.5 17.5 L2.5 9.5 C2.5 8.1 3.6 7 5 7 Z O12 13.4 4.2", "O12 13.4 1.7")
        case .menu: ("R2.8 3.8 18.4 4.4 1.6 R2.8 15.8 18.4 4.4 1.6", "R5.4 9.4 13.2 5.2 1.6")       // the barrel's three rings
        case .settings: ("O12 12 9 M12 3 L12 5.6 M12 18.4 L12 21 M3 12 L5.6 12 M18.4 12 L21 12 M5.64 5.64 L7.5 7.5 M16.5 16.5 L18.36 18.36 M18.36 5.64 L16.5 7.5 M7.5 16.5 L5.64 18.36", "O12 12 3")   // a knurled dial from above
        case .slide: ("R3 3.5 18 17 2.8", "R7 7.8 10 8.4 1.2")                                     // a mounted slide
        case .caption: ("R3 3.5 18 11.5 2.4 M3.6 19.8 L13.5 19.8", "O19 19.8 1.9")                 // a print and what is written under it
        case .photo: ("R3 4 18 16 2.6 M3.6 16.6 L9 11.2 L13.4 15.6 L16 13 L20.4 17.2", "O15.6 8.6 1.8")

        case .film: ("R3.2 6 9.6 15 1.8 M12.8 9 L21 9 L21 18 L12.8 18", "R5.8 2.4 4.4 3.6 0.8 R5.8 10 4.4 7 0.8 R15 10.8 1.9 1.9 0.4 R18 10.8 1.9 1.9 0.4 R15 14.4 1.9 1.9 0.4 R18 14.4 1.9 1.9 0.4")
        case .negative: ("R2.5 3.5 19 17 1.8", "R5 5.6 2.2 2 0.5 R9 5.6 2.2 2 0.5 R12.8 5.6 2.2 2 0.5 R16.8 5.6 2.2 2 0.5 R5 16.4 2.2 2 0.5 R9 16.4 2.2 2 0.5 R12.8 16.4 2.2 2 0.5 R16.8 16.4 2.2 2 0.5 R5 9.4 14 5.2 0.8")
        case .size: ("R3 3 18 18 2.8 M12.6 11.4 L16.6 7.4 M13.4 7 L17 7 L17 10.6", "R6 11.6 6.4 6.4 1.2")     // the small frame inside the full one
        case .flipCamera: ("A12 12 8.6 195 318 A12 12 8.6 15 138", "O12 12 3 M21.4 9.6 L21 4 L15.7 8.7 Z M2.6 14.4 L3 20 L8.3 15.3 Z")
        case .timer: ("O12 13.6 7.8 M12 13.6 L15 10.6 M18.6 6.2 L20 4.8", "R9.4 1.8 5.2 3 1")
        case .bracket: ("R2.4 5.5 5 13 1.4 R9.2 5.5 5 13 1.4", "R16.2 4.55 6 14.9 1.8 M9.2 12 L14.2 12 L14.2 18 L9.2 18 Z")   // the same frame three times, darker to lighter
        case .peaking: ("O12 12 9 M3 12 L21 12 M9.2 4 L9.2 12 M14.8 12 L14.8 20", "O12 12 1.9")    // a rangefinder's split image, not yet in focus
        case .grid: ("R3 3 18 18 2.6 M9 3 L9 21 M15 3 L15 21 M3 9 L21 9 M3 15 L21 15", "O15 9 2.2")
        case .zebra: ("R3 4 18 16 2.6 M3.8 13.4 L12.6 4.4 M7.4 19.4 L20.4 6.6 M15 19.4 L20.4 14", "")
        case .depth: ("M8 6.8 L17.2 6.8 L17.2 16 M12 3 L21 3 L21 12", "R3 10.6 10.4 10.4 2")
        case .duo: ("R2.5 4 19 16 2.6 M12 4.4 L12 19.6", "R5 6.8 4.2 10.4 0.9")
        case .leftHand: ("R2.5 5 19 14 3.2", "O7.6 12 2.9")                                         // the shutter at the left thumb
        case .lock: ("M7.5 11 L7.5 8 C7.5 2.2 16.5 2.2 16.5 8 L16.5 11", "R4.5 10.4 15 10.8 2.6")
        case .greyCard: ("R3 5 18 14 2.4", "M12 5 L18.6 5 C20 5 21 6 21 7.4 L21 16.6 C21 18 20 19 18.6 19 L12 19 Z")

        case .light: ("O12 12 4.6 M12 2 L12 3.8 M12 20.2 L12 22 M2 12 L3.8 12 M20.2 12 L22 12 M4.93 4.93 L6.2 6.2 M17.8 17.8 L19.07 19.07 M19.07 4.93 L17.8 6.2 M6.2 17.8 L4.93 19.07", "A12 12 4.6 -90 90 Z")
        case .colour: ("O12 8.2 5.4 O8 15.2 5.4 O16 15.2 5.4", "O12 12.8 1.9")                       // three filters over one another
        case .crop: ("M6.8 2 L6.8 17.2 L22 17.2 M2 6.8 L17.2 6.8 L17.2 22", "R10 10 4 4 0.8")
        case .area: (corners, "O12 12 3.4")
        case .heal: ("P12 12 21 9.6 -45", "O12 12 1.3 O9.6 12 1.1 O14.4 12 1.1 O12 9.6 1.1 O12 14.4 1.1")
        case .clone: ("O8.8 8.8 5.8", "O15.6 15.6 5.4")
        case .curve: ("M3.5 3 L3.5 20.5 L21 20.5 M4 20 C12 19 11.5 5 20.5 4", "O11.6 12.2 2.3")
        case .mixer: ("M5.5 3 L5.5 21 M12 3 L12 21 M18.5 3 L18.5 21", "R2.8 13.2 5.4 4 1.2 R9.3 5.4 5.4 4 1.2 R15.8 10.4 5.4 4 1.2")
        case .grade: ("O12 12 9 M12 12 L15.4 8.6", "O16 8 2.5")
        case .turn: ("R3 3 9 14.5 1.8 M15.5 9.5 L19.2 9.5 C20.2 9.5 21 10.3 21 11.3 L21 19.2 C21 20.2 20.2 21 19.2 21 L8 21", "O7.5 10.2 1.6")
        case .rotate: ("R3 11 11 10 1.8 M20 17.5 C21.6 11 17.6 6.4 11.6 6.2", "M5.8 6 L12.4 1.9 L12.4 10.3 Z")
        case .flip: ("M12 2.5 L12 21.5 M9 6.4 L9 18 L2.8 18 Z", "M15 5 L15 19 L22 19 Z")
        case .drop: ("M12 2.8 C8.6 7.6 5.2 11.2 5.2 14.8 C5.2 18.6 8.2 21.2 12 21.2 C15.8 21.2 18.8 18.6 18.8 14.8 C18.8 11.2 15.4 7.6 12 2.8 Z", "O12 15 2.6")
        case .brush: ("P15.6 8.4 13.5 3.6 -45", "M8.8 12.2 L11.8 15.2 C12 19 7.6 21.4 2.8 21 C5.2 19 4.6 13 8.8 12.2 Z")
        case .subject: (corners + " M7.2 17.4 C7.6 13.4 16.4 13.4 16.8 17.4", "O12 9 2.7")
        case .erase: ("P12.6 9.8 17 9.4 -45 M8.6 7.2 L15.2 13.8 M11 21 L21 21", "")
        case .clear: (corners + " M9 9 L15 15 M15 9 L9 15", "")
        case .invert: ("O12 12 9", "A12 12 9 -90 90 Z")
        case .eye: ("M2.2 12 C6.4 4.6 17.6 4.6 21.8 12 C17.6 19.4 6.4 19.4 2.2 12 Z", "O12 12 3.1")

        case .shutter: ("O12 12 9.2", "O12 12 5.8")
        case .screen: ("R2.5 4 19 13 2.4 M8 21 L16 21", "O12 10.5 3")
        case .haptics: ("A12 12 6 -48 48 A12 12 6 132 228 A12 12 10 -42 42 A12 12 10 138 222", "O12 12 2.6")
        case .reel: ("O12 12 9.2", "O12 7 2.3 O16.33 14.5 2.3 O7.67 14.5 2.3 O12 12 1")
        case .speech: ("M6 3.5 L18 3.5 C19.9 3.5 21.5 5.1 21.5 7 L21.5 13.5 C21.5 15.4 19.9 17 18 17 L12.5 17 L7.5 21.5 L7.5 17 L6 17 C4.1 17 2.5 15.4 2.5 13.5 L2.5 7 C2.5 5.1 4.1 3.5 6 3.5 Z", "O8 10.2 1.3 O12 10.2 1.3 O16 10.2 1.3")
        case .iris: ("O12 12 9.2 M12 2.8 L14.4 10.6 M19.97 7.4 L14.4 13.4 M19.97 16.6 L12 14.8 M12 21.2 L9.6 13.4 M4.03 16.6 L9.6 10.6 M4.03 7.4 L12 9.2", "O12 12 1.5")      // the blades, closed
        case .contact: ("R3 3 7.6 7.6 1.6 R13.4 3 7.6 7.6 1.6 R3 13.4 7.6 7.6 1.6", "R12.4 12.4 9.6 9.6 2.2")
        case .about: ("M7 21 L7 4 L18.5 4 M7 12.4 L15 12.4", "O19 20 1.8")
        case .star: ("M12 2.8 L14.8 8.9 L21.4 9.7 L16.5 14.2 L17.8 20.8 L12 17.5 L6.2 20.8 L7.5 14.2 L2.6 9.7 L9.2 8.9 Z", "O12 12.4 1.9")
        case .postcard: ("R2.5 4.5 19 15 2.4 M6 11 L11 11 M6 15 L13.4 15", "R14.6 7.4 4 4.8 0.6")

        case .book: ("M12 6.2 C9 4.2 5.6 4 2.8 5 L2.8 19 C5.6 18 9 18.2 12 20.2 C15 18.2 18.4 18 21.2 19 L21.2 5 C18.4 4 15 4.2 12 6.2 Z M12 6.2 L12 20", "O17 10 1.6")
        case .balloon: ("O12 8.8 6.4 M12 17 C12 19.4 9.6 19.2 10.4 22", "M12 14.6 L14.2 18 L9.8 18 Z")
        case .pin: ("M12 21.6 C8 16.6 4.8 13.6 4.8 9.6 C4.8 5.4 8 2.4 12 2.4 C16 2.4 19.2 5.4 19.2 9.6 C19.2 13.6 16 16.6 12 21.6 Z", "O12 9.6 2.8")
        case .window: ("M4.8 21.2 L4.8 10 C4.8 0.4 19.2 0.4 19.2 10 L19.2 21.2 Z M12 3 L12 21 M4.8 12.4 L19.2 12.4", "O15.6 8.4 1.3")
        }
    }

    struct Paths { let line: Path, solid: Path }
    static let paths = Dictionary(uniqueKeysWithValues: allCases.map { ($0, Paths(line: path($0.drawing.line), solid: path($0.drawing.solid))) })

    static func path(_ s: String) -> Path {
        var p = Path()
        for m in s.matches(of: /([MLCZORPA])([^MLCZORPA]*)/) {
            let n = m.2.split(separator: " ").compactMap { Double($0) }
            func at(_ i: Int) -> CGPoint { CGPoint(x: n[i], y: n[i + 1]) }
            switch m.1 {
            case "M": p.move(to: at(0))
            case "L": p.addLine(to: at(0))
            case "C": p.addCurve(to: at(4), control1: at(0), control2: at(2))
            case "O": p.addEllipse(in: CGRect(x: n[0] - n[2], y: n[1] - n[2], width: 2 * n[2], height: 2 * n[2]))
            case "R": p.addRoundedRect(in: CGRect(x: n[0], y: n[1], width: n[2], height: n[3]), cornerSize: CGSize(width: n[4], height: n[4]))
            case "P": p.addPath(Path(roundedRect: CGRect(x: -n[2] / 2, y: -n[3] / 2, width: n[2], height: n[3]), cornerRadius: n[3] / 2)
                .applying(CGAffineTransform(translationX: n[0], y: n[1]).rotated(by: n[4] * .pi / 180)))
            case "A":
                let a = n[3] * .pi / 180
                p.move(to: CGPoint(x: n[0] + n[2] * cos(a), y: n[1] + n[2] * sin(a)))
                p.addArc(center: at(0), radius: n[2], startAngle: .degrees(n[3]), endAngle: .degrees(n[4]), clockwise: false)
            default: p.closeSubpath()
            }
        }
        return p
    }

    /// The whole mark as one outline, `side` points across.
    func outline(_ side: CGFloat) -> Path {
        let p = Self.paths[self]!, weight: CGFloat = side > 32 ? 1.5 : 1.9
        // One outline: laid over each other they would cut holes where they cross.
        return p.line.strokedPath(StrokeStyle(lineWidth: weight, lineCap: .round, lineJoin: .round)).union(p.solid).applying(CGAffineTransform(scaleX: side / 24, y: side / 24))
    }
}
