#if DEBUG
import CoreGraphics
import Foundation
import ImageIO
import LatitudeKit
import SwiftUI
import UniformTypeIdentifiers

/// LAT2_SCREEN=gallery (debug builds): the gallery over a temporary darkroom of drawn test cards, for simulator screenshots.
/// LAT2_SCREEN=settings: the settings over the same darkroom, as an iPhone without ProRAW.
/// LAT2_SCREEN=editor: the editor on the darkroom's first frame.
/// LAT2_SCREEN=firstrun: the first-run screen (set in Latitude2App).
struct GalleryDemo: View {
    var settings = false
    var editor = false
    @State private var parts: (GalleryModel, FrameImages, Darkroom, Negative)?
    @State private var hand = Preferences.hand
    private static let sheet = ProcessInfo.processInfo.environment["LAT2_SHEET"]     // negative or export: that sheet on the first frame

    var body: some View {
        ZStack {
            GalleryStyle.background.ignoresSafeArea()
            if let (model, _, darkroom, first) = parts, let sheet = Self.sheet {
                // LAT2_SHEET=negative | export (with LAT2_SCREEN=gallery): that sheet on the darkroom's first frame.
                if sheet == "negative" {
                    NavigationStack { NegativeSheet(model: model, id: first.id) }.task { await model.follow() }
                } else {
                    Color.clear.sheet(isPresented: .constant(true)) {
                        ExportSheet(model: ExportModel(darkroom: darkroom, rollTitle: "Roll 04", frames: [.init(negative: first, number: 12)]))
                            .presentationDetents([.large])
                    }
                }
            } else if let (_, images, darkroom, first) = parts, editor {
                EditorScreen(negative: first, darkroom: darkroom, images: images, onClose: {})
                    .onAppear { OrientationPolicy.pageIsUp = true }          // turns with the phone, as it does over the camera
            } else if let (model, _, _, _) = parts, settings {
                SettingsScreen(gallery: model, capture: nil, abilities: StillAbilities(sensorRAW: true, proRAW: false), hand: $hand, onClose: {})
            } else if let (model, images, darkroom, _) = parts {
                GalleryScreen(model: model, images: images, darkroom: darkroom, onClose: {})
            }
        }
        .task { parts = try? await Self.make() }
    }

    private static func make() async throws -> (GalleryModel, FrameImages, Darkroom, Negative) {
        let root = URL.temporaryDirectory.appendingPathComponent("GalleryDemo-\(UUID().uuidString)", isDirectory: true)
        let library = MemoryPhotoLibrary()
        let darkroom = try Darkroom(root: root, library: library)
        let images = FrameImages(developer: darkroom.developer, store: darkroom.store, cacheFolder: root.appendingPathComponent("cache"), matteMaker: darkroom.matteMaker)
        let now = Date()
        var first: Negative?
        // LAT2_DEMO_STOCKS=older:newer are the two rolls' films.
        let stocks = (ProcessInfo.processInfo.environment["LAT2_DEMO_STOCKS"] ?? "neutral-200:neutral-200").split(separator: ":").map(String.init)
        let older = try await darkroom.rolls.startNew(stockID: stocks[0], length: nil, at: now.addingTimeInterval(-86_400 * 9))
        let newer = try await darkroom.rolls.startNew(stockID: stocks[1], length: nil, at: now.addingTimeInterval(-3_600))
        // LAT2_DEMO_PHOTOS=/a.jpg:/b.jpg on this Mac are the pictures in place of the drawn cards, for App Store screenshots.
        let photos = (ProcessInfo.processInfo.environment["LAT2_DEMO_PHOTOS"] ?? "").split(separator: ":").map { URL(filePath: String($0)) }
        for i in 0..<(photos.isEmpty ? 14 : 16) {
            let roll = i < 4 ? older : newer
            let shotAt = roll.startedAt.addingTimeInterval(Double(i) * 60)
            let card = try testCard(i, landscape: i == 9, photo: photos.isEmpty ? nil : photos[i % photos.count], in: URL.temporaryDirectory)
            let asset = photos.isEmpty && i % 5 == 3 ? nil : try await library.save(photo: card, raw: nil, shotAt: shotAt)
            var look = Recipe.neutral; look.film.stockID = roll.stockID
            var n = Negative(id: UUID(), rollID: roll.id, shotAt: shotAt, recipe: look, layers: [.processed],
                             processed: true, photosAssetID: asset)
            n.place = Place(latitude: 51.47788, longitude: -0.00147, at: shotAt)
            try await darkroom.store.add(n, files: [.processed: card], moving: true)
            first = first ?? n
        }
        // LAT2_CLIPS=/a.mov:/b.mov on this Mac become the clips, the first the oldest.
        for path in (ProcessInfo.processInfo.environment["LAT2_CLIPS"] ?? "").split(separator: ":") { try? await library.save(video: URL(filePath: String(path))) }
        guard let first else { throw CocoaError(.fileNoSuchFile) }
        // A few recipes for the recipes sheet; the first is the frame's own look, so it shows as applied.
        // The last two as if sent by someone, for the Shared chip.
        for (name, stock, ev, shared) in [("Late shift", "neutral-200", 0.0, false), ("Harbour morning", "harvest-200", 0.3, false),
                                          ("Lisbon trams", "glacier-100", -0.3, true), ("Grandma's kitchen", "canyon-50", 0.2, true)] {
            var r = first.recipe; r.film.stockID = stock; r.exposure = ev
            try? darkroom.shelf.save(name, r, shared: shared)
        }
        return (GalleryModel(darkroom: darkroom, images: images), images, darkroom, first)
    }

