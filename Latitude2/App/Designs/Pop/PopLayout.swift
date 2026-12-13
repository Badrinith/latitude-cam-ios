import CoreGraphics
import LatitudeKit

/// Where Pop's parts go on an upright phone, for the right hand; the left hand mirrors it. From the foot up: a row of small keys
/// (gallery, the flap's tab, lens), the three chunky keys (film, shutter, Pro), the flap's two wheels while it is open, then the
/// picture (3:4, as large as the rest leaves it) with the print slot under it, settings in the top corner and Pro's reset in the other. y grows downward.
struct PopLayout: Equatable {
    let picture, shutter, film, pro, flap, wheelLeft, wheelRight, lens, gallery, settings, reset: CGRect
    /// Where the print of the last shot comes up: the picture's foot corner on the hand's side, clear of its centre.
    let print: CGRect

    static let margin: CGFloat = 16
    static let small: CGFloat = 52          // gallery, lens and the flap's tab
    static let chunky: CGFloat = 88         // the three chunky keys' height, the shutter's diameter
    static let flapHeight: CGFloat = 100
    static let slot: CGFloat = 28           // the finder's rim and the print slot, between the picture and what is under it

    static func resolve(size: CGSize, safe: Insets, hand: Hand, flapOpen: Bool) -> PopLayout {
        let left = safe.left + margin, right = size.width - safe.right - margin
        let foot = size.height - max(safe.bottom + 4, 12)
        let row = foot - small
        let gallery = CGRect(x: left, y: row, width: small, height: small)
        let lens = CGRect(x: right - small, y: row, width: small, height: small)
        let flap = CGRect(x: size.width / 2 - 66, y: row, width: 132, height: small)
        let keys = row - 14 - chunky
        let shutter = CGRect(x: size.width / 2 - chunky / 2, y: keys, width: chunky, height: chunky)
        let film = CGRect(x: left, y: keys, width: 84, height: chunky)
        let pro = CGRect(x: right - 84, y: keys, width: 84, height: chunky)
        var wheelLeft = CGRect.zero, wheelRight = CGRect.zero, above = keys
        if flapOpen {
            let panel = CGRect(x: left, y: keys - 14 - flapHeight, width: right - left, height: flapHeight)
            let w = (panel.width - 30) / 2
            wheelLeft = CGRect(x: panel.minX + 10, y: panel.minY + 10, width: w, height: panel.height - 20)
            wheelRight = CGRect(x: wheelLeft.maxX + 10, y: wheelLeft.minY, width: w, height: wheelLeft.height)
            above = panel.minY
        }
        let settings = CGRect(x: left, y: safe.top + 8, width: 48, height: 48)
        let reset = CGRect(x: right - 48, y: settings.minY, width: 48, height: 48)
        let top = settings.maxY + 10, bottom = above - slot
        let width = min(right - left, (bottom - top) * 3 / 4), height = width * 4 / 3
        let picture = CGRect(x: size.width / 2 - width / 2, y: top + (bottom - top - height) / 2, width: width, height: height)
        let print = CGRect(x: picture.maxX - 10 - 64, y: picture.maxY - 10 - 76, width: 64, height: 76)
        let l = PopLayout(picture: picture, shutter: shutter, film: film, pro: pro, flap: flap, wheelLeft: wheelLeft, wheelRight: wheelRight,
                          lens: lens, gallery: gallery, settings: settings, reset: reset, print: print)
        return hand == .right ? l : l.mirrored(width: size.width)
    }

    private func mirrored(width: CGFloat) -> PopLayout {
        func m(_ r: CGRect) -> CGRect { r == .zero ? r : CGRect(x: width - r.maxX, y: r.minY, width: r.width, height: r.height) }
        return PopLayout(picture: m(picture), shutter: m(shutter), film: m(film), pro: m(pro), flap: m(flap), wheelLeft: m(wheelLeft),
                         wheelRight: m(wheelRight), lens: m(lens), gallery: m(gallery), settings: m(settings), reset: m(reset), print: m(print))
    }
}
