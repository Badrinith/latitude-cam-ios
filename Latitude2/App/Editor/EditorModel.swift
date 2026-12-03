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
        var u = Recipe.neutral
        u.version = negative.recipe.version
        u.film.stockID = negative.recipe.film.stockID
        u.unknown = negative.recipe.unknown
        u.film.unknown = negative.recipe.film.unknown
        u.curve.unknown = negative.recipe.curve.unknown
        unedited = u
    }

    var shown: Recipe { comparing ? unedited : recipe }
    var changed: Bool { recipe != opened }
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var canPaste: Bool { darkroom.copied != nil }
    var saving: Recipe { var r = recipe; r.version = max(r.version, RecipeFormat.version); return r }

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
    func paste() { endGesture(); if let r = darkroom.copied { set(r) } }
    func apply(_ named: NamedRecipe) { endGesture(); set(named.recipe) }

    private func set(_ new: Recipe) { change { $0 = new } }

    /// Pushes `before` as an undo step if the recipe moved since.
    private func record(_ before: Recipe) {
        guard before != recipe else { return }
        undoStack.append(before)
        if undoStack.count > Self.historyLimit { undoStack.removeFirst() }
        redoStack.removeAll()
    }
}
