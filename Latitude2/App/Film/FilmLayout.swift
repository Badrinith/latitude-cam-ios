import CoreGraphics
import LatitudeKit

/// Where the film and the button go, for a screen and the hand. Geometry only. The film runs across the screen: the frame
/// (a true 4:3 or 16:9 picture, either way up, never cropped, never under a control), its holder's edge with the film's name, and the edge with the perforations, which are the controls. The
/// button stands clear of it, below on a phone. On the open Duo held sideways the film runs down the screen instead: the perforations
/// stand in a column beside the picture, next to the button's, all under one thumb.
struct FilmLayout: Equatable {
    var print: CGRect, picture: CGRect, band: CGRect
    /// Perforations across the film.
    var per: Int
    /// The button's middle, and the size of everything round it (1 on the largest phones).
    var shutter: CGPoint, scale: CGFloat
    /// The keys stand in a column over and under the button, instead of at its sides.
    var isColumn: Bool, reach: CGFloat
    /// The button's middle to the edge of the film above it, on a phone: the three rows of keys at its sides share that height.
    var above: CGFloat = 112
    /// How the perforations' edge is turned, clockwise: 0 lying under the picture, 90 standing beside it, its first control at the top.
    var turn = 0.0
    /// The picture is on the lying edge's lower side: standing at the picture's right.
    var flips = false

    static let columnWidth: CGFloat = 203, slim: CGFloat = 30, gap: CGFloat = 5, standing: CGFloat = 76

    /// The edge along the film and across it, whichever way it runs.
    var length: CGFloat { turn == 0 ? band.width : band.height }
    var breadth: CGFloat { turn == 0 ? band.height : band.width }
    var pitch: CGFloat { length / CGFloat(per) }
    var hole: CGSize { CGSize(width: min(54, pitch - 8), height: breadth - 18) }
    /// The same edge as it is drawn before it is turned: lying, with its corner at 0.
    var lying: FilmLayout { var l = self; l.band = CGRect(x: 0, y: 0, width: length, height: breadth); l.turn = 0; return l }
    /// All of the film, and what of it lies behind the print and the picture.
    var film: CGRect { print.union(band) }
    var base: CGRect {
        turn == 0 ? CGRect(x: band.minX, y: picture.minY - 6, width: band.width, height: print.maxY - picture.minY + 6)
            : CGRect(x: print.minX, y: band.minY, width: print.width, height: band.height).insetBy(dx: abs(band.midX - print.midX) - (band.width + print.width) / 2 <= Self.gap + 0.5 ? -Self.gap : 0, dy: 0)
    }
    /// From one frame to the next.
    var travel: CGSize { turn == 0 ? CGSize(width: band.width, height: 0) : CGSize(width: 0, height: band.height + 40) }
    var lensRadius: CGFloat { (isColumn ? 83 : 89) * scale }
    /// The selfie camera's Mirror, where the topmost lens stands for the others.
    var mirror: CGPoint { CGPoint(x: shutter.x, y: shutter.y - lensRadius) }
    /// How far the film drops towards the button when its edge closes up in Auto.
    var drop: CGFloat { isColumn ? 0 : (breadth - Self.slim) * 0.42 }

    enum Key: CaseIterable { case auto, all, last, films, flip, edit, roll, back, bin }
    func place(_ key: Key) -> CGPoint {
        // On the photograph's corner, or at the thumb in the button's column.
        if key == .back, !isColumn { return CGPoint(x: picture.minX + 34, y: picture.minY + 34) }
        let out: CGPoint
        if isColumn {
            out = switch key {
            case .auto: CGPoint(x: -62, y: -140); case .all: CGPoint(x: 62, y: -140); case .last: CGPoint(x: -62, y: 148); case .films: CGPoint(x: 0, y: 148); case .flip: CGPoint(x: 62, y: 148)
            case .edit: CGPoint(x: 0, y: -100); case .roll: CGPoint(x: 0, y: 92); case .back: CGPoint(x: -62, y: -150); case .bin: CGPoint(x: 62, y: -150)
            }
        } else {
            out = switch key {
            case .auto: CGPoint(x: reach, y: foot - 2 * row); case .all: CGPoint(x: reach, y: foot - row); case .last: CGPoint(x: -reach, y: foot); case .flip: CGPoint(x: reach, y: foot)
            case .films: CGPoint(x: reach - row, y: foot)      // between the button and the last key, under the lenses
            case .edit: CGPoint(x: -64, y: -88 * scale); case .roll: CGPoint(x: 64, y: -88 * scale); case .back: .zero; case .bin: CGPoint(x: reach, y: foot - row)
            }
        }
        return CGPoint(x: shutter.x + out.x, y: shutter.y + out.y)
    }

