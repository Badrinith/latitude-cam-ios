import CoreGraphics
import LatitudeKit

/// Where Loaded's parts go on an upright phone, for the right hand; the left hand mirrors it. The top plate (settings, the Pro switch
/// and Pro's reset, lens), then the picture (3:4, as large as the rest leaves it), then the camera back: the film-memo window and the frame counter,
/// the edge-print line, and a row of the negatives (gallery), the shutter release and the wind lever under the thumb. The film-strip
/// ruler rises into the picture's foot, clear of its centre. y grows downward.
struct LoadedLayout: Equatable {
    let picture, memo, counter, lever, shutter, edgeLine, ruler, lens, gallery, settings, proSwitch, reset: CGRect

    static let margin: CGFloat = 16
    static let release: CGFloat = 84      // the shutter release's diameter, and the foot row's height
    static let window: CGFloat = 60       // the memo window's and the counter's height
    static let line: CGFloat = 44         // the edge print
    static let rulerHeight: CGFloat = 72

    static func resolve(size: CGSize, safe: Insets, hand: Hand) -> LoadedLayout {
        let left = safe.left + margin, right = size.width - safe.right - margin
        let foot = size.height - max(safe.bottom + 4, 12)
        let row = foot - release
        let gallery = CGRect(x: left, y: row + 12, width: 96, height: 60)
        let shutter = CGRect(x: size.width / 2 - release / 2, y: row, width: release, height: release)
        let lever = CGRect(x: right - 100, y: row, width: 100, height: release)
        let edgeLine = CGRect(x: left, y: row - 10 - line, width: right - left, height: line)
        let windows = edgeLine.minY - 8 - window
        let counter = CGRect(x: right - window, y: windows, width: window, height: window)
        let memo = CGRect(x: left, y: windows, width: counter.minX - 12 - left, height: window)
        let plate = safe.top + 8
        let settings = CGRect(x: left, y: plate, width: 48, height: 48)
        let lens = CGRect(x: right - 56, y: plate, width: 56, height: 48)
        let proSwitch = CGRect(x: size.width / 2 - 52, y: plate, width: 104, height: 48)
        let reset = CGRect(x: (proSwitch.maxX + lens.minX) / 2 - 24, y: plate, width: 48, height: 48)   // centred between the switch and the lens
        let top = settings.maxY + 10, bottom = windows - 14
        let width = min(right - left, (bottom - top) * 3 / 4), height = width * 4 / 3
        let picture = CGRect(x: size.width / 2 - width / 2, y: top + (bottom - top - height) / 2, width: width, height: height)
        let ruler = CGRect(x: picture.minX, y: picture.maxY - 12 - rulerHeight, width: picture.width, height: rulerHeight)
        let l = LoadedLayout(picture: picture, memo: memo, counter: counter, lever: lever, shutter: shutter, edgeLine: edgeLine, ruler: ruler,
                             lens: lens, gallery: gallery, settings: settings, proSwitch: proSwitch, reset: reset)
        return hand == .right ? l : l.mirrored(width: size.width)
    }

    private func mirrored(width: CGFloat) -> LoadedLayout {
        func m(_ r: CGRect) -> CGRect { CGRect(x: width - r.maxX, y: r.minY, width: r.width, height: r.height) }
        return LoadedLayout(picture: m(picture), memo: m(memo), counter: m(counter), lever: m(lever), shutter: m(shutter), edgeLine: m(edgeLine),
                            ruler: m(ruler), lens: m(lens), gallery: m(gallery), settings: m(settings), proSwitch: m(proSwitch), reset: m(reset))
    }
}
