import os
import SwiftUI

/// The app's own icons, one family: one thin line on a 24-unit grid, round ends, the plainest drawing of each thing. Solid only where the
/// solid is the meaning (Compare, Invert, the grey card).
enum Mark: String, CaseIterable, Sendable {
    // Getting about
    case back, forward, close, check, plus, more, outside
    // Doing
    case undo, redo, reset, share, load, bin, select, copy, paste, compare, edit, recipe
    // Places
    case camera, menu, settings, slide, caption, photo
    // Shooting
    case film, negative, size, flipCamera, flash, timer, bracket, peaking, grid, zebra, depth, duo, lock, greyCard, video, frames, clapper
    case speed, grains, warmth, format, histogram, print, flower, sheet
    // Editing
    case light, colour, crop, area, heal, clone, curve, mixer, grade, turn, rotate, flip, drop, brush, subject, erase, clear, invert, eye
    case detail, gradient, oval, auto, picker, level, find
    // Clips
    case play, pause, pace, trim, cutStart, cutEnd, sound, fadeIn, fadeOut
    // Settings
    case shutter, button, screen, haptics, reel, speech, iris, contact, about, star, postcard
    // The maker's other apps
    case book, balloon, pin, window

    /// The line, then the solid part. M, L, C and Z as in SVG; O circle (x y r); R rounded rectangle (x y w h r); P pill (x y length width
    /// angle, about its middle); A arc (x y r from to, in degrees); Q as in SVG; E ellipse (x y rx ry).
    private var drawing: (line: String, solid: String) {
        let corners = "M3.5 8 L3.5 5.5 C3.5 4.4 4.4 3.5 5.5 3.5 L8 3.5 M16 3.5 L18.5 3.5 C19.6 3.5 20.5 4.4 20.5 5.5 L20.5 8 M20.5 16 L20.5 18.5 C20.5 19.6 19.6 20.5 18.5 20.5 L16 20.5 M8 20.5 L5.5 20.5 C4.4 20.5 3.5 19.6 3.5 18.5 L3.5 16"
        return switch self {
        case .back: ("M15 4.5 L7.5 12 L15 19.5", "")
        case .forward: ("M9 4.5 L16.5 12 L9 19.5", "")
        case .close: ("M5.2 5.2 L18.8 18.8 M18.8 5.2 L5.2 18.8", "")
        case .check: ("M4 12.8 L9.6 18.4 L20 6", "")
        case .plus: ("M12 4 L12 20 M4 12 L20 12", "")
        case .more: ("", "O5.2 12 1.7 O12 12 1.7 O18.8 12 1.7")
        case .outside: ("M5 19 L19 5 M8 5 L19 5 L19 16", "")

        case .undo: ("M8.6 4.4 L4 9 L8.6 13.6 M4 9 L14.2 9 C17.6 9 20 11.4 20 14.4 C20 17.4 17.6 19.8 14.2 19.8 L9.5 19.8", "")
        case .redo: ("M15.4 4.4 L20 9 L15.4 13.6 M20 9 L9.8 9 C6.4 9 4 11.4 4 14.4 C4 17.4 6.4 19.8 9.8 19.8 L14.5 19.8", "")
        case .reset: ("A12.4 12.6 7.8 -138 160 M3.8 4.4 L3.8 9.8 L9.2 9.8 M3.8 9.8 L6.6 7.4", "")
        case .share: ("M12 15 L12 3.2 M7.6 7.4 L12 3 L16.4 7.4 M8 10.4 L5.2 10.4 L5.2 20.8 L18.8 20.8 L18.8 10.4 L16 10.4", "")
        case .load: ("M12 3 L12 15 M7.6 10.8 L12 15.2 L16.4 10.8 M4 15.6 L4 20.6 L20 20.6 L20 15.6", "")
        case .bin: ("M4 6.4 L20 6.4 M9 6.4 L9 3.4 L15 3.4 L15 6.4 M6 6.4 L7 20.6 L17 20.6 L18 6.4 M10.2 10.4 L10.2 16.6 M13.8 10.4 L13.8 16.6", "")
        case .select: ("O12 12 9 M7.9 12.3 L10.8 15.2 L16.2 9.2", "")
        case .copy: ("R8.4 8.4 12.2 12.2 2.6 M5.4 15.4 C4.3 15.4 3.4 14.5 3.4 13.4 L3.4 6 C3.4 4.6 4.6 3.4 6 3.4 L13.4 3.4 C14.5 3.4 15.4 4.3 15.4 5.4", "")
        case .paste: ("M9 5 L7.2 5 C6 5 5 6 5 7.2 L5 18.8 C5 20 6 21 7.2 21 L16.8 21 C18 21 19 20 19 18.8 L19 7.2 C19 6 18 5 16.8 5 L15 5 R9 3 6 4 1.2", "")
        case .compare: ("R3 5 18 14 2.4 M12 1.8 L12 22.2", "M12 5 L18.6 5 C20 5 21 6 21 7.4 L21 16.6 C21 18 20 19 18.6 19 L12 19 Z")
        case .edit: ("M3.5 7.5 L10.8 7.5 M16.6 7.5 L20.5 7.5 O13.7 7.5 2.9 M3.5 16.5 L7.4 16.5 M13.2 16.5 L20.5 16.5 O10.3 16.5 2.9", "")
        case .recipe: ("R4 3 16 18 2.6 M8 8 L16 8 M8 12 L16 12 M8 16 L12.4 16", "")

        case .camera: ("M8 7 L9.6 4 L14.4 4 L16 7 L19 7 C20.4 7 21.5 8.1 21.5 9.5 L21.5 17.5 C21.5 18.9 20.4 20 19 20 L5 20 C3.6 20 2.5 18.9 2.5 17.5 L2.5 9.5 C2.5 8.1 3.6 7 5 7 Z O12 13.4 3.9", "")
        case .menu: ("M4 7 L20 7 M4 12.2 L20 12.2 M4 17.4 L13 17.4", "")
        case .settings: ("M21.19 10.55 L21.19 13.45 L18.76 13.81 L18.06 15.50 L19.52 17.47 L17.47 19.52 L15.50 18.06 L13.81 18.76 L13.45 21.19 L10.55 21.19 L10.19 18.76 L8.50 18.06 L6.53 19.52 L4.48 17.47 L5.94 15.50 L5.24 13.81 L2.81 13.45 L2.81 10.55 L5.24 10.19 L5.94 8.50 L4.48 6.53 L6.53 4.48 L8.50 5.94 L10.19 5.24 L10.55 2.81 L13.45 2.81 L13.81 5.24 L15.50 5.94 L17.47 4.48 L19.52 6.53 L18.06 8.50 L18.76 10.19 Z O12 12 2.9", "")
        case .slide: ("R3 8 18 12.5 2.6 M6.5 4 L17.5 4", "")
        case .caption: ("O12 12 9 M12 11.2 L12 16.6", "O12 7.6 1.25")
        case .photo: ("R3 4 18 16 2.6 M3.6 16.6 L9 11.2 L13.4 15.6 L16 13 L20.4 17.2 O15.6 8.6 1.3", "")

        case .film: ("R3.4 6.6 10 14 2 M6.2 6.6 L6.2 3.4 L10.6 3.4 L10.6 6.6 M13.4 10 L20.6 10 L20.6 17 L13.4 17", "")
        case .negative: ("R3 4.5 18 15 2.2 M7.4 4.5 L7.4 19.5 M16.6 4.5 L16.6 19.5 M3 9.5 L7.4 9.5 M3 14.5 L7.4 14.5 M16.6 9.5 L21 9.5 M16.6 14.5 L21 14.5", "")
        case .size: ("M9.6 4 L4 4 L4 9.6 M14.4 20 L20 20 L20 14.4 M4.4 4.4 L10 10 M19.6 19.6 L14 14", "")
        case .flipCamera: ("A12 12 8 192 322 A12 12 8 12 142 M19 3 L18.9 7.4 L14.5 7.3 M5 21 L5.1 16.6 L9.5 16.7", "")
        case .flash: ("M13.6 2.4 L4.8 13.6 L11 13.6 L10.2 21.6 L19.2 10.2 L12.8 10.2 Z", "")
        case .timer: ("O12 13.4 7.8 M12 13.4 L12 9 M9.4 2.6 L14.6 2.6", "")
        case .bracket: ("R8.4 4 12.6 12.6 2.4 M4.4 7.4 L4.4 17.4 C4.4 18.9 5.6 20.1 7.1 20.1 L17 20.1", "")
        case .peaking: ("M3 19 L8.8 7.4 L12.6 14.6 L15 11 L21 19 Z", "")
        case .grid: ("R3 3 18 18 2.6 M9 3 L9 21 M15 3 L15 21 M3 9 L21 9 M3 15 L21 15", "")
        case .zebra: ("R3 4 18 16 2.6 M3.8 13.4 L12.6 4.4 M7.4 19.4 L20.4 6.6 M15 19.4 L20.4 14", "")
        case .depth: ("M12 3.6 L20.6 8.2 L12 12.8 L3.4 8.2 Z M3.8 12.4 L12 16.8 L20.2 12.4 M3.8 16.4 L12 20.8 L20.2 16.4", "")
        case .duo: ("R2.5 4.5 19 15 2.6 M12 4.5 L12 19.5", "")
        case .video: ("R2.5 6.5 13 11 2.6 M15.5 10.6 L21.5 7.4 L21.5 16.6 L15.5 13.4", "")
        case .frames: ("R8.6 5.5 12.6 13 2.4 M5.7 7.6 L5.7 16.4 M2.8 9.6 L2.8 14.4", "")
        case .clapper: ("R3.5 9.8 17 10.8 2 M3.5 9.8 L3.5 7.2 L19.6 3.2 L20.4 6 L5.2 9.8 M8.2 6.1 L10.4 8.5 M13.4 4.8 L15.6 7.2", "")
        case .lock: ("R4.8 10.6 14.4 10.4 2.6 M7.8 10.6 L7.8 8 C7.8 2.4 16.2 2.4 16.2 8 L16.2 10.6", "")
        case .greyCard: ("R3 5 18 14 2.4", "M12 5 L18.6 5 C20 5 21 6 21 7.4 L21 16.6 C21 18 20 19 18.6 19 L12 19 Z")

        case .speed: ("O12 12 9", "A12 12 8.6 -90 130 L12 12 Z")
        case .grains: ("", "O5 8 1.25 O10 4.6 1.25 O16 5.4 1.25 O20 10 1.25 O13 10.4 1.25 O7.4 13.4 1.25 O18 15.4 1.25 O12.4 16.2 1.25 O6.2 18.6 1.25 O14.6 20 1.25")
        case .warmth: ("A12 17 4.4 -54 234 L9.4 5.4 C9.4 1.9 14.6 1.9 14.6 5.4 L14.6 13.44 M12 14.8 L12 9", "O12 17 1.9")
        case .format: ("M5 3.4 L14 3.4 L19 8.4 L19 20.6 L5 20.6 Z M14 3.4 L14 8.4 L19 8.4", "")
        case .histogram: ("M3.5 20.5 L20.5 20.5 M5 17.2 L5 14.5 M8 17.2 L8 11.5 M11 17.2 L11 6.5 M14 17.2 L14 4 M17 17.2 L17 10.5 M19.8 17.2 L19.8 15", "")
        case .print: ("M4 6.5 L10 6.5 M14.5 6.5 L20 6.5 M4 12 L7.5 12 M12 12 L20 12 M4 17.5 L12 17.5 M16.5 17.5 L20 17.5", "")
        case .flower: ("O12 12.4 2.3 O12 6.8 3.3 O17.33 10.67 3.3 O15.29 16.93 3.3 O8.71 16.93 3.3 O6.67 10.67 3.3", "")
        case .sheet: ("R3.5 5 17 4.6 0.8 R3.5 14.4 17 4.6 0.8 M8 5 L8 9.6 M12 5 L12 9.6 M16 5 L16 9.6 M8 14.4 L8 19 M12 14.4 L12 19 M16 14.4 L16 19", "")

        case .light: ("O12 12 4.2 M12 2.2 L12 4.2 M12 19.8 L12 21.8 M2.2 12 L4.2 12 M19.8 12 L21.8 12 M5.07 5.07 L6.5 6.5 M17.5 17.5 L18.93 18.93 M18.93 5.07 L17.5 6.5 M6.5 17.5 L5.07 18.93", "")
        case .colour: ("O12 8.4 5.4 O8 15.2 5.4 O16 15.2 5.4", "")
        case .crop: ("M6.8 2 L6.8 17.2 L22 17.2 M2 6.8 L17.2 6.8 L17.2 22", "")
        case .area: (corners + " O12 12 3.4", "")
        case .heal: ("P12 12 21 9.4 -45", "O12 12 1.1 O9.7 9.9 0.9 O14.3 14.1 0.9")
        case .clone: ("O9 9 5.8 O15 15 5.8", "")
        case .curve: ("R3.4 3.4 17.2 17.2 2.6 M7 17 C13.4 16.4 10.6 7.6 17 7", "")
        case .mixer: ("M5.6 3.4 L5.6 11.6 M5.6 16.8 L5.6 20.6 O5.6 14.2 2.6 M12 3.4 L12 4.8 M12 10 L12 20.6 O12 7.4 2.6 M18.4 3.4 L18.4 9 M18.4 14.2 L18.4 20.6 O18.4 11.6 2.6", "")
        case .grade: ("O12 12 9 O14.9 9.1 2.3", "")
        case .turn: ("R3 3 9 14.5 1.8 M15.5 9.5 L19.2 9.5 C20.2 9.5 21 10.3 21 11.3 L21 19.2 C21 20.2 20.2 21 19.2 21 L8 21", "")
        case .rotate: ("R3.4 10.8 11 10 2 M20.6 16 C21.4 10.2 17.4 6.2 11.6 6.2 M14.6 3.2 L11.4 6.2 L14.6 9.2", "")
        case .flip: ("M12 2.8 L12 21.2 M8.6 7 L8.6 17 L2.8 17 Z M15.4 7 L15.4 17 L21.2 17 Z", "")
        case .drop: ("M12 2.8 C8.6 7.6 5.2 11.2 5.2 14.8 C5.2 18.6 8.2 21.2 12 21.2 C15.8 21.2 18.8 18.6 18.8 14.8 C18.8 11.2 15.4 7.6 12 2.8 Z", "")
        case .brush: ("M3.6 20.4 L4.8 15.4 L15.8 4.4 C16.9 3.3 18.6 3.3 19.6 4.4 C20.7 5.4 20.7 7.1 19.6 8.2 L8.6 19.2 Z M13.6 6.6 L17.4 10.4", "")
        case .subject: ("O12 7.8 4.2 M4 20.6 C4.6 12.6 19.4 12.6 20 20.6", "")
        case .erase: ("P12.6 9.8 17 9.4 -45 M8.6 7.2 L15.2 13.8 M11 21 L21 21", "")
        case .clear: (corners + " M9 9 L15 15 M15 9 L9 15", "")
        case .invert: ("O12 12 9", "A12 12 9 -90 90 Z")
        case .eye: ("M2.2 12 C6.4 4.6 17.6 4.6 21.8 12 C17.6 19.4 6.4 19.4 2.2 12 Z O12 12 3", "")

        case .detail: ("M12 3 L20.6 12 L12 21 L3.4 12 Z M3.4 12 L20.6 12 M12 3 L12 21", "")
        case .gradient: ("R3 4 18 16 2.6 M5.6 8 L18.4 8 M7 12 L17 12 M9 16 L15 16", "")
        case .oval: ("E12 12 9 6.6", "O12 12 1.5")
        case .auto: ("O12 12 9 M8.4 16 L12 7.4 L15.6 16 M9.7 13.2 L14.3 13.2", "")
        case .picker: ("M3.6 20.4 L4.6 16.8 L12.6 8.8 L15.2 11.4 L7.2 19.4 Z M10.8 7 L17 13.2 M13.6 7.8 L16.4 5 C18.2 3.2 20.8 5.8 19 7.6 L16.2 10.4", "")
        case .level: ("M3 12 L7.4 12 M16.6 12 L21 12 A12 12 9 200 340 A12 12 9 20 160", "O12 12 2")
        case .find: ("O10.4 10.4 6.8 M15.4 15.4 L20.8 20.8", "O8.6 9 1.1 O12 11.8 1.1")

        case .play: ("M6.5 3.8 L19.5 12 L6.5 20.2 Z", "")
        case .pause: ("M8 4 L8 20 M16 4 L16 20", "")
        case .pace: ("A12 14.5 9 -205 25 M12 14.5 L16.6 8.6", "")
        case .trim: ("M8 4 L4.5 4 L4.5 20 L8 20 M16 4 L19.5 4 L19.5 20 L16 20 M12 7.5 L12 16.5", "")
        case .cutStart: ("M8.5 4 L4 4 L4 20 L8.5 20 M20 12 L9 12 M13 8 L9 12 L13 16", "")
        case .cutEnd: ("M15.5 4 L20 4 L20 20 L15.5 20 M4 12 L15 12 M11 8 L15 12 L11 16", "")
        case .sound: ("M3 9.2 L6.6 9.2 L11.6 4.8 L11.6 19.2 L6.6 14.8 L3 14.8 Z A11.6 12 4 -42 42 A11.6 12 8.6 -42 42", "")
        case .fadeIn: ("M3.5 19 L20.5 19 L20.5 5 Z", "")
        case .fadeOut: ("M3.5 5 L3.5 19 L20.5 19 Z", "")

        case .shutter: ("O12 12 9 O12 12 5.6", "")
        case .button: ("R5 2.8 12.4 18.4 2.8", "R18.7 11.4 1.6 6 0.8")
        case .screen: ("R2.5 4 19 13 2.4 M8 20.6 L16 20.6", "")
        case .haptics: ("R7.6 3.4 8.8 17.2 2.2 M4 9 L4 15 M20 9 L20 15 M1.8 10.8 L1.8 13.2 M22.2 10.8 L22.2 13.2", "")
        case .reel: ("O12 12 9 O12 7.4 1.6 O16 14.3 1.6 O8 14.3 1.6", "")
        case .speech: ("M6 3.5 L18 3.5 C19.9 3.5 21.5 5.1 21.5 7 L21.5 13.5 C21.5 15.4 19.9 17 18 17 L12.5 17 L7.5 21.5 L7.5 17 L6 17 C4.1 17 2.5 15.4 2.5 13.5 L2.5 7 C2.5 5.1 4.1 3.5 6 3.5 Z", "")
        case .iris: ("O12 12 9 M12 3 L14.4 10.6 M19.8 7.5 L14.4 13.4 M19.8 16.5 L12 14.8 M12 21 L9.6 13.4 M4.2 16.5 L9.6 10.6 M4.2 7.5 L12 9.2", "")
        case .contact: ("R3 3 7.4 7.4 1.8 R13.6 3 7.4 7.4 1.8 R3 13.6 7.4 7.4 1.8 R13.6 13.6 7.4 7.4 1.8", "")
        case .about: ("M7 21 L7 4 L18.5 4 M7 12.4 L15 12.4", "O19 20 1.8")
        case .star: ("M12 2.8 L14.8 8.9 L21.4 9.7 L16.5 14.2 L17.8 20.8 L12 17.5 L6.2 20.8 L7.5 14.2 L2.6 9.7 L9.2 8.9 Z", "")
        case .postcard: ("R2.5 5 19 14 2.4 M3.2 6.6 L12 13.2 L20.8 6.6", "")

        case .book: ("M12 6.2 C9 4.2 5.6 4 2.8 5 L2.8 19 C5.6 18 9 18.2 12 20.2 C15 18.2 18.4 18 21.2 19 L21.2 5 C18.4 4 15 4.2 12 6.2 Z M12 6.2 L12 20", "")
        case .balloon: ("O12 8.8 6.4 M12 15.2 C12 18.6 9.6 18.8 10.4 22", "")
        case .pin: ("M12 21.6 C8 16.6 4.8 13.6 4.8 9.6 C4.8 5.4 8 2.4 12 2.4 C16 2.4 19.2 5.4 19.2 9.6 C19.2 13.6 16 16.6 12 21.6 Z O12 9.6 2.5", "")
        case .window: ("M4.8 21.2 L4.8 10 C4.8 0.4 19.2 0.4 19.2 10 L19.2 21.2 Z M12 3 L12 21 M4.8 12.4 L19.2 12.4", "")
        }
    }

