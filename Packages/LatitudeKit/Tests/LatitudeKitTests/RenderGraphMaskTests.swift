import XCTest
import Metal
import CoreGraphics
import simd
import ImageIO
import UniformTypeIdentifiers
@testable import LatitudeKit

/// Masks by brightness, colour and brush in the render graph (plan 7A, Task 3).
final class RenderGraphMaskTests: XCTestCase {
    private let day = StampDate(StampDate.gregorian.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 12))!)!
    /// FNV-1a 64 of the float bytes of `everyPixelTool` on `pattern`, seed 3, stamped `day`, as stored when bright hues were first held.
    private let everyToolHash: UInt64 = 0x4f327da47e883bcd

    func testNeutralMasksAreBitExact() async throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try image(300, 200, pattern)
        let r = everyPixelTool
        let plain = try graph.render(img, recipe: r, seed: 3, stamp: day)
        XCTAssertEqual(fnv(gpu.read(plain)), everyToolHash)
        let plainTiles = gpu.read(try graph.renderInTiles(img, recipe: r, asShot: .d65, grain: true, seed: 3, tile: 128, stamp: day))
        var colour = Mask(kind: .colour); colour.local.exposure = 1; colour.amount = 0
        var brush = Mask(kind: .brush); brush.invert = true
        for masks in [[Mask(kind: .brightness)], [colour], [brush]] {
            var m = r; m.masks = masks
            XCTAssertFalse(SpatialPass.needed(m))
            let new = try graph.render(img, recipe: m, seed: 3, stamp: day)
            XCTAssertEqual(new.width, plain.width); XCTAssertEqual(new.height, plain.height)
            XCTAssertEqual(gpu.read(new), gpu.read(plain), "\(masks[0].kind)")
            // In tiles of 128, so the bottom-right tile is partial (44 x 72).
            let tiles = try graph.renderInTiles(img, recipe: m, asShot: .d65, grain: true, seed: 3, tile: 128, stamp: day)
            XCTAssertEqual(gpu.read(tiles), plainTiles, "\(masks[0].kind)")
        }
        // Through the developer: the bottom-right partial tile is the plain tile.
        let (dev, id, url) = try await stored(width: 1300, height: 1100)
        var neutral = Recipe.neutral; neutral.masks = [Mask(kind: .brightness), colour, brush]
        let session = try await dev.session(id, recipe: neutral, source: .processed)
        let region = CGRect(x: 1024, y: 1024, width: 276, height: 76)
        let tile = gpu.read(try session.tile(region))
        let plainTile = gpu.read(try graph.render(try RawDecoder(gpu: gpu).decode(url, region: region), recipe: .neutral, frame: region,
                                                  seed: Developer.seed(for: id)))
        XCTAssertEqual(tile, plainTile)
    }

    func testBrightnessMaskSelectsHighlights() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), w = 300, h = 200
        let img = try image(w, h) { x, _ in SIMD3(repeating: x < 150 ? 0.02 : 2.0) }
        var base = Recipe.neutral; base.film.grain = 0
        var m = Mask(kind: .brightness); m.low = 0.5; m.high = 1; m.feather = 0.1; m.local.exposure = -1
        func render(_ masks: [Mask]) throws -> [Float] {
            var r = base; r.masks = masks
            return gpu.read(try graph.render(img, recipe: r, seed: 3))
        }
        let none = try render([]), on = try render([m])
        var inverted = m; inverted.invert = true
        let swapped = try render([inverted])
        var half = m; half.amount = 0.5
        let halfway = try render([half])
        // The plan asked for 20/255, but the same -1 stop as a global edit darkens 2.0 by 15.6/255 (the shoulder's white is
        // 1.44), and a full mask can do no more. 10/255 on both sides: the inverted mask darkens the left by 12.4/255.
        var leftDarkening: Float = .infinity
        for y in 0..<h { for x in 0..<w { for c in 0..<3 {
            let i = (y * w + x) * 4 + c
            if x >= 150 {
                XCTAssertGreaterThan(none[i] - on[i], 10.0 / 255, "\(x),\(y)")
                XCTAssertEqual(swapped[i], none[i], "\(x),\(y)")
                XCTAssertEqual(halfway[i], (on[i] + none[i]) / 2, accuracy: 1.0 / 255, "\(x),\(y)")
            } else {
                XCTAssertEqual(on[i], none[i], "\(x),\(y)")
                leftDarkening = min(leftDarkening, none[i] - swapped[i])
            }
        } } }
        print("inverted brightness mask, least darkening on the left: \(leftDarkening * 255)/255")
        XCTAssertGreaterThan(leftDarkening, 10.0 / 255)
    }

    func testColourMaskSelectsHue() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), w = 300, h = 200
        let img = try image(w, h) { x, _ in
            x < 100 ? SIMD3(1, 0.1, 0.1) : x < 200 ? SIMD3(0.1, 0.2, 1) : SIMD3(repeating: 0.5)
        }
        var base = Recipe.neutral; base.film.grain = 0
        let none = gpu.read(try graph.render(img, recipe: base, seed: 3))
        func lch(_ a: [Float], _ x: Int, _ y: Int) -> SIMD3<Float> {
            let i = (y * w + x) * 4
            return OKLab.lch(SIMD3(decode(a[i]), decode(a[i + 1]), decode(a[i + 2])))
        }
        var m = Mask(kind: .colour); m.hue = Double(lch(none, 150, 100).z); m.range = 20; m.feather = 0.5; m.local.saturation = -1
        var r = base; r.masks = [m]
        let on = gpu.read(try graph.render(img, recipe: r, seed: 3))
        for y in 0..<h { for x in 0..<w {
            if x >= 100 && x < 200 {
                XCTAssertLessThan(lch(on, x, y).y, 0.5 * lch(none, x, y).y, "\(x),\(y)")
            } else {
                for c in 0..<4 { XCTAssertEqual(on[(y * w + x) * 4 + c], none[(y * w + x) * 4 + c], "\(x),\(y)") }
            }
        } }
    }

    func testBrushMaskFollowsTheCrop() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try image(300, 200, pattern)
        var m = Mask(kind: .brush); m.local.exposure = 1
        m.strokes = [BrushStroke(points: [0.25, 0.25], radius: 0.05, feather: 0)]
        func centroid(_ crop: Crop?) throws -> SIMD2<Double> {
            var base = Recipe.neutral; base.film.grain = 0
            var g: CropGeometry?
            if let crop { base.crop = crop; g = CropGeometry(crop: crop, fullSize: img.fullSize) }
            var on = base; on.masks = [m]
            let a = try graph.render(img, recipe: base, seed: 3, geometry: g), b = try graph.render(img, recipe: on, seed: 3, geometry: g)
            let pa = gpu.read(a), pb = gpu.read(b), w = a.width
            var sum = SIMD2<Double>.zero, n = 0.0
            for y in 0..<a.height { for x in 0..<w {
                let i = (y * w + x) * 4
                guard (0..<3).contains(where: { pb[i + $0] != pa[i + $0] }) else { continue }
                sum += SIMD2(Double(x) + 0.5, Double(y) + 0.5); n += 1
            } }
            XCTAssertGreaterThan(n, 0)
            return sum / n
        }
        let turned = try centroid(Crop(quarterTurns: 1)), plain = try centroid(nil)
        print("brush centroid turned \(turned), plain \(plain)")
        XCTAssertLessThanOrEqual(simd_distance(turned, SIMD2(150, 75)), 2)
        XCTAssertLessThanOrEqual(simd_distance(plain, SIMD2(75, 50)), 2)
    }

    func testMaskTilesEqualTheWholeFrame() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try image(300, 200, pattern)
        var crop = Crop(aspect: .fourFive, quarterTurns: 1, straighten: 3)
        crop.rect = CropGeometry.centredRect(aspect: .fourFive, turned: false,
                                             transformedSize: CropGeometry(crop: crop, fullSize: img.fullSize).transformedSize)
        let g = CropGeometry(crop: crop, fullSize: img.fullSize)
        var r = Recipe.neutral; r.crop = crop; r.film.grain = 0.5
        r.effects = Effects(border: .white, dateStamp: true)
        r.masks = threeMasks
        let whole = try graph.render(img, recipe: r, seed: 3, geometry: g, stamp: day)
        let tiles = try graph.renderInTiles(img, recipe: r, asShot: .d65, grain: true, seed: 3, tile: 128, geometry: g, stamp: day)
        XCTAssertGreaterThan(whole.height, 128, "more than one row of tiles")
        XCTAssertEqual(tiles.width, whole.width); XCTAssertEqual(tiles.height, whole.height)
        var plain = r; plain.masks = []
        XCTAssertNotEqual(gpu.read(whole), gpu.read(try graph.render(img, recipe: plain, seed: 3, geometry: g, stamp: day)))
        XCTAssertEqual(gpu.read(tiles), gpu.read(whole))
    }

    /// As `testEditorMatchesTheExportOnATurnedStraightenedCrop`, with the three masks.
    func testEditorMatchesTheExportWithMasks() throws {
        let gpu = try GPU.shared(), w = 600, h = 400
        let img = try image(w, h) { x, y in
            let fx = Float(x), fy = Float(y)
            var v = SIMD3<Float>(0.1 + fx / 3000, 0.08 + fy / 3000, 0.06)
            for (cx, cy) in [(200, 150), (420, 250), (300, 300)] as [(Float, Float)] {
                v += SIMD3(repeating: 6 * exp(-((fx - cx) * (fx - cx) + (fy - cy) * (fy - cy)) / 200))
            }
            return v
        }
        let open = OpenNegative(image: img, asShot: .d65, seed: 3, stamp: day)
        let dev = try Developer(gpu: gpu, store: try NegativeStore(root: try temporaryDirectory()))
        var crop = Crop(aspect: .fourFive, quarterTurns: 1, flipped: true, straighten: 3)
        crop.rect = CropGeometry.centredRect(aspect: .fourFive, turned: false,
                                             transformedSize: CropGeometry(crop: crop, fullSize: img.fullSize).transformedSize)
        var r = Recipe.neutral; r.film.grain = 0; r.crop = crop
        r.effects = Effects(leak: 0.5, glow: 1, border: .black, dateStamp: true)
        r.masks = threeMasks
        let g = CropGeometry(crop: r.crop, fullSize: img.fullSize), box = g.uncropped().outputSize
        let cw = Int(box.width), ch = Int(box.height)
        let t = try gpu.texture(width: cw, height: ch), cb = try XCTUnwrap(gpu.developQueue.makeCommandBuffer())
        try dev.encode(open, recipe: r, into: t, on: cb, crop: false)
        cb.commit(); cb.waitUntilCompleted()
        let edited = gpu.read(t), cropped = try dev.render(open, recipe: r), out = gpu.read(cropped)
        let ow = cropped.width, oh = cropped.height
        let window = CGRect(x: g.crop.rect.minX * box.width, y: g.crop.rect.minY * box.height,
                            width: g.crop.rect.width * box.width, height: g.crop.rect.height * box.height)
        var sum: Float = 0, n = 0
        for y in 0..<oh { for x in 0..<ow {
            let cx = Int((window.minX + (Double(x) + 0.5) * window.width / Double(ow)).rounded(.down))
            let cy = Int((window.minY + (Double(y) + 0.5) * window.height / Double(oh)).rounded(.down))
            guard cx >= 0, cy >= 0, cx < cw, cy < ch else { continue }
            for c in 0..<3 { sum += abs(edited[(cy * cw + cx) * 4 + c] - out[(y * ow + x) * 4 + c]) }
            n += 3
        } }
        let mean = sum / Float(n)
        print("editor against export with masks, mean difference: \(mean * 255)/255")
        XCTAssertLessThanOrEqual(mean, 0.4 / 255)
    }

    func testAFullMaskEqualsTheSameGlobalEdit() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try image(300, 200, pattern)
        var base = Recipe.neutral; base.film.grain = 0.5; base.effects = Effects(border: .white, dateStamp: true)
        let local = LocalAdjustments(exposure: 0.6, contrast: 0.3, temperature: 0.5)
        var global = base; global.exposure = 0.6; global.contrast = 0.3; global.temperature = 1e6 / (1e6 / 6504 - 20)
        let want = gpu.read(try graph.render(img, recipe: global, seed: 3, stamp: day))
        var brush = Mask(kind: .brush); brush.invert = true; brush.local = local
        var bright = Mask(kind: .brightness); bright.low = 0; bright.high = 1; bright.local = local
        for m in [brush, bright] {
            var r = base; r.masks = [m]
            let got = gpu.read(try graph.render(img, recipe: r, seed: 3, stamp: day))
            XCTAssertLessThanOrEqual(zip(got, want).map { abs($0 - $1) }.max()!, 1.0 / 255, "\(m.kind)")
        }
    }

    func testMasksAreOrderFree() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try image(300, 200, pattern)
        var a = Mask(kind: .brightness); a.low = 0.3; a.local.exposure = 0.5
        var b = Mask(kind: .brightness); b.low = 0.4; b.high = 0.9; b.local = LocalAdjustments(contrast: 0.3, saturation: -0.5)
        func render(_ masks: [Mask]) throws -> [Float] {
            var r = Recipe.neutral; r.masks = masks
            return gpu.read(try graph.render(img, recipe: r, seed: 3))
        }
        let ab = try render([a, b]), ba = try render([b, a])
        XCTAssertNotEqual(ab, try render([]))
        XCTAssertLessThanOrEqual(zip(ab, ba).map { abs($0 - $1) }.max()!, 1.0 / 255)
    }

    func testOnlyTheFirstEightRender() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try image(300, 200, pattern)
        var eight: [Mask] = []
        for _ in 0..<8 { var m = Mask(kind: .brightness); m.local.exposure = 0.2; eight.append(m) }
        var ninth = Mask(kind: .brush); ninth.invert = true; ninth.local.exposure = 3
        var first = Recipe.neutral; first.masks = eight
        var all = first; all.masks.append(ninth)
        XCTAssertEqual(gpu.read(try graph.render(img, recipe: all, seed: 3)), gpu.read(try graph.render(img, recipe: first, seed: 3)))
    }

    func testAbsurdMasksRenderAsClamped() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try image(300, 200, pattern)
        var a = Mask(kind: .brightness); a.local.exposure = 1e300
        var b = Mask(kind: .colour); b.local.contrast = .nan; b.local.exposure = 0.5; b.range = -5; b.feather = .nan
        var c = Mask(kind: .brush); c.local.exposure = 1; c.strokes = [BrushStroke(points: [0.5, 0.5], radius: 1e9)]
        var absurd = Recipe.neutral; absurd.masks = [a, b, c]
        var clamped = absurd; clamped.masks = absurd.masks.map { $0.clamped() }
        let out = gpu.read(try graph.render(img, recipe: absurd, seed: 3, stamp: day))
        XCTAssertEqual(out, gpu.read(try graph.render(img, recipe: clamped, seed: 3, stamp: day)))
        XCTAssertTrue(out.allSatisfy(\.isFinite))
    }

    func testOverlayShowsTheChosenMask() throws {
        let gpu = try GPU.shared(), img = try image(300, 200, pattern)
        let open = OpenNegative(image: img, asShot: .d65, seed: 3, stamp: day)
        let dev = try Developer(gpu: gpu, store: try NegativeStore(root: try temporaryDirectory()))
        var m = Mask(kind: .brush); m.strokes = [BrushStroke(points: [0.5, 0.5])]
        var r = Recipe.neutral; r.masks = [m]
        func canvas(_ r: Recipe, show: UUID? = nil) throws -> [Float] {
            let t = try gpu.texture(width: 300, height: 200), cb = try XCTUnwrap(gpu.developQueue.makeCommandBuffer())
            try dev.encode(open, recipe: r, into: t, on: cb, crop: false, showMask: show)
            cb.commit(); cb.waitUntilCompleted()
            return gpu.read(t)
        }
        let plain = try canvas(.neutral), hidden = try canvas(r), shown = try canvas(r, show: m.id)
        XCTAssertEqual(hidden, plain)
        let centre = (100 * 300 + 150) * 4
        XCTAssertGreaterThan(shown[centre] - shown[centre + 1], 0.2)
        for (x, y) in [(90, 100), (210, 100), (150, 40), (150, 160)] {
            let i = (y * 300 + x) * 4
            XCTAssertEqual(Array(shown[i..<i + 4]), Array(plain[i..<i + 4]), "\(x),\(y)")
        }
    }

    // MARK: support

    /// Every per-pixel tool away from neutral, and the effects that draw on the picture.
    private var everyPixelTool: Recipe {
        var r = Recipe.neutral
        r.exposure = 0.5; r.contrast = 0.3; r.highlights = -0.4; r.shadows = 0.4; r.whites = 0.2; r.blacks = 0.1
        r.temperature = 5000; r.tint = 0.1; r.vibrance = 0.3; r.saturation = 0.2
        r.curve.all = [0, 0.3, 0.5, 0.7, 1]
        r.mixer[.red].hue = 0.2
        r.grade.midtones = GradeWheel(hue: 40, amount: 0.5)
        r.optics.vignette = -0.3
        r.effects = Effects(leak: 0.3, dust: 0.3, border: .black, dateStamp: true)
        r.film.grain = 0.5
        return r
    }

    // MARK: Detail inside a mask (Task 4)

    func testDetailMaskSharpensOnlyInside() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try image(300, 200, pattern), w = 300, h = 200
        var base = Recipe.neutral; base.film.grain = 0
        var m = Mask(kind: .brush); m.local.clarity = 1; m.local.texture = 1
        m.strokes = [BrushStroke(points: [0.1, 0.1, 0.1, 0.9], radius: 0.2, feather: 0)]
        var on = base; on.masks = [m]
        let none = gpu.read(try graph.render(img, recipe: base, seed: 3)), masked = gpu.read(try graph.render(img, recipe: on, seed: 3))
        var inside: Float = 0, outside: Float = 0
        for y in 0..<h { for x in 0..<w { for c in 0..<3 {
            let i = (y * w + x) * 4 + c, d = abs(masked[i] - none[i])
            if x < w / 6 { inside = max(inside, d) }
            if x >= w / 2 { outside = max(outside, d) }
        } } }
        print("detail mask: largest change inside \(inside * 255)/255, outside \(outside * 255)/255")
        XCTAssertGreaterThan(inside, 2.0 / 255)
        XCTAssertLessThanOrEqual(outside, 1.0 / 255)
    }

    func testDetailMaskHaloIsBounded() {
        let size = CGSize(width: 4000, height: 3000), edge = 4000.0
        var base = Recipe.neutral; base.detail.sharpen = 0.5
        func halo(_ clarity: Double) -> Int {
            var m = Mask(kind: .brush); m.local.clarity = clarity
            var r = base; r.masks = [m]
            return SpatialPass.halo(r, fullSize: size)
        }
        XCTAssertEqual(halo(1e300), halo(1))
        XCTAssertEqual(halo(.nan), SpatialPass.halo(base, fullSize: size))
        XCTAssertGreaterThan(halo(1), SpatialPass.halo(base, fullSize: size))
        for c in [1e300, .nan, 1, -.infinity] { XCTAssertLessThanOrEqual(halo(c), Int(ceil(0.03 * edge)) + 4 + 7, "\(c)") }
    }

    func testDetailMaskTilesMatchTheWholeFrame() async throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try image(300, 200, pattern)
        var crop = Crop(aspect: .fourFive, quarterTurns: 1, straighten: 3)
        crop.rect = CropGeometry.centredRect(aspect: .fourFive, turned: false,
                                             transformedSize: CropGeometry(crop: crop, fullSize: img.fullSize).transformedSize)
        let g = CropGeometry(crop: crop, fullSize: img.fullSize)
        var r = Recipe.neutral; r.crop = crop; r.film.grain = 0.5
        r.effects = Effects(border: .white, dateStamp: true)
        r.masks = threeMasks; r.masks[2].local.clarity = 0.5
        let whole = try graph.render(img, recipe: r, seed: 3, geometry: g, stamp: day)
        let tiles = try graph.renderInTiles(img, recipe: r, asShot: .d65, grain: true, seed: 3, tile: 128, geometry: g, stamp: day)
        XCTAssertEqual(tiles.width, whole.width); XCTAssertEqual(tiles.height, whole.height)
        XCTAssertGreaterThan(whole.height, 128, "more than one row of tiles"); XCTAssertNotEqual(whole.height % 128, 0, "a partial tile")
        XCTAssertLessThanOrEqual(maxDiff(gpu.read(tiles), gpu.read(whole)), 2.0 / 255)

        // Through the developer: the bottom-right partial tile matches the same pixels of the whole frame.
        let (dev, id, url) = try await stored(width: 1300, height: 1100)
        var brush = Mask(kind: .brush); brush.local.clarity = 0.5
        brush.strokes = [BrushStroke(points: [0.8, 0.97, 0.99, 0.97], radius: 0.1)]
        var recipe = Recipe.neutral; recipe.masks = [brush]
        let session = try await dev.session(id, recipe: recipe, source: .processed)
        let region = CGRect(x: 1024, y: 1024, width: 276, height: 76)
        let tile = gpu.read(try session.tile(region))
        let full = try graph.render(try RawDecoder(gpu: gpu).decode(url, region: CGRect(x: 0, y: 0, width: 1300, height: 1100)),
                                    recipe: recipe, seed: Developer.seed(for: id))
        let same = gpu.read(try graph.crop(full, to: MTLRegionMake2D(1024, 1024, 276, 76)))
        var plain = recipe; plain.masks = []
        let unmasked = gpu.read(try graph.crop(try graph.render(try RawDecoder(gpu: gpu).decode(url, region: CGRect(x: 0, y: 0, width: 1300, height: 1100)),
                                                                recipe: plain, seed: Developer.seed(for: id)), to: MTLRegionMake2D(1024, 1024, 276, 76)))
        XCTAssertGreaterThan(maxDiff(same, unmasked), 2.0 / 255, "the mask reaches the tile")
        XCTAssertLessThanOrEqual(maxDiff(tile, same), 2.0 / 255)
    }

    func testDetailMasksShareTheirWorkingTextures() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), w = 2048, h = 1536
        let img = try image(w, h, pattern), frame = w * h * 8
        var base = Recipe.neutral; base.detail.clarity = 0.3
        var m = Mask(kind: .brush); m.local.sharpen = 0.5; m.local.clarity = 0.5; m.local.texture = 0.5; m.local.dehaze = 0.5
        m.strokes = [BrushStroke(points: [0.5, 0.5], radius: 0.2)]
        func made(_ n: Int) throws -> Int {
            var r = base; r.masks = Array(repeating: m, count: n).map { var c = $0; c.id = UUID(); return c }
            gpu.resetBytesMade()
            _ = try graph.render(img, recipe: r, seed: 3)
            return gpu.bytesMade
        }
        let none = try made(0), one = try made(1), eight = try made(8)
        print("working textures at \(w) x \(h): none \(none / frame) frames (\(none >> 20) MB), 1 Detail mask \(one / frame) frames (\(one >> 20) MB), 8 Detail masks \(eight / frame) frames (\(eight >> 20) MB)")
        // Every extra Detail mask costs one frame-sized texture, its own output, and no more.
        XCTAssertLessThanOrEqual(eight - one, 7 * frame)
    }

    func testAMaskWithoutDetailNeedsNoPrePass() {
        var m = Mask(kind: .brush); m.local.exposure = 1
        var r = Recipe.neutral; r.masks = [m]
        XCTAssertFalse(SpatialPass.needed(r))
        m.local.sharpen = 0.3; r.masks = [m]
        XCTAssertTrue(SpatialPass.needed(r))
    }

    private func maxDiff(_ a: [Float], _ b: [Float]) -> Float {
        a.count == b.count ? zip(a, b).map { abs($0 - $1) }.max() ?? 0 : .infinity
    }

    /// A brightness, a colour and a brush mask, each +0.7 stops.
    private var threeMasks: [Mask] {
        var bright = Mask(kind: .brightness); bright.low = 0.4
        var colour = Mask(kind: .colour); colour.hue = 264
        var brush = Mask(kind: .brush); brush.strokes = [BrushStroke(points: [0.98, 0.5], radius: 0.05)]
        return [bright, colour, brush].map { var m = $0; m.local.exposure = 0.7; return m }
    }

    private func decode(_ v: Float) -> Float { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }

    private func fnv(_ a: [Float]) -> UInt64 {
        a.withUnsafeBytes { $0.reduce(0xcbf2_9ce4_8422_2325 as UInt64) { ($0 ^ UInt64($1)) &* 0x0000_0100_0000_01b3 } }
    }

    private func image(_ w: Int, _ h: Int, _ f: (Int, Int) -> SIMD3<Float>) throws -> LinearImage {
        let gpu = try GPU.shared(), t = try gpu.texture(width: w, height: h)
        var px = [Float16](repeating: 1, count: w * h * 4)
        for y in 0..<h { for x in 0..<w {
            let c = f(x, y), i = (y * w + x) * 4
            px[i] = Float16(c.x); px[i+1] = Float16(c.y); px[i+2] = Float16(c.z)
        } }
        px.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8) }
        return LinearImage(texture: t, fullSize: CGSize(width: w, height: h))
    }

    /// The 6C test pattern: edges and gradients.
    private func pattern(_ x: Int, _ y: Int) -> SIMD3<Float> {
        let edge: Float = (x / 37 + y / 23) % 2 == 0 ? 0.5 : 0.12, ramp = Float(x % 101) / 400
        return SIMD3(edge + ramp, edge * 0.8 + Float(y % 53) / 300, edge * 0.6 + 0.02)
    }

    /// A processed negative of the pattern, shot today, as a 16-bit TIFF so it reads back as written.
    private func stored(width: Int, height: Int) async throws -> (Developer, UUID, URL) {
        let gpu = try GPU.shared(), store = try NegativeStore(root: try temporaryDirectory()), dir = try temporaryDirectory()
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let px = ctx.data!.assumingMemoryBound(to: UInt8.self)
        for y in 0..<height { for x in 0..<width {
            let c = pattern(x, y), i = (y * width + x) * 4
            px[i] = UInt8(min(c.x, 1) * 255); px[i + 1] = UInt8(min(c.y, 1) * 255); px[i + 2] = UInt8(min(c.z, 1) * 255)
        } }
        let src = dir.appendingPathComponent("p.tiff")
        let dest = CGImageDestinationCreateWithURL(src as CFURL, UTType.tiff.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: src])
        return (try Developer(gpu: gpu, store: store), n.id, try await store.url(for: .processed, of: n.id))
    }
}
