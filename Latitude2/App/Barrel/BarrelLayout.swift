import CoreGraphics
import LatitudeKit

/// Where the picture, the deck of controls, the readouts and a panel go, for a screen, how it is held and the hand. Geometry only.
/// The picture is the largest true 4:3 (or 3:4) frame that fits: never cropped, never under a control.
struct BarrelLayout: Equatable {
    var picture: CGRect
    /// The deck's place on screen. On the open Duo sideways it is the deck stood on its end, turned by `deckTurn`.
    var deck: CGRect
    /// Degrees the deck is turned: 0, or ∓90 with its top row toward the picture.
    var deckTurn = 0.0
    /// The values in large type beside or under the picture, where the screen has the room; nil where they stay on the picture.
    var readouts: CGRect?
    /// The options key, where it does not fit in the deck's top row.
    var options: CGRect?
    /// A panel's place (films, shooting options) and the picture's while one is up.
    var panel: CGRect, panelPicture: CGRect

    static let deckHeight: CGFloat = 269, deckWidth: CGFloat = 440, narrowest: CGFloat = 372

    /// `degrees`: how content is turned on a screen locked upright (`DeviceTurn`). `fold`: the Duo's fold while it is half open.
    static func resolve(size: CGSize, safe: Insets, wide: Bool, hand: Hand, degrees: Double = 0, fold: CGRect? = nil) -> BarrelLayout {
        let large = OrientationPolicy.isLarge(size), bottom = size.height - max(safe.bottom, 12), aspect: CGFloat = wide ? 4 / 3 : 3 / 4
        func fit(_ box: CGRect, top: Bool = true) -> CGRect {
            let w = max(0, min(box.width, box.height * aspect)), h = w / aspect
            return CGRect(x: box.midX - w / 2, y: top ? box.minY : box.midY - h / 2, width: w, height: h)
        }
        func box(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> CGRect { CGRect(x: x0, y: y0, width: max(0, x1 - x0), height: max(0, y1 - y0)) }
        let right = hand == .right

        if large, size.width > size.height {
            // The open Duo sideways: the deck stands under the thumb, its foot at the home bar, below the status strip in the corner.
            let length = min(deckWidth, bottom - 132), deckX = right ? size.width - 14 - deckHeight : max(14, safe.left)
            let deck = CGRect(x: deckX, y: bottom - length, width: deckHeight, height: length)
            var x0 = right ? max(20, safe.left) : deck.maxX + 16, x1 = right ? deck.minX - 16 : size.width - max(20, safe.right)
            let parted = fold.flatMap { $0.height > $0.width ? $0 : nil }, foldLeft = parted.map { $0.minX - 8 } ?? .infinity, foldRight = parted.map { $0.maxX + 8 } ?? 0
            if right { x1 = min(x1, foldLeft) } else { x0 = max(x0, foldRight) }
            let top = max(40, safe.top), picture = fit(box(x0, top, x1, bottom - 88))
            let columnX = right ? size.width - 18 - 302 : max(18, safe.left), panel = box(columnX, 240, columnX + 302, bottom)
            return BarrelLayout(picture: picture, deck: deck, deckTurn: right ? -90 : 90,
                                readouts: box(x0, picture.maxY + 12, x1, bottom),
                                panel: panel, panelPicture: fit(right ? box(x0, top, min(panel.minX - 16, foldLeft), bottom) : box(max(panel.maxX + 16, foldRight), top, x1, bottom)))
        }
        if large {
            // The open Duo upright: the deck at the thumb's corner, the values beside it. Half open, the fold parts picture and deck.
            let folded = fold.flatMap { $0.width > $0.height ? $0 : nil }
            let deckTop = bottom - deckHeight, x = right ? size.width - 16 - 348 : 16
            let picture = fit(box(76, safe.top, size.width - 76, min(deckTop - 4, folded?.minY ?? .infinity)))
            let deck = CGRect(x: x, y: deckTop, width: 348, height: deckHeight)
            let options = CGRect(x: right ? size.width - 68 : 20, y: deckTop - 60, width: 48, height: 48)
            let panel = CGRect(x: right ? size.width - 18 - 302 : 18, y: max(bottom - 369, (folded?.maxY ?? 0) + 8), width: 302, height: 0)
            let panelBox = box(panel.minX, panel.minY, panel.maxX, bottom)
            return BarrelLayout(picture: picture, deck: deck, readouts: right ? box(28, deckTop + 20, x - 16, bottom) : box(deck.maxX + 16, deckTop + 20, size.width - 20, bottom),
                                options: options, panel: panelBox, panelPicture: fit(box(20, safe.top, size.width - 20, min(panelBox.minY - 12, folded?.minY ?? .infinity))))
        }

        // A phone, and the closed Duo, whose status strip takes the right edge (its safe inset): everything keeps inside.
        let x0 = safe.left, x1 = size.width - safe.right, width = min(deckWidth, x1 - x0)
        let deck = CGRect(x: (x0 + x1 - width) / 2, y: bottom - deckHeight, width: width, height: deckHeight)
        let picture = fit(box(x0, safe.top, x1, deck.minY - 4))
        let sideways = Int(degrees) % 180 != 0
        let height = min(sideways ? 302 : 440, (bottom - safe.top) * 0.58)
        let panel = box(x0 + 20, bottom - height, x1 - 20, bottom)
        return BarrelLayout(picture: picture, deck: deck, panel: panel, panelPicture: fit(box(x0, safe.top, x1, panel.minY - 12)))
    }
}

/// Where the deck's parts go, in the deck's own upright coordinates: `width` wide (372 to 440), 269 high.
struct DeckLayout: Equatable {
    let width: CGFloat
    /// The lenses and the camera switch in the strip.
    let lenses: Int
    /// The options key sits in the top row.
    let hasOptions: Bool

