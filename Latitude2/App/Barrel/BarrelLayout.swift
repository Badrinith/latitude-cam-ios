import CoreGraphics
import LatitudeKit

/// Where the picture, the deck of controls and a panel go, for a screen, how it is held and the hand. Geometry only.
/// The picture is the largest true 4:3 (or 3:4) frame that fits: never cropped, never under a control. The deck is the same one, upright,
/// on every phone and in every hold.
struct BarrelLayout: Equatable {
    var picture: CGRect, deck: CGRect
    /// A panel's place (films, the menu) and the picture's while one is up.
    var panel: CGRect, panelPicture: CGRect

    static let deckWidth: CGFloat = 440
    /// The deck at the open Duo's corner: whole when it is upright, narrow with the lenses in a row of their own when it is sideways,
    /// which leaves the picture the most.
    static let corner: CGFloat = 372, narrow: CGFloat = 288
    /// A panel's height where there is room: the menu's own, and the films'.
    static let menuHeight: CGFloat = 316, filmsHeight: CGFloat = 430

    /// `degrees`: how content is turned on a screen locked upright (`DeviceTurn`). `fold`: the Duo's fold while it is half open.
    static func resolve(size: CGSize, safe: Insets, wide: Bool, hand: Hand, degrees: Double = 0, fold: CGRect? = nil, panelHeight: CGFloat = filmsHeight) -> BarrelLayout {
        let large = OrientationPolicy.isLarge(size), bottom = size.height - max(safe.bottom, 12), aspect: CGFloat = wide ? 4 / 3 : 3 / 4
        func fit(_ box: CGRect, top: Bool = true) -> CGRect {
            let w = max(0, min(box.width, box.height * aspect)), h = w / aspect
            return CGRect(x: box.midX - w / 2, y: top ? box.minY : box.midY - h / 2, width: w, height: h)
        }
        func box(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> CGRect { CGRect(x: x0, y: y0, width: max(0, x1 - x0), height: max(0, y1 - y0)) }
        let right = hand == .right
        func inCorner(_ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: right ? size.width - 16 - w : max(16, safe.left), y: bottom - h, width: w, height: h) }

        if large, size.width > size.height {
            // The open Duo sideways: the deck in the thumb's corner, the picture beside it in the middle of the height.
            let deck = inCorner(narrow, DeckLayout.height(narrow)), panel = inCorner(320, min(panelHeight, bottom - max(140, safe.top)))
            let parted = fold.flatMap { $0.height > $0.width ? $0 : nil }, top = max(24, safe.top)
            func beside(_ r: CGRect) -> CGRect {
                fit(right ? box(max(20, safe.left), top, min(r.minX - 16, parted.map { $0.minX - 8 } ?? .infinity), bottom)
                          : box(max(r.maxX + 16, parted.map { $0.maxX + 8 } ?? 0), top, size.width - max(20, safe.right), bottom), top: false)
            }
            return BarrelLayout(picture: beside(deck), deck: deck, panel: panel, panelPicture: beside(panel))
        }
        if large {
            // The open Duo upright: the deck in the thumb's corner. Half open, the fold parts picture and deck.
            let folded = fold.flatMap { $0.width > $0.height ? $0 : nil }
            let deck = inCorner(corner, DeckLayout.height(corner)), panel = inCorner(corner, min(panelHeight, bottom - (folded?.maxY ?? 0) - 8))
            func over(_ r: CGRect) -> CGRect { fit(box(20, safe.top, size.width - 20, min(r.minY - 12, folded?.minY ?? .infinity))) }
            return BarrelLayout(picture: over(deck), deck: deck, panel: panel, panelPicture: over(panel))
        }

        // A phone, and the closed Duo, whose status strip takes the right edge (its safe inset): everything keeps inside.
        let x0 = safe.left, x1 = size.width - safe.right, width = min(deckWidth, x1 - x0), deckHeight = DeckLayout.height(width)
        let deck = CGRect(x: (x0 + x1 - width) / 2, y: bottom - deckHeight, width: width, height: deckHeight)
        let picture = fit(box(x0, safe.top, x1, deck.minY - 4))
        // Held sideways the panel's height is its words' width.
        let height = min(Int(degrees) % 180 != 0 ? 330 : panelHeight, (bottom - safe.top) * 0.58)
        let panel = box(x0 + 20, bottom - height, x1 - 20, bottom)
        return BarrelLayout(picture: picture, deck: deck, panel: panel, panelPicture: fit(box(x0, safe.top, x1, panel.minY - 12)))
    }
}

/// Where the deck's parts go, in its own coordinates: the lenses between Pro and the menu, Pro's row of values, the ring, and the button
/// between the photos and the film. The keys at either side stand in one column.
struct DeckLayout: Equatable {
    let width: CGFloat
    /// The lenses and the camera switch in the strip.
    let lenses: Int

    /// Too narrow for the lenses between Pro and the menu: they take the row under.
    private static func isStacked(_ width: CGFloat) -> Bool { width < 360 }
    static func height(_ width: CGFloat) -> CGFloat { 269 + (isStacked(width) ? 44 : 0) }

    private var drop: CGFloat { Self.isStacked(width) ? 44 : 0 }
    private var margin: CGFloat { width >= 400 ? 16 : Self.isStacked(width) ? 0 : 4 }
    private func key(right: Bool, _ y: CGFloat) -> CGRect { CGRect(x: right ? width - margin - 44 : margin, y: y, width: 44, height: 44) }
    var pro: CGRect { key(right: false, 0) }
    var options: CGRect { key(right: true, 0) }
    var lens: CGRect { CGRect(x: (width - CGFloat(lenses) * 44) / 2, y: drop, width: CGFloat(lenses) * 44, height: 44) }
    var values: CGRect { CGRect(x: margin, y: drop + 48, width: width - 2 * margin, height: 44) }
    var roll: CGRect { key(right: false, drop + 207) }
    var shutter: CGRect { CGRect(x: width / 2 - 38, y: drop + 191, width: 76, height: 76) }
    var film: CGRect { key(right: true, drop + 207) }

    /// The window the rings pass through, and each ring in it: one at a time, but white balance's two.
    var window: CGRect { CGRect(x: 0, y: drop + 84, width: width, height: 100) }
    func ring(_ key: ControlKey) -> CGRect {
        let (y, h): (CGFloat, CGFloat) = switch key { case .exposure: (92, 56); case .whiteBalance: (96, 44); case .tint: (140, 44); default: (108, 56) }
        return CGRect(x: 0, y: drop + y, width: width, height: h)
    }
}
