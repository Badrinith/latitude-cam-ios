import XCTest
import simd
@testable import LatitudeKit

final class MaskTests: XCTestCase {
    private let film = #""film":{"stockID":"neutral-200","strength":1,"grain":0.18,"grainSize":0.4}"#
    private let id = "6F1C2A3B-0000-4000-8000-000000000001"
    private func recipe(_ masks: String, version: Int = 11) throws -> Recipe {
        try Recipe(data: Data(#"{"version":\#(version),\#(film),"exposure":0,"masks":\#(masks)}"#.utf8))
    }
    private func mask(_ fields: String) -> String { #"[{"id":"\#(id)","kind":"brush"\#(fields)}]"# }

    private func everyField(_ kind: MaskKind) -> Mask {
        var m = Mask(kind: kind)
        m.invert = true; m.amount = 0.4; m.low = 0.2; m.high = 0.7; m.feather = 0.1; m.hue = 30; m.range = 12
        m.strokes = [BrushStroke(points: [0.1, 0.2, 0.3, 0.4], radius: 0.08, feather: 0.2, flow: 0.6),
                     BrushStroke(points: [0.5, 0.5], radius: 0.02, feather: 0.9, flow: 0.3, erase: true)]
        m.local = LocalAdjustments(exposure: 0.5, contrast: 0.1, highlights: -0.2, shadows: 0.3, whites: 0.4, blacks: -0.5,
                                   temperature: 0.6, tint: -0.7, vibrance: 0.8, saturation: -0.9,
                                   curve: ToneCurves(all: [0, 0.3, 0.5, 0.7, 1], red: [0, 0.2, 0.5, 0.8, 1],
                                                     green: ToneCurves.identity, blue: ToneCurves.identity),
                                   sharpen: 0.25, clarity: 0.35, texture: -0.45, dehaze: 0.55)
        return m
    }

    func testNoMasksRoundTrip() throws {
        XCTAssertTrue(Recipe.neutral.masks.isEmpty)
        XCTAssertTrue(try Recipe(data: Data(#"{"version":7,\#(film),"exposure":0}"#.utf8)).masks.isEmpty)
        XCTAssertEqual(RecipeFormat.version, 11)
        XCTAssertEqual(Recipe.neutral.version, 11)
    }

    func testMasksRoundTrip() throws {
        var r = Recipe.neutral
        r.masks = MaskKind.allCases.map(everyField)
        let bytes = try r.encoded()
        let back = try Recipe(data: bytes)
        XCTAssertEqual(back, r)
        XCTAssertEqual(try back.encoded(), bytes)
        XCTAssertEqual(MaskKind.allCases.map(\.title), ["Brightness", "Colour", "Brush", "Subject", "Depth", "Gradient", "Oval"])
    }

    func testSubjectAndDepthRoundTrip() throws {
        var r = Recipe.neutral
        var subject = everyField(.subject), depth = Mask.newDepth()
        subject.unknown = ["later": .array([.number(1)])]; depth.unknown = ["later": .array([.number(2)])]
        r.masks = [subject, depth]
        XCTAssertEqual(depth.low, 0.5); XCTAssertEqual(depth.high, 1)
        let bytes = try r.encoded(), back = try Recipe(data: bytes)
        XCTAssertEqual(back, r)
        XCTAssertEqual(try back.encoded(), bytes)
        XCTAssertEqual(back.masks.map(\.kind), [.subject, .depth])
        XCTAssertEqual(MaskKind.allCases.filter(\.carriesWithLook), [.brightness, .colour, .subject, .depth])
        XCTAssertThrowsError(try recipe(#"[{"id":"\#(id)","kind":"sky"}]"#))
    }

    func testUnknownMaskFieldsSurvive() throws {
        let json = mask(#","later":[1],"local":{"later":[1],"curve":{"all":[0,0.25,0.5,0.75,1],"red":[0,0.25,0.5,0.75,1],"green":[0,0.25,0.5,0.75,1],"blue":[0,0.25,0.5,0.75,1],"later":[1]}},"strokes":[{"points":[0.1,0.2],"later":[1]}]"#)
        let r = try recipe(json)
        let o = try JSONSerialization.jsonObject(with: r.encoded()) as! [String: Any]
        let m = (o["masks"] as! [[String: Any]])[0]
        XCTAssertEqual(m["later"] as? [Int], [1])
        let local = m["local"] as! [String: Any]
        XCTAssertEqual(local["later"] as? [Int], [1])
        XCTAssertEqual((local["curve"] as! [String: Any])["later"] as? [Int], [1])
        XCTAssertEqual((m["strokes"] as! [[String: Any]])[0]["later"] as? [Int], [1])
        XCTAssertEqual(try Recipe(data: r.encoded()), r)
    }

    func testMistypedMasksAreNotARecipe() {
        let bad = [
            #"{}"#,
            #"[{"id":"\#(id)","kind":"sky"}]"#,
            #"[{"id":5,"kind":"brush"}]"#,
            #"[{"id":"x","kind":"brush"}]"#,
            mask(#","invert":"yes""#),
            mask(#","strokes":[{"points":[0.1]}]"#),
            mask(#","strokes":[1]"#),
            mask(#","local":{"exposure":"x"}"#),
            #"[{"kind":"brush"}]"#,
            #"[{"id":"\#(id)"}]"#,
            #"[{"id":"\#(id)","kind":"brush"},{"id":"\#(id)","kind":"colour"}]"#,
        ]
        for m in bad {
            XCTAssertThrowsError(try recipe(m), m) { XCTAssertEqual($0 as? RecipeError, .notARecipe) }
            XCTAssertThrowsError(try recipe(m, version: 12), m) { XCTAssertEqual($0 as? RecipeError, .fromTheFuture(version: 12)) }
        }
    }

    func testAbsurdMasksClamp() throws {
        let m = try recipe(mask(#","amount":1e300,"low":-1e9,"range":1e300,"strokes":[{"points":[0.1,0.2],"radius":1e300}],"local":{"exposure":1e300}"#)).masks[0].clamped()
        XCTAssertEqual(m.amount, 1); XCTAssertEqual(m.low, 0); XCTAssertEqual(m.range, 90)
        XCTAssertEqual(m.strokes[0].radius, 0.25); XCTAssertEqual(m.local.exposure, 3)

        var n = Mask(kind: .brush)
        n.amount = .nan; n.hue = .infinity
        n.strokes = [BrushStroke(points: [.nan, 0.5, 0.2, 0.2])]
        let c = n.clamped()
        XCTAssertEqual(c.amount, 1); XCTAssertEqual(c.hue, 220); XCTAssertEqual(c.strokes[0].points, [0.2, 0.2])

        var s = Mask(kind: .brightness)
        s.low = 0.8; s.high = 0.2
        XCTAssertEqual(s.clamped().low, 0.2); XCTAssertEqual(s.clamped().high, 0.8)
    }

    func testMaskNeutrality() {
        for kind in MaskKind.allCases { XCTAssertTrue(Mask(kind: kind).isNeutral) }
        var m = Mask(kind: .colour)
        m.local.exposure = 0.1
        XCTAssertFalse(m.isNeutral)
        m.amount = 0
        XCTAssertTrue(m.isNeutral)
        var c = Mask(kind: .brightness)
        c.local.curve.all = [0, 0.3, 0.5, 0.75, 1]
        XCTAssertFalse(c.isNeutral)
    }

    func testApplyingAddsTheDeltas() {
        var base = Recipe.neutral
        base.exposure = 0.5; base.contrast = 0.8; base.temperature = nil; base.tint = 0.9; base.detail.clarity = 0.2
        var m = Mask(kind: .brush)
        m.local.exposure = 1; m.local.contrast = 0.5; m.local.temperature = 1; m.local.tint = 0.5
        m.local.clarity = -0.5; m.local.sharpen = 0.3
        base.masks = [m]
        let asShot = WhitePoint(xy: WhiteBalance.locus(5000), kelvin: 5000)
        let r = base.applying(m, asShot: asShot)
        XCTAssertEqual(r.exposure, 1.5)
        XCTAssertEqual(r.contrast, 1)
        XCTAssertEqual(r.temperature!, 1e6 / 160, accuracy: 1e-9)
        XCTAssertEqual(r.tint, 1)
        XCTAssertEqual(r.detail.clarity, -0.3, accuracy: 1e-12)
        XCTAssertEqual(r.detail.sharpen, 0.3)
        XCTAssertTrue(r.masks.isEmpty)
        XCTAssertEqual(r.curve, base.curve)

        var warm = Recipe.neutral
        warm.temperature = 2000
        var cool = Mask(kind: .brush)
        cool.local.temperature = -1
        XCTAssertEqual(warm.applying(cool).temperature!, 1e6 / 540, accuracy: 1e-9)

        var none = Mask(kind: .brush)
        none.local.exposure = 1
        XCTAssertNil(Recipe.neutral.applying(none).temperature)
    }

    func testComposedCurve() {
        var c = ToneCurves.neutral
        c.all = [0, 0.3, 0.5, 0.7, 1]; c.red = [0, 0.2, 0.5, 0.8, 1]
        let want = ToneCurve.combined(c)
        for got in [ToneCurve.composed(.neutral, then: c), ToneCurve.composed(c, then: .neutral)] {
            XCTAssertEqual(got.count, want.count)
            for (a, b) in zip(got, want) { XCTAssertLessThanOrEqual(abs(a - b).max(), 1e-6) }
        }
    }

    func testNineMasksRoundTrip() throws {
        var r = Recipe.neutral
        r.masks = (0..<9).map { _ in var m = Mask(kind: .brush); m.local.exposure = 0.1; return m }
        XCTAssertEqual(try Recipe(data: r.encoded()), r)
        XCTAssertEqual(r.renderedMasks.map(\.index), Array(0...7))
        r.masks[2].local.exposure = 0
        XCTAssertEqual(r.renderedMasks.map(\.index), [0, 1, 3, 4, 5, 6, 7])
    }

    func testTheMaskSubscriptIsSafe() {
        var r = Recipe.neutral
        r.masks = [Mask(kind: .brush)]
        let before = r
        let path: WritableKeyPath<Recipe, Double> = \.[mask: UUID()].local.exposure
        r[keyPath: path] = 0.7
        XCTAssertEqual(r, before)
        XCTAssertEqual(Recipe.neutral[keyPath: path], 0)
        let mine: WritableKeyPath<Recipe, Double> = \.[mask: r.masks[0].id].local.exposure
        r[keyPath: mine] = 0.7
        XCTAssertEqual(r.masks[0].local.exposure, 0.7)
    }
}
