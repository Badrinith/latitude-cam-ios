import CoreImage
import Foundation
import ImageIO
import LatitudeKit
import UniformTypeIdentifiers

/// The guide's own photograph, drawn once and kept apart from the person's rolls, developed by the real engine for its editing examples.
actor Studio {
    static let shared = Studio()
    static let size = CGSize(width: 720, height: 480)
    /// Specks in the sky, and a crumb on the water: x, y and radius as shares of the picture (the radius of its long side).
    static let specks = [SIMD3(0.18, 0.16, 0.008), SIMD3(0.47, 0.1, 0.006), SIMD3(0.84, 0.24, 0.009)], crumb = SIMD3(0.56, 0.86, 0.014)

    private var opened: [Bool: (developer: Developer, photo: OpenNegative)] = [:]
    private let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])

    /// Nil when it was no longer wanted by the time its turn came, or the engine could not start.
    func picture(_ recipe: Recipe, dusty: Bool) async -> CGImage? {
        guard !Task.isCancelled, let (developer, photo) = try? await open(dusty), !Task.isCancelled,
              let texture = try? developer.render(photo, recipe: recipe) else { return nil }
        return FrameImages.cgImage(texture, context)
    }

    private func open(_ dusty: Bool) async throws -> (developer: Developer, photo: OpenNegative) {
        if let o = opened[dusty] { return o }
        let root = URL.temporaryDirectory.appendingPathComponent("guide-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }       // once open it is in memory
        let store = try NegativeStore(root: root), file = root.appendingPathComponent("pond.heic")
        guard let to = CGImageDestinationCreateWithURL(file as CFURL, UTType.heic.identifier as CFString, 1, nil), let image = Self.draw(dusty: dusty) else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(to, image, nil)
        guard CGImageDestinationFinalize(to) else { throw CocoaError(.fileWriteUnknown) }
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: .now, recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: file])
        let developer = try Developer(gpu: GPU.shared(), store: store)
        let made = (developer, try await developer.open(n.id, source: .processed, longEdge: Int(Self.size.width)))
        opened[dusty] = made
        return made
    }

    /// An evening at the pond: sky, sun, hills, a red hut, pines, water and Gerald.
    static func draw(dusty: Bool) -> CGImage? {
        let w = size.width, h = size.height, space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let c = CGContext(data: nil, width: Int(w), height: Int(h), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.translateBy(x: 0, y: h); c.scaleBy(x: 1, y: -1)       // y runs down, as on a screen
        func rgb(_ v: SIMD3<Double>, _ a: Double = 1) -> CGColor { CGColor(colorSpace: space, components: [v.x, v.y, v.z, a])! }
        func shade(_ from: CGFloat, _ to: CGFloat, _ colours: [SIMD3<Double>]) {
            c.saveGState(); c.clip(to: CGRect(x: 0, y: from * h, width: w, height: (to - from) * h))
            c.drawLinearGradient(CGGradient(colorsSpace: space, colors: colours.map { rgb($0) } as CFArray, locations: nil)!, start: CGPoint(x: 0, y: from * h), end: CGPoint(x: 0, y: to * h), options: [])
            c.restoreGState()
        }
        func shape(_ colour: SIMD3<Double>, _ points: [(Double, Double)]) {
            c.setFillColor(rgb(colour)); c.move(to: CGPoint(x: points[0].0 * w, y: points[0].1 * h))
            for p in points.dropFirst() { c.addLine(to: CGPoint(x: p.0 * w, y: p.1 * h)) }
            c.closePath(); c.fillPath()
        }
        func dot(_ colour: SIMD3<Double>, _ x: Double, _ y: Double, _ r: Double, _ a: Double = 1) { c.setFillColor(rgb(colour, a)); c.fillEllipse(in: CGRect(x: x * w - r * w, y: y * h - r * w, width: 2 * r * w, height: 2 * r * w)) }
        shade(0, 0.62, [SIMD3(0.30, 0.49, 0.72), SIMD3(0.62, 0.68, 0.76), SIMD3(0.95, 0.76, 0.56)])
        c.saveGState(); c.setAlpha(0.5); c.beginTransparencyLayer(auxiliaryInfo: nil)      // clouds, each one piece
        for (x, y, r) in [(0.17, 0.31, 0.026), (0.2, 0.3, 0.036), (0.25, 0.28, 0.046), (0.3, 0.3, 0.032), (0.33, 0.315, 0.02), (0.88, 0.14, 0.024), (0.92, 0.13, 0.034), (0.95, 0.145, 0.02)] { dot(SIMD3(0.97, 0.93, 0.91), x, y, r) }
        c.endTransparencyLayer(); c.restoreGState()
        for i in 0..<6 { dot(SIMD3(1, 0.86, 0.6), 0.68, 0.4, 0.09 - Double(i) * 0.011, 0.12) }
        dot(SIMD3(1, 0.97, 0.86), 0.68, 0.4, 0.034)
        shape(SIMD3(0.45, 0.47, 0.58), [(0, 0.5), (0.14, 0.36), (0.26, 0.46), (0.4, 0.27), (0.54, 0.45), (0.66, 0.38), (0.82, 0.5), (1, 0.4), (1, 0.66), (0, 0.66)])
        shape(SIMD3(0.90, 0.89, 0.90), [(0.4, 0.27), (0.44, 0.322), (0.415, 0.335), (0.395, 0.32), (0.368, 0.335), (0.36, 0.32)])
        shape(SIMD3(0.27, 0.40, 0.25), [(0, 0.57), (0.2, 0.53), (0.45, 0.58), (0.7, 0.54), (1, 0.58), (1, 0.66), (0, 0.66)])
        for (x, s) in [(0.06, 1.0), (0.115, 0.75), (0.17, 0.9), (0.93, 1.05), (0.975, 0.8)] {
            for k in 0..<3 { let y = 0.6 - 0.05 * Double(k) * s, r = (0.032 - 0.007 * Double(k)) * s; shape(SIMD3(0.12, 0.25, 0.17), [(x - r, y), (x, y - 0.09 * s), (x + r, y)]) }
        }
        shape(SIMD3(0.72, 0.17, 0.13), [(0.74, 0.6), (0.74, 0.52), (0.86, 0.52), (0.86, 0.6)])
        shape(SIMD3(0.24, 0.17, 0.16), [(0.725, 0.525), (0.8, 0.455), (0.875, 0.525)])
        shape(SIMD3(1, 0.86, 0.5), [(0.765, 0.575), (0.765, 0.545), (0.785, 0.545), (0.785, 0.575)])
        shade(0.62, 1, [SIMD3(0.78, 0.68, 0.58), SIMD3(0.36, 0.52, 0.58), SIMD3(0.12, 0.26, 0.34)])
        c.setLineCap(.round)
        for i in 0..<34 {      // light lying on the water
            let x = Double((i * 137) % 100) / 100, y = 0.65 + 0.34 * Double((i * 61) % 100) / 100, long = 0.012 + (y - 0.62) * 0.09
            c.setStrokeColor(rgb(SIMD3(0.95, 0.86, 0.74), 0.16 + (abs(x - 0.68) < 0.12 ? 0.3 : 0))); c.setLineWidth(1 + (y - 0.62) * 4)
            c.move(to: CGPoint(x: (x - long) * w, y: y * h)); c.addLine(to: CGPoint(x: (x + long) * w, y: y * h)); c.strokePath()
        }
        let box = Gerald.box(in: size)
        c.setFillColor(rgb(SIMD3(0.10, 0.2, 0.26), 0.45)); c.fillEllipse(in: CGRect(x: box.minX - 4, y: box.maxY - box.height * 0.14, width: box.width + 8, height: box.height * 0.2))
        Gerald.draw(c, in: box) { rgb($0) }
        if dusty {
            for s in specks { dot(SIMD3(0.16, 0.16, 0.18), s.x, s.y, s.z) }
            dot(SIMD3(0.86, 0.72, 0.48), crumb.x, crumb.y, crumb.z)
        }
        return c.makeImage()
    }
}