    /// The lowest row's middle under the button's, and from one row to the next.
    private var foot: CGFloat { 60 * scale - 28 }
    private var row: CGFloat { min(56, (foot + above - 24) / 2) }
    /// The switch between photographs and video: over the gallery's key, two rows tall; in a column, lying right under the button.
    var mode: CGRect {
        isColumn ? CGRect(x: shutter.x - 84, y: shutter.y + 68, width: 168, height: 44)
            : CGRect(x: shutter.x - reach - 22, y: shutter.y + foot - 2 * row - 22, width: 44, height: 44 + row)
    }

    /// `fold`: the Duo's fold while it is half open.
    /// `long`: the picture's long side by its short one, 4:3 for photographs, 16:9 for video.
    static func resolve(size: CGSize, safe: Insets, wide: Bool, long: CGFloat = 4 / 3, hand: Hand, fold: CGRect? = nil) -> FilmLayout {
        let bottom = size.height - max(safe.bottom, 12), aspect: CGFloat = wide ? long : 1 / long, right = hand == .right
        /// The film between x0 and x1 from `top`, its picture ending above `foot`, and the perforations from `band` or right under it.
        func film(_ x0: CGFloat, _ x1: CGFloat, top: CGFloat, foot: CGFloat, band: CGFloat?, scale: CGFloat, shutter: CGPoint, column: Bool) -> FilmLayout {
            let across = x1 - x0, head = column ? 22 : 28 * scale
            let w = max(0, min(across - 12, (foot - top - head) * aspect)), h = w / aspect
            let picture = CGRect(x: x0 + (across - w) / 2, y: top, width: w, height: h)
            return FilmLayout(print: CGRect(x: x0, y: picture.maxY, width: across, height: head), picture: picture,
                              band: CGRect(x: x0, y: band ?? picture.maxY + head + gap, width: across, height: 88 * scale), per: max(4, Int((across / (across > 600 ? 64 : 73)).rounded())),     // ten on the open Duo: all of them in two rows
                              shutter: shutter, scale: scale, isColumn: column, reach: min(170, across / 2 - 50))
        }
        if OrientationPolicy.isLarge(size), size.width > size.height {
            // The open Duo sideways: the button in a column under the thumb, clear of the status icons in the corner.
            let top = max(2, safe.top), scale = min(1, max(0.8, (bottom - top) / 620)), parted = fold.flatMap { $0.height > $0.width ? $0 : nil }
            let band = CGRect(x: right ? size.width - columnWidth - standing : safe.left + columnWidth, y: top, width: standing, height: bottom - top)
            let x0 = right ? safe.left : max(band.maxX + gap, (parted?.maxX ?? 0) + 4)
            let x1 = right ? min(band.minX - gap, (parted?.minX ?? .infinity) - 4) : size.width - safe.right
            var made = film(x0, x1, top: top, foot: bottom, band: nil, scale: scale,
                            shutter: CGPoint(x: right ? size.width - columnWidth / 2 : safe.left + columnWidth / 2, y: max(306, (top + bottom) / 2)), column: true)
            let spare = max(0, (bottom - made.print.maxY) / 2)      // the picture in the middle of its length of film
            made.print.origin.y += spare; made.picture.origin.y += spare
            made.band = band; made.per = max(4, Int((band.height / 64).rounded())); made.turn = 90; made.flips = right
            return made
        }
        // A phone, the closed Duo (whose status strip takes the right edge: its safe inset) and the open Duo upright, the button at the thumb.
        let x0 = safe.left, x1 = size.width - safe.right, top = max(4, safe.top - 4), scale = min(1, max(0.74, (bottom - top) / 864))
        let folded = fold.flatMap { $0.width > $0.height ? $0 : nil }, middle = OrientationPolicy.isLarge(size) ? (right ? x1 - 220 : x0 + 220) : (x0 + x1) / 2
        let clear = max(172 * scale, (60 + 89) * scale + 22, 60 * scale + 104)       // the button's group: the bead on the topmost lens never shrinks
        let foot = min(bottom - 88 * scale - clear - gap, (folded?.minY ?? .infinity) - 4)
        var made = film(x0, x1, top: top, foot: foot, band: folded.map { $0.maxY + 6 }, scale: scale, shutter: CGPoint(x: middle, y: bottom - 60 * scale), column: false)
        made.reach = min(170, min(440, x1 - x0) / 2 - 50); made.above = clear - 60 * scale
        return made
    }
}