    struct Paths { let line: Path, solid: Path }
    static let paths = Dictionary(uniqueKeysWithValues: allCases.map { ($0, Paths(line: path($0.drawing.line), solid: path($0.drawing.solid))) })

    static func path(_ s: String) -> Path {
        var p = Path()
        for m in s.matches(of: /([MLCQZOERPA])([^MLCQZOERPA]*)/) {
            let n = m.2.split(separator: " ").compactMap { Double($0) }
            func at(_ i: Int) -> CGPoint { CGPoint(x: n[i], y: n[i + 1]) }
            switch m.1 {
            case "M": p.move(to: at(0))
            case "L": p.addLine(to: at(0))
            case "C": p.addCurve(to: at(4), control1: at(0), control2: at(2))
            case "Q": p.addQuadCurve(to: at(2), control: at(0))
            case "E": p.addEllipse(in: CGRect(x: n[0] - n[2], y: n[1] - n[3], width: 2 * n[2], height: 2 * n[3]))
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

    /// Every outline drawn so far: stroking one costs up to 0.2 ms, too much for a key that is drawn again with every frame of a movement.
    private struct Drawn: Hashable { let mark: Mark, side: CGFloat }
    private static let drawn = OSAllocatedUnfairLock(initialState: [Drawn: Path]())

    /// The whole mark as one outline, `side` points across.
    func outline(_ side: CGFloat) -> Path {
        let key = Drawn(mark: self, side: side)
        if let p = Self.drawn.withLock({ $0[key] }) { return p }
        let p = Self.paths[self]!, weight: CGFloat = side > 32 ? 1.2 : 1.6
        // One outline: laid over each other they would cut holes where they cross.
        let made = Path(p.line.strokedPath(StrokeStyle(lineWidth: weight, lineCap: .round, lineJoin: .round)).union(p.solid).applying(CGAffineTransform(scaleX: side / 24, y: side / 24)).cgPath)
        Self.drawn.withLock { $0[key] = made }
        return made
    }
}
