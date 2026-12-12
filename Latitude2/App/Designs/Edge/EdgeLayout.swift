import CoreGraphics
import LatitudeKit

/// Where Edge & Island's parts go on an upright phone. The left hand mirrors only the shutter and the lens at the foot: the island
/// is symmetric about the cutout (film left, frames right for both hands), and the needle stays beside the Camera Control, which is
/// on the right whatever the hand. The picture fills the screen.
/// At the top a black island covers the Dynamic Island's cutout, with a shoulder either side (the film, the frames); opened, it grows
/// down into the reading. The meter's needle sits on the right edge, at the Camera Control's height. At the foot, a quiet shutter
/// and the lens. y grows downward.
struct EdgeLayout: Equatable {
    let picture, island, filmShoulder, framesShoulder, needle, shutter, lens, menu: CGRect
    /// Zero while closed: the island opened out into the reading.
    let reading: CGRect

    static let margin: CGFloat = 16
    static let cutout = CGSize(width: 134, height: 44)   // a little over the 126×37 cutout, and a full touch tall
    static let width: CGFloat = 320                      // the island with its shoulders
    static let readingHeight: CGFloat = 168
    static let shutterSize: CGFloat = 72
    static let menuSize = CGSize(width: 220, height: 4 * 44 + 16)

    /// The island's top: the cutout's, which is about 48 pt above the safe area's top on every phone with one.
    static func islandTop(_ safe: Insets) -> CGFloat { max(8, safe.top - 52) }

    static func resolve(size: CGSize, safe: Insets, hand: Hand, open: Bool) -> EdgeLayout {
        let left = safe.left + margin, right = size.width - safe.right - margin, mid = size.width / 2
        let top = islandTop(safe)
        let island = CGRect(x: mid - cutout.width / 2, y: top, width: cutout.width, height: cutout.height)
        let whole = min(width, right - left)
        let shoulder = (whole - cutout.width) / 2
        let filmShoulder = CGRect(x: island.minX - shoulder, y: top, width: shoulder, height: cutout.height)
        let framesShoulder = CGRect(x: island.maxX, y: top, width: shoulder, height: cutout.height)
        let reading = open ? CGRect(x: safe.left + 14, y: top, width: size.width - safe.left - safe.right - 28, height: readingHeight) : .zero
        let menu = CGRect(x: mid - menuSize.width / 2, y: island.maxY + 8, width: menuSize.width, height: menuSize.height)
        let needle = CGRect(x: size.width - safe.right - 8, y: size.height * 0.62 - 52, width: 8, height: 104)
        let foot = size.height - max(safe.bottom, 12) - 12
        let shutter = CGRect(x: mid - shutterSize / 2, y: foot - shutterSize, width: shutterSize, height: shutterSize)
        let lens = CGRect(x: left + 20, y: shutter.midY - 22, width: 52, height: 44)
        let l = EdgeLayout(picture: CGRect(origin: .zero, size: size), island: island, filmShoulder: filmShoulder, framesShoulder: framesShoulder,
                           needle: needle, shutter: shutter, lens: lens, menu: menu, reading: reading)
        return hand == .right ? l : l.mirrored(width: size.width)
    }

    private func mirrored(width: CGFloat) -> EdgeLayout {
        func m(_ r: CGRect) -> CGRect { r == .zero ? r : CGRect(x: width - r.maxX, y: r.minY, width: r.width, height: r.height) }
        return EdgeLayout(picture: picture, island: island, filmShoulder: filmShoulder, framesShoulder: framesShoulder,
                          needle: needle, shutter: m(shutter), lens: m(lens), menu: menu, reading: reading)
    }
}
