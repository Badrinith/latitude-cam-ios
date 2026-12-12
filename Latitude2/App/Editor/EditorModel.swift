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
    private(set) var recipe: Recipe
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
    private func look(_ r: Recipe) -> Recipe {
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
        let m = kind == .depth ? Mask.newDepth() : Mask(kind: kind)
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
    func pick(_ aspect: CropAspect, fullSize: CGSize) { centre(fullSize: fullSize) { $0.aspect = aspect; $0.turned = false } }
    /// The ratio against the picture's orientation, or back.
    func turn(fullSize: CGSize) { centre(fullSize: fullSize) { $0.turned.toggle() } }

    private func centre(fullSize: CGSize, _ edit: (inout Crop) -> Void) {
        endGesture()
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

    private func set(_ new: Recipe) { change { $0 = new } }

    /// Pushes `before` as an undo step if the recipe moved since.
    private func record(_ before: Recipe) {
        guard before != recipe else { return }
        undoStack.append(before)
        if undoStack.count > Self.historyLimit { undoStack.removeFirst() }
        redoStack.removeAll()
    }
}
