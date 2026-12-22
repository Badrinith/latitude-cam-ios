import LatitudeKit
import SwiftUI

/// The rubber duck who models for the tour and the guide.
enum Gerald {
    /// Where he floats in the scene's picture (his middle), and how wide he is, as shares of its sides.
    static let place = CGPoint(x: 0.34, y: 0.8), width = 0.15

    /// Drawn into `box` with y running down; `colour` turns a display colour into the one to paint, as a film would show it.
    static func draw(_ c: CGContext, in box: CGRect, colour: (SIMD3<Double>) -> CGColor) {
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: box.minX + x * box.width, y: box.minY + y * box.height) }
        func fill(_ rgb: SIMD3<Double>, _ path: (CGMutablePath) -> Void) {
            let made = CGMutablePath(); path(made)
            c.setFillColor(colour(rgb)); c.addPath(made); c.fillPath()
        }
        func circle(_ m: CGMutablePath, _ x: Double, _ y: Double, _ r: Double) { m.addEllipse(in: CGRect(x: box.minX + (x - r) * box.width, y: box.minY + (y - r) * box.height, width: 2 * r * box.width, height: 2 * r * box.height)) }
        let yellow = SIMD3(0.98, 0.79, 0.16)
        fill(SIMD3(0.93, 0.45, 0.10)) {      // the bill
            $0.move(to: p(0.76, 0.22)); $0.addCurve(to: p(1, 0.31), control1: p(0.9, 0.22), control2: p(0.98, 0.26))
            $0.addCurve(to: p(0.76, 0.38), control1: p(0.95, 0.38), control2: p(0.86, 0.4)); $0.closeSubpath()
        }
        fill(yellow) {
            $0.move(to: p(0.03, 0.46)); $0.addCurve(to: p(0.36, 0.56), control1: p(0.13, 0.6), control2: p(0.26, 0.61))
            $0.addCurve(to: p(0.48, 0.36), control1: p(0.47, 0.52), control2: p(0.49, 0.46)); $0.addLine(to: p(0.78, 0.4))
            $0.addCurve(to: p(0.92, 0.7), control1: p(0.79, 0.53), control2: p(0.94, 0.55)); $0.addCurve(to: p(0.54, 0.97), control1: p(0.9, 0.89), control2: p(0.74, 0.97))
            $0.addCurve(to: p(0.03, 0.46), control1: p(0.22, 0.97), control2: p(0.04, 0.78)); $0.closeSubpath()
        }
        fill(yellow) { circle($0, 0.62, 0.26, 0.21) }
        fill(SIMD3(0.88, 0.62, 0.08)) {      // the wing
            $0.move(to: p(0.27, 0.66)); $0.addCurve(to: p(0.67, 0.68), control1: p(0.4, 0.6), control2: p(0.58, 0.61))
            $0.addCurve(to: p(0.27, 0.66), control1: p(0.6, 0.87), control2: p(0.34, 0.88)); $0.closeSubpath()
        }
        fill(SIMD3(0.08, 0.07, 0.06)) { circle($0, 0.69, 0.21, 0.036) }
        fill(SIMD3(1, 1, 1)) { circle($0, 0.702, 0.197, 0.012) }
    }

    /// The box he fills in a picture of `size`.
    static func box(in size: CGSize) -> CGRect {
        let w = width * size.width
        return CGRect(x: place.x * size.width - w / 2, y: place.y * size.height - w / 2, width: w, height: w)
    }
}

/// Gerald by himself, as a film draws him.
struct Duck: View {
    var stock = FilmStock.stock(id: "harvest-200")
    var body: some View {
        Canvas { ctx, size in ctx.withCGContext { c in Gerald.draw(c, in: CGRect(origin: .zero, size: size)) { UIColor(FilmSwatch.look($0, stock)).cgColor } } }
            .aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
    }
}

/// The film's swatch with Gerald on its water: the picture the tour takes.
struct Pond: View {
    let film: String
    var body: some View {
        let stock = FilmStock.stock(id: film)
        FilmSwatch(stock: stock).overlay {
            Canvas { ctx, size in
                let box = Gerald.box(in: size)
                ctx.fill(Path(ellipseIn: CGRect(x: box.minX - box.width * 0.12, y: box.maxY - box.height * 0.16, width: box.width * 1.2, height: box.height * 0.2)), with: .color(FilmSwatch.look(SIMD3(0.72, 0.78, 0.76), stock).opacity(0.55)))
                ctx.withCGContext { c in Gerald.draw(c, in: box) { UIColor(FilmSwatch.look($0, stock)).cgColor } }
            }
        }
        .accessibilityHidden(true)
    }
}
