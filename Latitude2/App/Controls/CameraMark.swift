import SwiftUI

/// The app's icons, as a camera marks its own buttons: iOS's symbol of that name where it has the mark, and a 35 mm cartridge for
/// film, which iOS only has as a cine strip.
struct CameraMark: View {
    let name: String
    var size: CGFloat = 19
    var weight = Font.Weight.semibold

    init(_ name: String, size: CGFloat = 19, weight: Font.Weight = .semibold) { self.name = name; self.size = size; self.weight = weight }

    var body: some View {
        if name == "film" { Can().fill(style: FillStyle(eoFill: true)).frame(width: size * 1.02, height: size).accessibilityHidden(true) }
        else { Image(systemName: name).font(.system(size: size, weight: weight)) }
    }

    /// The spool's nub, two caps, the body with its label, and the leader coming out with its perforations.
    private struct Can: Shape {
        func path(in r: CGRect) -> Path {
            func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: CGFloat = 0.02) -> Path {
                Path(roundedRect: CGRect(x: r.minX + x * r.width, y: r.minY + y * r.height, width: w * r.width, height: h * r.height), cornerRadius: c * r.width)
            }
            var p = Path()
            p.addPath(box(0.20, 0, 0.18, 0.09)); p.addPath(box(0.02, 0.11, 0.54, 0.11, 0.04)); p.addPath(box(0.02, 0.87, 0.54, 0.11, 0.04))
            p.addPath(box(0.06, 0.25, 0.46, 0.59)); p.addPath(box(0.15, 0.36, 0.28, 0.37))
            p.addPath(box(0.57, 0.25, 0.42, 0.59))
            for x in [0.63, 0.75, 0.87] { p.addPath(box(x, 0.31, 0.06, 0.08, 0)); p.addPath(box(x, 0.70, 0.06, 0.08, 0)) }
            return p
        }
    }
}
