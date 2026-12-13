import CoreGraphics
import LatitudeKit

/// Where Wellglass's parts go on an upright phone. The hood (the picture in its bevel) is centred between two edge wheels, the left
/// one focus and the right one exposure, whatever the hand; the key picker stands above the right wheel. Settings, MIRROR and PRO are
/// at the top. Under the hood: the ruby window, the meter and the prints; at the foot the turret and the shutter, the shutter on the
/// hand's side (the only thing the left hand swaps). y grows downward.
struct WellglassLayout: Equatable {
    let hood, picture, wheelLeft, wheelRight, ruby, meter, prints, turret, shutter, settings, mirror, pro: CGRect
    /// The key picker over the right wheel, top to bottom: the Pro keys offered of `pickerKeys`.
    let keys: [CGRect]

    static let margin: CGFloat = 16
    static let edge: CGFloat = 8          // a wheel's inset from the safe edge: drags start inside the safe area
    static let wheelWidth: CGFloat = 48
    static let wheelHeight: CGFloat = 168
    static let bevel: CGFloat = 10
    static let shutterSize: CGFloat = 76
    static let row: CGFloat = 56

    /// `keys`: how many keys the picker holds (four with aperture on a variable lens).
    static func resolve(size: CGSize, safe: Insets, hand: Hand, keys count: Int) -> WellglassLayout {
        let left = safe.left + margin, right = size.width - safe.right - margin
        let foot = size.height - max(safe.bottom, 12) - 8
        var shutter = CGRect(x: right - shutterSize, y: foot - shutterSize, width: shutterSize, height: shutterSize)
        var turret = CGRect(x: left, y: shutter.midY - 26, width: shutter.minX - 12 - left, height: 52)
        if hand == .left {
            shutter.origin.x = size.width - shutter.maxX
            turret.origin.x = size.width - turret.maxX
        }
        let rowY = shutter.minY - 12 - row
        let ruby = CGRect(x: left, y: rowY, width: row, height: row)
        let prints = CGRect(x: right - row, y: rowY, width: row, height: row)
        let meter = CGRect(x: ruby.maxX + 10, y: rowY, width: prints.minX - 10 - ruby.maxX - 10, height: row)

        // The hood starts under the top keys, and low enough that the picker over the right wheel (centred on the hood) clears Pro:
        // the hood's centre is the region's, so the region's top is put down twice as far as the centre must go.
        let keys = CameraDesign.keys(size: size, safe: safe)
        let centre = keys.pro.maxY + 8 + CGFloat(count) * 50 - 6 + 8 + wheelHeight / 2
        let top = max(keys.settings.maxY + 10, 2 * centre - (rowY - 12))
        let wheelX = (l: safe.left + edge, r: size.width - safe.right - edge - wheelWidth)
        let region = CGRect(x: wheelX.l + wheelWidth + 8, y: top, width: wheelX.r - 8 - (wheelX.l + wheelWidth + 8), height: rowY - 12 - top)
        let inner = region.insetBy(dx: bevel, dy: bevel)
        let fit = CameraDeck.fit(CGSize(width: 3, height: 4), in: inner.size)
        let picture = fit.offsetBy(dx: inner.minX, dy: inner.minY)
        let hood = picture.insetBy(dx: -bevel, dy: -bevel)

        let wheelY = hood.midY - wheelHeight / 2
        let wheelLeft = CGRect(x: wheelX.l, y: wheelY, width: wheelWidth, height: wheelHeight)
        let wheelRight = CGRect(x: wheelX.r, y: wheelY, width: wheelWidth, height: wheelHeight)
        let keyTop = wheelY - 8 - CGFloat(count) * 50 + 6
        let picker = (0..<count).map { CGRect(x: wheelX.r, y: keyTop + CGFloat($0) * 50, width: wheelWidth, height: 44) }

        return WellglassLayout(
            hood: hood, picture: picture, wheelLeft: wheelLeft, wheelRight: wheelRight, ruby: ruby, meter: meter, prints: prints,
            turret: turret, shutter: shutter,
            settings: keys.settings,
            mirror: CGRect(x: size.width / 2 - 48, y: keys.settings.midY - 22, width: 96, height: 44),
            pro: keys.pro,
            keys: picker)
    }

    /// The keys the right wheel can set in Pro, aperture only where the lens's varies (`ControlsModel.proKeys`); focus is the left wheel's.
    static let pickerKeys: [ControlKey] = [.shutter, .aperture, .iso, .whiteBalance]

    /// What the right wheel sets: exposure compensation in auto, the picked key in Pro.
    enum Ruled: Equatable { case bias, key(ControlKey) }
    static func rightWheel(pro: Bool, key: ControlKey) -> Ruled { pro ? .key(key) : .bias }

    /// A wheel sets one stop every 16 pt along it, up for more. `along` is the drag's height so far (in a space that does not move
    /// with the wheel), of which `moved` stops are set: the stops to set now, and the new count.
    static func steps(along: CGFloat, moved: Int) -> (step: Int, moved: Int) {
        let now = Int(-along / 16)
        return (now - moved, now)
    }

    /// The picture is mirror-reversed as on a real waist-level finder, unless turned round; never under Reduce Motion.
    static func mirrored(_ chosen: Bool, reduceMotion: Bool) -> Bool { chosen && !reduceMotion }
}
