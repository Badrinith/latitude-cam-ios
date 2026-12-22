import CoreGraphics
import Foundation
import Observation
import LatitudeKit

/// One frame being edited: its recipe, with undo, compare, copy and paste.
@MainActor @Observable final class EditorModel {
    static let historyLimit = 60

    let id: UUID
    let opened: Recipe
    /// Neutral, but the frame keeps its stock and any tools a newer build wrote.
    let unedited: Recipe
    private(set) var recipe: Recipe {
        // A selection never outlives its spot, so a redo or an undone reset cannot bring it back selected.
        didSet { if let id = selectedSpotID, !recipe.spots.contains(where: { $0.id == id }) { selectedSpotID = nil } }
    }
    var comparing = false
    private var undoStack: [Recipe] = []
    private var redoStack: [Recipe] = []
    private var gestureStart: Recipe?
    private let darkroom: Darkroom

    init(negative: Negative, darkroom: Darkroom) {
        id = negative.id
        opened = negative.recipe
        recipe = negative.recipe
        self.darkroom = darkroom
        unedited = Self.unedited(negative.recipe)
    }

    /// Neutral with `r`'s stock and version, keeping every field this build does not know at any depth, so no nested group
    /// can be missed. Walks the JSON: a key the neutral recipe writes takes the neutral value; any other key is kept only
    /// if this build does not read it (a known optional such as temperature is dropped).
    static func unedited(_ r: Recipe) -> Recipe {
        var n = Recipe.neutral; n.version = r.version; n.film.stockID = r.film.stockID
        func object(_ x: Recipe) -> [String: JSONValue]? {
            guard let d = try? x.encoded(), case .object(let o)? = try? JSONDecoder().decode(JSONValue.self, from: d) else { return nil }
            return o
        }
        func reads(_ o: [String: JSONValue]) -> Recipe? { (try? JSONEncoder().encode(JSONValue.object(o))).flatMap { try? Recipe(data: $0) } }
        func setting(_ o: [String: JSONValue], _ path: ArraySlice<String>, _ v: JSONValue) -> [String: JSONValue] {
            var o = o
            guard let k = path.first else { return o }
            if path.count == 1 { o[k] = v } else if case .object(let inner)? = o[k] { o[k] = .object(setting(inner, path.dropFirst(), v)) }
            return o
        }
        guard let have = object(r), let base = object(n) else { return n }
        // A known field fails to read as text; a field this build does not know reads as anything.
        func unknown(_ path: [String]) -> Bool { reads(setting(have, path[...], .string("?"))) != nil }
        func merge(_ base: [String: JSONValue], _ have: [String: JSONValue], _ path: [String]) -> [String: JSONValue] {
            var out = base
            for (k, v) in have {
                if case .object(let b)? = base[k], case .object(let h) = v { out[k] = .object(merge(b, h, path + [k])) }
                else if base[k] == nil, unknown(path + [k]) { out[k] = v }
            }
            return out
        }
        guard var u = reads(merge(base, have, [])) else { return n }
        u.version = r.version
        return u
    }

    /// Compare keeps the current lens correction: that is how the negative is read, not an edit, so holding it never reopens.
    var shown: Recipe {
        guard comparing else { return recipe }
        var r = unedited; r.optics.lensCorrection = recipe.optics.lensCorrection
        return r
    }
    var changed: Bool { recipe != opened }
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var canPaste: Bool { darkroom.copied != nil }
    var saving: Recipe { var r = recipe; r.version = max(r.version, RecipeFormat.version); return r }

    var gesturing: Bool { gestureStart != nil }
    /// The crop when the gesture under way began: the editor holds the canvas's shape to it until the finger lifts.
    var gestureStartCrop: Crop? { gestureStart?.crop }