    /// A gradient sky over a darker ground with a sun, its hue turned by `i`, so each frame is told apart at a glance.
    private static func testCard(_ i: Int, landscape: Bool, photo: URL?, in dir: URL) throws -> URL {
        let (w, h) = landscape ? (800, 600) : (600, 800)
        let cs = CGColorSpace(name: CGColorSpace.displayP3)!
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw CocoaError(.fileWriteUnknown) }
        func colour(_ hue: Double, _ s: Double, _ b: Double) -> CGColor {
            let c = Color(hue: hue.truncatingRemainder(dividingBy: 1), saturation: s, brightness: b).resolve(in: .init())
            return CGColor(colorSpace: cs, components: [CGFloat(c.red), CGFloat(c.green), CGFloat(c.blue), 1])!
        }
        let hue = Double(i) * 0.137, grey = i % 7 == 5
        let sat = grey ? 0 : 0.55
        let sky = CGGradient(colorsSpace: cs, colors: [colour(hue, sat, 0.85), colour(hue + 0.08, sat * 0.7, 0.45)] as CFArray,
                             locations: [0, 1])!
        // Core Graphics counts y from the bottom: the sky runs down from the top edge to the horizon.
        let horizon = CGFloat(h) * (0.3 + 0.25 * CGFloat(i % 3) / 2)
        ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: CGFloat(h)), end: CGPoint(x: 0, y: horizon), options: [])
        ctx.setFillColor(colour(hue + 0.5, sat * 0.6, 0.22))
        ctx.fill(CGRect(x: 0, y: 0, width: CGFloat(w), height: horizon))
        ctx.setFillColor(colour(0.12, grey ? 0 : 0.35, 0.98))
        let r = CGFloat(min(w, h)) * 0.11
        ctx.fillEllipse(in: CGRect(x: CGFloat(w) * (0.2 + 0.06 * CGFloat(i % 10)) - r, y: horizon + CGFloat(h) * 0.18, width: r * 2, height: r * 2))
        let url = dir.appendingPathComponent("card-\(i)-\(UUID().uuidString).heic")
        let picture = photo.flatMap { CGImageSourceCreateWithURL($0 as CFURL, nil) }.flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
        guard let image = picture ?? ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.heic.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(dest, image, [kCGImagePropertyExifDictionary: [
            kCGImagePropertyExifExposureTime: 1.0 / 125, kCGImagePropertyExifFNumber: 1.8, kCGImagePropertyExifISOSpeedRatings: [100], kCGImagePropertyExifExposureBiasValue: 0.3,
            kCGImagePropertyExifLensModel: "iPhone 18 Pro Max back triple camera 6.765mm f/1.78"], kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "iPhone 18 Pro Max"]] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
        return url
    }
}
#endif
