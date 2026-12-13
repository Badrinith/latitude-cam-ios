import CoreGraphics
import LatitudeKit

/// Where Sheet's parts go on an upright phone, for the right hand; the left hand mirrors it. At the top, settings and the roll's
/// header line; then the picture (2:3, pushed up out of the thumb's way) with the gallery key in one foot corner and Pro's reset in the
/// other; then the printed settings line ending in the lens and the Pro key; and at the foot the strip: the last three frames, then the empty frame, which is the
/// shutter. While a setting's ruler is open it lies over the strip and the shutter shrinks into its end, under the AUTO key.
/// y grows downward.
struct SheetLayout: Equatable {
    let picture, header, settings, readout, pro, lens, gallery, strip, shutter, reset: CGRect
    /// Zero while closed: the ruler over the strip, and its TAP FOR AUTO key above the shrunk shutter.
    let ruler, auto: CGRect
    /// The three shot frames in the strip, the one beside the shutter first.
    let frames: [CGRect]

    static let margin: CGFloat = 16
    static let gap: CGFloat = 10
    static let row: CGFloat = 44             // the header, the settings line and the keys' height
    static let stripHeight: CGFloat = 128
    static let small: CGFloat = 64           // the shutter, shrunk beside the ruler

    static func resolve(size: CGSize, safe: Insets, hand: Hand, rulerOpen: Bool) -> SheetLayout {
        let left = safe.left + margin, right = size.width - safe.right - margin
        let foot = size.height - max(safe.bottom + 4, 12)
        let strip = CGRect(x: left, y: foot - stripHeight, width: right - left, height: stripHeight)
        let w = (strip.width - 3 * gap) / 4
        let empty = CGRect(x: right - w, y: strip.minY, width: w, height: stripHeight)
        let frames = (1...3).map { empty.offsetBy(dx: -CGFloat($0) * (w + gap), dy: 0) }
        var shutter = empty, ruler = CGRect.zero, auto = CGRect.zero
        if rulerOpen {
            shutter = CGRect(x: right - small, y: strip.maxY - small, width: small, height: small)
            auto = CGRect(x: shutter.minX, y: strip.minY, width: small, height: shutter.minY - 8 - strip.minY)
            ruler = CGRect(x: left, y: strip.minY, width: shutter.minX - gap - left, height: stripHeight)
        }
        let line = strip.minY - gap - row
        let pro = CGRect(x: right - 56, y: line, width: 56, height: row)
        let lens = CGRect(x: pro.minX - 8 - 56, y: line, width: 56, height: row)
        let readout = CGRect(x: left, y: line, width: lens.minX - 8 - left, height: row)
        let settings = CGRect(x: left, y: safe.top + 8, width: row, height: row)
        let header = CGRect(x: settings.maxX + 8, y: settings.minY, width: right - settings.maxX - 8, height: row)
        let top = header.maxY + 8, bottom = line - gap
        let width = min(right - left, (bottom - top) * 2 / 3), height = width * 3 / 2
        let picture = CGRect(x: size.width / 2 - width / 2, y: bottom - height, width: width, height: height)
        let gallery = CGRect(x: picture.minX + 10, y: picture.maxY - 10 - row, width: 52, height: row)
        let reset = CGRect(x: picture.maxX - 10 - 52, y: gallery.minY, width: 52, height: row)   // level with the gallery, in reach
        let l = SheetLayout(picture: picture, header: header, settings: settings, readout: readout, pro: pro, lens: lens, gallery: gallery,
                            strip: strip, shutter: shutter, reset: reset, ruler: ruler, auto: auto, frames: frames)
        return hand == .right ? l : l.mirrored(width: size.width)
    }

    private func mirrored(width: CGFloat) -> SheetLayout {
        func m(_ r: CGRect) -> CGRect { r == .zero ? r : CGRect(x: width - r.maxX, y: r.minY, width: r.width, height: r.height) }
        return SheetLayout(picture: m(picture), header: m(header), settings: m(settings), readout: m(readout), pro: m(pro), lens: m(lens),
                           gallery: m(gallery), strip: m(strip), shutter: m(shutter), reset: m(reset), ruler: m(ruler), auto: m(auto),
                           frames: frames.map(m))
    }
}