    /// `recipe` with `stock` set as picking it from the strip sets it: the user's fade, push and unknown film fields stay.
    static func picking(_ stock: FilmStock, in recipe: Recipe) -> Recipe {
        var r = recipe
        r.film = .picking(stock)
        r.film.fade = recipe.film.fade; r.film.push = recipe.film.push; r.film.unknown = recipe.film.unknown
        return r
    }

    /// One undo step; the stock already chosen does nothing.
    func pick(_ stock: FilmStock) {
        guard stock.id != recipe.film.stockID else { return }
        endGesture()
        set(Self.picking(stock, in: recipe))
    }

    func beginGesture() { gestureStart = gestureStart ?? recipe }

    func endGesture() {
        guard let start = gestureStart else { return }
        gestureStart = nil
        record(start)
    }

    func change(_ edit: (inout Recipe) -> Void) {
        let before = recipe
        edit(&recipe)
        if gestureStart == nil { record(before) }
    }

    // Leaf paths only: a whole-group path (\.film, \.curve) would drop that group's unknown fields.
    func resetTool<V>(_ key: WritableKeyPath<Recipe, V>) {
        endGesture()
        let neutral = Recipe.neutral[keyPath: key]
        change { $0[keyPath: key] = neutral }
    }

    /// A double tap on a slider: its own reset value if it has one, else the neutral recipe's.
    func resetTool(_ t: Tool) {
        guard let to = t.resetsTo else { return resetTool(t.key) }
        endGesture()
        change { $0[keyPath: t.key] = to }
    }

    func undo() {
        endGesture()
        guard let last = undoStack.popLast() else { return }
        redoStack.append(recipe); recipe = last
    }

    func redo() {
        endGesture()
        guard let next = redoStack.popLast() else { return }
        undoStack.append(recipe); recipe = next
    }

    func reset() { endGesture(); set(unedited) }
    func copy() { darkroom.copied = recipe }
    func paste() { endGesture(); if let r = darkroom.copied { set(look(r)) } }
    func apply(_ named: NamedRecipe) { endGesture(); set(look(named.recipe)) }

    /// `r` as a look for this frame. A crop, retouch spots and brush strokes belong to one photo (builder's calls 6 and 11): this frame keeps
    /// its own; the look's other masks (brightness, colour, subject, depth) replace the frame's. The frame's brushes come first, and only as many of
    /// the look's masks follow as keep the total at `Mask.limit`, so the frame's own masks still render.
    func look(_ r: Recipe) -> Recipe {
        var r = r
        r.crop = recipe.crop; r.spots = recipe.spots
        let brushes = recipe.masks.filter { !$0.kind.carriesWithLook }
        r.masks = brushes + r.masks.filter { $0.kind.carriesWithLook }.prefix(max(0, Mask.limit - brushes.count))
        return r
    }

    // MARK: Masks

    /// A new mask with the defaults, as one undo step; nil once the recipe holds `Mask.limit`.
    @discardableResult func addMask(_ kind: MaskKind) -> UUID? {
        guard recipe.masks.count < Mask.limit else { return nil }
        endGesture()
        let m = kind == .depth ? Mask.newDepth() : Mask.newShape(kind)
        change { $0.masks.append(m) }
        return m.id
    }

    /// Ends any drag first (its edit is its own step), then removes the mask as one undo step.
    func deleteMask(_ id: UUID) {
        endGesture()
        change { $0.masks.removeAll { $0.id == id } }
    }

    /// Every stroke of a brush mask, as one undo step; the mask and its settings stay.
    func clearStrokes(_ id: UUID) {
        endGesture()
        change { $0[mask: id].strokes = [] }
    }

    // MARK: Retouch

    /// The spot the panel and the pad act on. Spot ids belong to the session, so it is read through `selectedSpot`, which is nil once the recipe lost it.
    var selectedSpotID: UUID?
    var selectedSpot: RetouchSpot? { selectedSpotID.flatMap { id in recipe.spots.first { $0.id == id } } }