    private var k: CGFloat { width / BarrelLayout.deckWidth }
    var pro: CGRect {
        let w: CGFloat = width < 400 ? 56 : 64
        // Its left edge stands over the roll key's, where the lenses leave the room.
        return CGRect(x: hasOptions ? min(roll.minX, max(0, (width - w - lensWidth - 48) / 4)) : 0, y: 0, width: w, height: 48)
    }
    private var lensWidth: CGFloat { CGFloat(lenses) * 44 + 4 }
    var lens: CGRect {
        let left = pro.maxX, right = hasOptions ? options.minX : width
        return CGRect(x: (left + right - lensWidth) / 2, y: 0, width: lensWidth, height: 48)
    }
    var options: CGRect { CGRect(x: width - pro.minX - 48, y: 0, width: 48, height: 48) }

    private func key(_ centre: CGFloat, _ w: CGFloat, _ y: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: centre * k - w / 2, y: y, width: w, height: h) }
    var roll: CGRect { key(48, 52, 201, 52) }
    var focus: CGRect { key(122, 48, 203, 48) }
    var shutter: CGRect { key(220, 84, 185, 84) }
    var white: CGRect { key(318, 48, 203, 48) }
    var film: CGRect { key(392, 52, 201, 52) }

    func ring(_ key: ControlKey) -> CGRect {
        let (y, h): (CGFloat, CGFloat) = switch key {
        case .exposure: (86, 66)
        case .aperture: (52, 44)
        case .shutter: (96, 44)
        case .iso: (140, 44)
        case .focus: (74, 90)
        case .tint: (64, 46)
        case .whiteBalance: (110, 62)
        }
        let inset = Self.inset(key)
        return CGRect(x: inset, y: y, width: width - 2 * inset, height: h)
    }

    /// How far a ring's ends stand in from the deck's: the barrel tapers towards the picture.
    static func inset(_ key: ControlKey) -> CGFloat {
        switch key { case .exposure: 6; case .aperture: 17; case .shutter: 8; case .tint: 12; case .iso, .focus, .whiteBalance: 0 }
    }
}