    /// A spot at `centre` (normalised) as one undo step, selected; nil once the recipe holds `RetouchSpot.limit`. The source is the
    /// finder's pick, or with no `luma` 3R to the right (to the left if that is outside). `aspect` (width / height) turns R into x units then.
    @discardableResult func addSpot(at centre: SIMD2<Double>, radius: Double, opacity: Double = 1, kind: SpotKind, luma: LumaImage?, aspect: Double) -> UUID? {
        guard recipe.spots.count < RetouchSpot.limit else { return nil }
        let source: SIMD2<Double>
        if let luma {
            source = RetouchFinder.source(for: centre, radius: radius, in: luma)
        } else {
            let dx = 3 * radius / min(max(aspect, 1e-6), 1)
            source = SIMD2(centre.x + dx <= 1 ? centre.x + dx : centre.x - dx, centre.y)
        }
        guard let spot = RetouchSpot(kind: kind, x: centre.x, y: centre.y, sx: source.x, sy: source.y, radius: radius, opacity: opacity).clamped() else { return nil }
        endGesture()
        change { $0.spots.append(spot) }
        selectedSpotID = spot.id
        return spot.id
    }

    /// Dust found (x, y, radius) as heal spots, one undo step: those not already inside a spot's destination, up to the cap. Returns how many.
    @discardableResult func addSpots(_ found: [SIMD3<Double>], in luma: LumaImage) -> Int {
        let w = Double(luma.width), h = Double(luma.height), long = max(w, h)
        var spots = recipe.spots, added = 0
        for f in found where spots.count < RetouchSpot.limit {
            let covered = spots.contains { hypot((f.x - $0.x) * w, (f.y - $0.y) * h) < $0.radius * long }
            let s = RetouchFinder.source(for: SIMD2(f.x, f.y), radius: f.z, in: luma)
            guard !covered, let spot = RetouchSpot(kind: .heal, x: f.x, y: f.y, sx: s.x, sy: s.y, radius: f.z).clamped() else { continue }
            spots.append(spot); added += 1
        }
        guard added > 0 else { return 0 }
        endGesture()
        change { $0.spots = spots }
        return added
    }

    /// Finds dust in `luma` and adds it. The search is slow in a debug build: the editor runs `RetouchFinder.dust` off the main actor and calls `addSpots`.
    func findDust(luma: LumaImage) -> Int { addSpots(RetouchFinder.dust(in: luma), in: luma) }

    /// Ends any drag first, then removes the spot as one undo step.
    func deleteSpot(_ id: UUID) {
        endGesture()
        change { $0.spots.removeAll { $0.id == id } }
        if selectedSpotID == id { selectedSpotID = nil }
    }

    /// Edits one spot, kept in range; a change of nothing records nothing.
    func setSpot(_ id: UUID, _ edit: (inout RetouchSpot) -> Void) {
        guard let i = recipe.spots.firstIndex(where: { $0.id == id }) else { return }
        var s = recipe.spots[i]
        edit(&s)
        guard let s = s.clamped(), s != recipe.spots[i] else { return }
        change { $0.spots[i] = s }
    }

    // MARK: Crop. `fullSize` is the upright picture's, in pixels.

    /// Only the crop, keeping its unknown fields; one undo step.
    func resetCrop() { endGesture(); change { $0.crop = Crop(unknown: $0.crop.unknown) } }

    /// A change to the picture's geometry (straighten, perspective, rotate, flip): the window follows the picture from where it
    /// was when the gesture began, and stays inside the source.
    func changeCrop(fullSize: CGSize, _ edit: (inout Crop) -> Void) {
        var c = recipe.crop
        edit(&c)
        c.rect = CropWindowMath.refit(c, from: (gestureStart ?? recipe).crop, fullSize: fullSize)
        if c != recipe.crop { change { $0.crop = c } }
    }

    /// A quarter turn anti-clockwise of the picture on screen, as Photos turns. The keystone turns with it: the top edge becomes the left one.
    func rotate(fullSize: CGSize) {
        endGesture()
        changeCrop(fullSize: fullSize) { c in
            c.quarterTurns = (c.quarterTurns + 3) % 4
            (c.vertical, c.horizontal) = (c.horizontal, -c.vertical)
        }
    }

    /// Mirrors the picture on screen left to right. The recipe's flip comes first, on the source, so mirroring what is shown
    /// also mirrors the later steps: the turns run the other way, and the straighten and the horizontal keystone change sign.
    func flip(fullSize: CGSize) {
        endGesture()
        var c = recipe.crop
        c.flipped.toggle()
        c.quarterTurns = (4 - c.quarterTurns) % 4
        c.straighten = -c.straighten
        c.horizontal = -c.horizontal
        c.rect.origin.x = 1 - c.rect.maxX
        c.rect = CropGeometry.clampedRect(c, fullSize: fullSize)
        change { $0.crop = c }
    }

    /// The largest centred window of `aspect`, in the picture's orientation.
    /// A turn of the dial through several shapes is one undo step.
    func pick(_ aspect: CropAspect, fullSize: CGSize) { centre(fullSize: fullSize) { $0.aspect = aspect; $0.turned = false } }
    /// The ratio against the picture's orientation, or back.
    func turn(fullSize: CGSize) { endGesture(); centre(fullSize: fullSize) { $0.turned.toggle() } }

    private func centre(fullSize: CGSize, _ edit: (inout Crop) -> Void) {
        var c = recipe.crop
        edit(&c)
        if c.aspect == .original {
            // The photo's own shape, turned, not the straightened box's: the same window whichever is tapped first.
            c.rect = CropWindowMath.refit(c, from: Crop(quarterTurns: c.quarterTurns, flipped: c.flipped), fullSize: fullSize)
        } else {
            c.rect = CropGeometry.centredRect(aspect: c.aspect, turned: c.turned, transformedSize: CropGeometry(crop: c, fullSize: fullSize).transformedSize)
            c.rect = CropGeometry.clampedRect(c, fullSize: fullSize)
        }
        change { $0.crop = c }
    }

    /// Auto: the Light tools that set the picture right.
    func auto(_ a: (exposure: Double, contrast: Double, highlights: Double, shadows: Double, whites: Double, blacks: Double)) {
        endGesture()
        change { $0.exposure = a.exposure; $0.contrast = a.contrast; $0.highlights = a.highlights; $0.shadows = a.shadows; $0.whites = a.whites; $0.blacks = a.blacks }
    }

    /// `b` seen `t` of the way from `a`: how the photo glides after an undo, a reset or Auto. What is not a plain value is `b`'s at once.
    static func between(_ a: Recipe, _ b: Recipe, _ t: Double) -> Recipe {
        var r = b
        func mix(_ k: WritableKeyPath<Recipe, Double>) { r[keyPath: k] = a[keyPath: k] + (b[keyPath: k] - a[keyPath: k]) * t }
        for k in glides { mix(k) }
        for k in [\Recipe.curve.all, \.curve.red, \.curve.green, \.curve.blue] where a[keyPath: k].count == b[keyPath: k].count {
            r[keyPath: k] = zip(a[keyPath: k], b[keyPath: k]).map { $0 + ($1 - $0) * t }
        }
        if let x = a.temperature, let y = b.temperature { r.temperature = x + (y - x) * t }
        return r
    }
    private static let glides = [EditorGroup.film, .light, .colour, .detail, .effects, .optics].flatMap { Tool.tools($0).map(\.key) }

    private func set(_ new: Recipe) { change { $0 = new } }

    /// Pushes `before` as an undo step if the recipe moved since.
    private func record(_ before: Recipe) {
        guard before != recipe else { return }
        undoStack.append(before)
        if undoStack.count > Self.historyLimit { undoStack.removeFirst() }
        redoStack.removeAll()
    }
}
