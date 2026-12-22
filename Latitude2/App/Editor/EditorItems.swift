import LatitudeKit
import SwiftUI

/// Every tool, as the strip shows it. Values and closures only; the screen draws them.
extension EditorScreen {
    /// A page of tools inside a group.
    enum Folder: String { case looks, effects, colours, grading }

    static let channels: [(name: String, key: WritableKeyPath<ToneCurves, [Double]>, colour: Color)] = [
        ("All", \.all, ControlStyle.text), ("Red", \.red, Color(hex: 0xFF5A4A)),
        ("Green", \.green, Color(hex: 0x3FCF6A)), ("Blue", \.blue, Color(hex: 0x4F8DFF)),
    ]

    /// Where the strip is, as one word: what each place last had in the middle is remembered by it.
    var place: String { (tab?.rawValue ?? "") + (folder.map { "-" + $0.rawValue } ?? "") + (area != nil && tab?.isLocal == true ? "-area" : "") }

    /// The area being edited, while the recipe still has it.
    var area: Mask? { chosen.flatMap { id in model.recipe.masks.first { $0.id == id } } }

    var items: [BarItem] {
        switch (tab, folder) {
        case (nil, _): []
        case (.film?, .looks?): looks
        case (.film?, .effects?): (Array(Tool.tools(.film).dropFirst()) + Tool.tools(.effects)).map(item)
        case (.film?, _): films
        case (.light?, _): area.map { localItems($0, .light) + [curveItem($0.id)] } ?? [auto] + Tool.tools(.light).map(item) + [curveItem(nil)]
        case (.colour?, .colours?): [pickColour] + MixerBand.allCases.map(bandItem)
        case (.colour?, .grading?): Tool.tones.map(toneItem) + Tool.tools(.grade).map(item)
        case (.colour?, _): area.map { localItems($0, .colour) } ?? colour
        case (.detail?, _): area.map { localItems($0, .detail) } ?? detail
        case (.frame?, _): frame
        case (.repair?, _): repair
        case (.area?, _): areas
        }
    }

    /// The tool in the middle of the strip.
    func current(_ all: [BarItem]) -> BarItem? {
        if tab == .film, folder == nil { return all.first { $0.id == model.recipe.film.stockID } }
        let first = switch place { case "light": "Exposure"; case "colour": "Temperature"; case "frame": "Straighten"; case "repair": "Heal"; case "colour-colours": "Red"; default: "" }
        return all.first { $0.id == picked[place] } ?? (tab == .area ? all.first { $0.id == area?.id.uuidString } : nil) ?? all.first { $0.id == first } ?? all.first
    }

    func partIndex(_ item: BarItem?) -> Int {
        guard let item else { return 0 }
        return item.parts.firstIndex { $0.label == words[item.id] && $0.dial != nil } ?? item.parts.firstIndex { $0.dial != nil } ?? 0
    }

    /// The groups with an edit in them.
    var changedTabs: Set<EditorTab> {
        let r = model.recipe, n = model.unedited
        func moved(_ g: [EditorGroup]) -> Bool { g.flatMap(Tool.tools).contains(where: changed) }
        var s: Set<EditorTab> = []
        if moved([.film, .effects]) { s.insert(.film) }
        if moved([.light]) || r.curve != n.curve { s.insert(.light) }
        if moved([.colour]) || r.temperature != nil || !r.mixer.isNeutral || !r.grade.isNeutral { s.insert(.colour) }
        if moved([.detail]) { s.insert(.detail) }
        if !r.crop.isNeutral || moved([.optics]) || r.effects.border != .none || r.effects.dateStamp || r.optics.lensCorrection != n.optics.lensCorrection { s.insert(.frame) }
        if !r.spots.isEmpty { s.insert(.repair) }
        return s
    }

    // MARK: Film

    private var films: [BarItem] {
        let r = model.recipe, strength = Tool.tools(.film)[0]
        let more = (Array(Tool.tools(.film).dropFirst()) + Tool.tools(.effects)).contains { changed($0) }
        return FilmStock.all.enumerated().map { i, s in
            BarItem(id: s.id, label: s.name, icon: .film(s, i < thumbnails.count ? thumbnails[i] : nil),
                    parts: [BarPart(label: s.name, dial: dial(strength, label: "Strength")),
                            BarPart(label: "Effects", on: more, hint: "Grain, fade, glow and more.") { enter(.effects) },
                            BarPart(label: "Looks", hint: "Saved looks, copy, paste and start over.") { enter(.looks) }],
                    value: s.id == r.film.stockID ? "On the photo" : "")
        }
    }

    private var looks: [BarItem] {
        [BarItem(id: "Looks", label: "All looks", icon: .mark(.recipe), hint: "Opens the looks you saved, and saves this one.") { recipes = true },
         BarItem(id: "Copy", label: "Copy this edit", icon: .mark(.copy)) { model.copy(); say("Edit copied.") },
         BarItem(id: "Paste", label: "Paste the edit", icon: .mark(.paste), enabled: model.canPaste, hint: model.canPaste ? "This photo keeps its own crop and repairs." : "Copy an edit first.") { model.paste() },
         BarItem(id: "Start over", label: "Start over", icon: .mark(.reset), enabled: model.recipe != model.unedited, hint: model.recipe != model.unedited ? "Takes every edit off. Undo brings them back." : "There are no edits to take off.") { chosen = nil; model.reset() }]
    }

    // MARK: Light and colour

    private var auto: BarItem {
        BarItem(id: "Auto", label: "Auto", icon: .mark(.auto), hint: "Sets the light tools from the photo.") {
            work("Reading the photo…") {
                guard let l = await renderer?.luma() else { return "The photo could not be read." }
                model.auto(await Task.detached { PictureHelp.auto(l) }.value)
                return nil
            }
        }
    }

    private func curveItem(_ mask: UUID?) -> BarItem {
        let curves: WritableKeyPath<Recipe, ToneCurves> = curves(mask)
        return BarItem(id: "Curve", label: "Curve", icon: .mark(.curve), parts: Self.channels.map { c in
            let key = curves.appending(path: c.key)
            return BarPart(label: c.name, dial: pointDial(key, c.name), on: model.recipe[keyPath: key] != Recipe.neutral.curve.all)
        }, changed: Self.channels.contains { model.recipe[keyPath: curves.appending(path: $0.key)] != Recipe.neutral.curve.all })
    }

    private func curves(_ mask: UUID?) -> WritableKeyPath<Recipe, ToneCurves> { if let mask { \.[mask: mask].local.curve } else { \.curve } }

    /// The curve the photo shows large, while Curve is in the middle.
    var openCurve: (key: WritableKeyPath<Recipe, [Double]>, name: String, colour: Color)? {
        guard tab == .light, let now = current(items), now.id == "Curve" else { return nil }
        let c = Self.channels[partIndex(now)], curves: WritableKeyPath<Recipe, ToneCurves> = curves(area?.id)
        return (curves.appending(path: c.key), c.name, c.colour)
    }

    private func pointDial(_ key: WritableKeyPath<Recipe, [Double]>, _ channel: String) -> Dial {
        let i = point, at = Double(i) / 4
        let v = i < model.recipe[keyPath: key].count ? model.recipe[keyPath: key][i] : at
        return Dial(label: "\(channel) curve, \(CurvePlate.pointNames[i])", readout: "\(Int((min(max(v, 0), 1) * 100).rounded()))", position: min(1, max(0, v)), origin: at,
                    begin: model.beginGesture, move: { setPoint(key, i, $0) }, end: model.endGesture, reset: { model.endGesture(); setPoint(key, i, at) },
                    adjust: { setPoint(key, i, model.recipe[keyPath: key][i] + 0.01 * Double($0)) }, changed: abs(v - at) > 0.005, isLive: { model.gesturing })
    }

    func setPoint(_ key: WritableKeyPath<Recipe, [Double]>, _ i: Int, _ v: Double) {
        let v = (min(1, max(0, v)) * 100).rounded() / 100
        if i < model.recipe[keyPath: key].count, model.recipe[keyPath: key][i] != v { model.change { $0[keyPath: key][i] = v } }
    }

    private var colour: [BarItem] {
        let r = model.recipe, t = Tool.tools(.colour), shot = Tool.slider(kelvin: asShot?.kelvin ?? WhitePoint.d65.kelvin), k = temperature
        return [BarItem(id: "Pick white", label: "Pick white", icon: .mark(.picker), hint: "Then tap something on the photo that should be white or grey.", word: "Tap something white"),
                BarItem(id: "Temperature", label: "Temperature", icon: .glyph(.temperature, min(1, max(-1, (k.position - shot) * 2))), parts: [BarPart(label: "Temperature", dial: k)], changed: k.changed)]
            + t.prefix(3).map(item)
            + [BarItem(id: "Colours", label: "Colours", icon: .glyph(.colours, 0, MixerBand.allCases.map { Self.bandColour($0) }), changed: !r.mixer.isNeutral, hint: "Eight colours, changed one by one.") { enter(.colours) },
               BarItem(id: "Grading", label: "Grading", icon: .glyph(.grading, 0, Tool.tones.map { tint(r[keyPath: $0.key]) }), changed: !r.grade.isNeutral, hint: "Colours the shadows, midtones and highlights.") { enter(.grading) }]
            + t.suffix(1).map(item)
    }

    private var pickColour: BarItem {
        BarItem(id: "Pick colour", label: "Pick from the photo", icon: .mark(.picker), hint: "Then tap a colour on the photo.", word: "Tap a colour")
    }

    /// A black and white film at full strength mixes hue and saturation away, so only Brightness is offered.
    static func mixerIsBrightnessOnly(_ r: Recipe) -> Bool { FilmStock.stock(id: r.film.stockID).mono != nil && r.film.strength >= 1 || r.mono >= 1 }

    private func bandItem(_ b: MixerBand) -> BarItem {
        let all = MixerBand.allCases, i = all.firstIndex(of: b) ?? 0, here = Self.bandColour(b)
        let tints = [[Self.bandColour(all[(i + 7) % 8]), here, Self.bandColour(all[(i + 1) % 8])], [Self.bandColour(b, chroma: 0), here],
                     [Self.bandColour(b, lightness: 0.3), here, Self.bandColour(b, lightness: 0.92, chroma: 0.06)]]
        let tools = Array(zip(Tool.mixer(b), tints)), shift = model.recipe.mixer[b]
        return BarItem(id: b.title, label: b.title, icon: .glyph(.band, 0, [here]),
                       parts: (Self.mixerIsBrightnessOnly(model.recipe) ? tools.suffix(1) : tools[...]).map { part($0.0, tints: $0.1) },
                       changed: [shift.hue, shift.saturation, shift.brightness].contains { $0 != 0 },
                       hint: b == .orange ? "Skin sits in orange. Keep brightness here and change hue freely." : "")
    }

    private func toneItem(_ t: (name: String, key: WritableKeyPath<Recipe, GradeWheel>)) -> BarItem {
        let w = model.recipe[keyPath: t.key], tools = Tool.grade(t.key)
        var hue = dial(tools[0], tints: Self.hues)
        let move = hue
        // A hue with no strength shows nothing: the first turn gives it some.
        func wake() { if model.recipe[keyPath: t.key].amount == 0 { model.change { $0[keyPath: t.key].amount = 0.4 } } }
        hue = Dial(label: move.label, readout: move.readout, position: move.position, origin: 0, begin: move.begin, move: { wake(); move.move($0) }, end: move.end,
                   reset: move.reset, adjust: { d in model.beginGesture(); wake(); move.adjust(d); model.endGesture() }, changed: move.changed, isLive: move.isLive, run: move.run, marks: move.marks, every: move.every, tints: move.tints)
        return BarItem(id: t.name, label: t.name, icon: .glyph(.zone, 0, [tint(w)]), parts: [BarPart(label: "Hue", dial: hue, on: hue.changed), part(tools[1]), part(tools[2])],
                       changed: w.amount > 0 || w.brightness != 0)
    }

    private func tint(_ w: GradeWheel) -> Color { Self.hueColour(w.hue, lightness: Float(0.6 + 0.25 * min(1, max(-1, w.brightness))), chroma: Float(0.16 * min(1, max(0, w.amount)))) }

    // MARK: Detail and frame

    private var detail: [BarItem] {
        let t = Tool.tools(.detail), has = renderer?.hasDepth ?? false
        var blur = item(t[6])
        blur.parts = [part(t[6], label: "Amount"), part(t[7])]
        if !has { blur.parts = []; blur.enabled = false; blur.hint = AreaWords.noDepth }
        return t.prefix(6).map(item) + [blur]
    }

    private var frame: [BarItem] {
        let r = model.recipe, c = r.crop, n = model.unedited, tools = Tool.tools(.crop), o = Tool.tools(.optics)
        let box = CropGeometry(crop: c, fullSize: fullSize).transformedSize, tall = CropWindowMath.isTall(c.rect, in: box)
        let window = c.rect.width * box.width / max(1, c.rect.height * box.height)
        return [BarItem(id: "Level it", label: "Level it", icon: .mark(.level), hint: "Finds the horizon and straightens the photo.") {
                    work("Looking for the horizon…") {
                        guard let d = await renderer?.level(model.recipe) else { return "No horizon found." }
                        model.endGesture(); model.changeCrop(fullSize: fullSize) { $0.straighten = d }
                        return nil
                    }
                },
                item(tools[0]),
                BarItem(id: "Shape", label: "Shape", icon: .glyph(.shape, Double(min(1, max(0.3, window)))), parts: [BarPart(label: "Shape", dial: list("Shape", CropAspect.allCases, { model.recipe.crop.aspect }, \.title) { model.pick($0, fullSize: fullSize) })], changed: c.aspect != .original),
                BarItem(id: "Turn shape", label: tall ? "Make it wide" : "Make it tall", icon: .mark(.turn), changed: c.turned, enabled: Self.canTurn(c),
                        hint: Self.canTurn(c) ? "" : "Choose a shape first.") { model.turn(fullSize: fullSize) },
                BarItem(id: "Rotate", label: "Rotate", icon: .mark(.rotate), changed: c.quarterTurns != 0, hint: "Turns the photo a quarter turn anti-clockwise.") { model.rotate(fullSize: fullSize) },
                BarItem(id: "Flip", label: "Flip", icon: .mark(.flip), changed: c.flipped, hint: "Mirrors the photo left to right.") { model.flip(fullSize: fullSize) },
                BarItem(id: "Reset crop", label: "Reset the crop", icon: .mark(.reset), enabled: !c.isNeutral, hint: c.isNeutral ? "The crop is as it was shot." : "") { model.resetCrop() },
                item(tools[1]), item(tools[2])] + o.prefix(3).map(item)
            + [toggle("Lens fix", .lens, r.optics.lensCorrection, changed: r.optics.lensCorrection != n.optics.lensCorrection, hint: Self.rawOnly) {
                   model.change { $0.optics.lensCorrection.toggle() }
                   if Source.chosen(for: negative) == .processed { say(Self.rawOnly) }
               },
               item(o[3]),
               BarItem(id: "Border", label: "Border", icon: .glyph(.border, Double(FilmBorder.allCases.firstIndex(of: r.effects.border) ?? 0) / Double(FilmBorder.allCases.count - 1)),
                       parts: [BarPart(label: "Border", dial: list("Border", FilmBorder.allCases, { model.recipe.effects.border }, \.title) { b in model.change { $0.effects.border = b } })], changed: r.effects.border != .none),
               toggle("Date stamp", .date, r.effects.dateStamp, changed: r.effects.dateStamp, hint: Self.stampHint(shotAt: negative.shotAt)) { model.change { $0.effects.dateStamp.toggle() } }]
    }

    private func toggle(_ label: String, _ glyph: ToolGlyph.Kind, _ on: Bool, changed: Bool, hint: String, _ flip: @escaping () -> Void) -> BarItem {
        BarItem(id: label, label: label, icon: .glyph(glyph, on ? 1 : 0), changed: changed, hint: hint, value: on ? "On" : "Off", word: on ? "On" : "Off", run: flip)
    }

    /// Turn swaps a ratio against the picture; Original and Square have nothing to swap.
    static func canTurn(_ crop: Crop) -> Bool { crop.aspect != .original && crop.aspect != .square }

    /// Said for the date stamp: it prints the shot day, and a date it cannot hold shows nothing.
    static func stampHint(shotAt: Date) -> String { StampDate(shotAt) == nil ? "This photo has no date." : "Shows the day the photo was taken." }

    // MARK: Repair

    static let rawOnly = "Lens fix changes RAW photos only."
    static let spotsFull = "A photo keeps at most 100 spots.", noDust = "No dust found.", unreadable = "The photo could not be measured."

    private var repair: [BarItem] {
        let spot = model.selectedSpot, full = model.recipe.spots.count >= RetouchSpot.limit
        func kind(_ k: SpotKind, _ mark: Mark) -> BarItem {
            var parts = [BarPart(label: "Size", dial: spotDial("Size", RetouchSettings.radii, \.radius, \.radius) { String(format: "%.1f%%", $0 * 100) }),
                         BarPart(label: "Opacity", dial: spotDial("Opacity", 0...1, \.opacity, \.opacity) { "\(Int(($0 * 100).rounded()))%" })]
            if let s = spot {
                parts.append(BarPart(label: s.kind == .heal ? "Switch to clone" : "Switch to heal", hint: "Changes the chosen spot.") { model.endGesture(); model.setSpot(s.id) { $0.kind = $0.kind == .heal ? .clone : .heal } })
                parts.append(BarPart(label: "Remove spot", hint: "Undo brings it back.") { model.deleteSpot(s.id) })
            }
            return BarItem(id: k == .heal ? "Heal" : "Clone", label: k == .heal ? "Heal" : "Clone", icon: .mark(mark), parts: parts, changed: model.recipe.spots.contains { $0.kind == k },
                           hint: full ? Self.spotsFull : k == .heal ? "Tap the photo to heal a spot." : "Tap the photo to copy another part over a spot.")
        }
        return [BarItem(id: "Find dust", label: "Find dust", icon: .mark(.find), enabled: !full, hint: full ? Self.spotsFull : "Heals each speck of dust it measures.") {
                    work("Looking for dust…") {
                        guard let l = await renderer?.luma() else { return Self.unreadable }
                        let found = await Task.detached(priority: .userInitiated) { RetouchFinder.dust(in: l) }.value, n = model.addSpots(found, in: l)
                        return n > 0 ? "Healed \(n) \(n == 1 ? "speck" : "specks")." : Self.noDust
                    }
                }, kind(.heal, .heal), kind(.clone, .clone)]
    }

    /// The next spot's setting, and the chosen spot's.
    private func spotDial(_ label: String, _ range: ClosedRange<Double>, _ key: WritableKeyPath<RetouchSettings, Double>, _ of: WritableKeyPath<RetouchSpot, Double>, _ read: (Double) -> String) -> Dial {
        let v = model.selectedSpot?[keyPath: of] ?? retouch[keyPath: key], lo = range.lowerBound, span = range.upperBound - lo, home = RetouchSettings()[keyPath: key]
        func set(_ x: Double) {
            let x = min(range.upperBound, max(lo, (x * 1000).rounded() / 1000))
            retouch[keyPath: key] = x
            if let id = model.selectedSpotID { model.setSpot(id) { $0[keyPath: of] = x } }
        }
        return Dial(label: label, readout: read(v), position: min(1, max(0, (v - lo) / span)), origin: (home - lo) / span, begin: model.beginGesture, move: { set(lo + $0 * span) }, end: model.endGesture,
                    reset: { model.endGesture(); set(home) }, adjust: { set(v + span / 50 * Double($0)) }, hint: "For the next spot, and the chosen one.", changed: abs(v - home) > 0.0005, isLive: { model.gesturing })
    }

    // MARK: Areas

    private var areas: [BarItem] {
        let r = model.recipe, full = r.masks.count >= Mask.limit, has = renderer?.hasDepth ?? false
        return [BarItem(id: "Whole photo", label: "Whole photo", icon: .mark(.photo), hint: "Edits change all of the photo.", word: "Edits change all of it")]
            + r.masks.map(areaItem)
            + AreaWords.kinds.map { k in
                let no = k == .depth && !has
                return BarItem(id: "New \(k.rawValue)", label: "Add: \(AreaWords.name(k).lowercased())", icon: .mark(AreaWords.symbol(k)), enabled: !full && !no,
                               hint: no ? AreaWords.noDepth : full ? AreaWords.addHint(count: r.masks.count) : "Adds an area to edit by itself.", word: "Add") { add(k) }
            }
    }

    private func areaItem(_ m: Mask) -> BarItem {
        let id = m.id
        var parts = Tool.selection(id, m.kind).map { t in part(t, tints: t.reads == .degrees && t.label == "Colour" ? Self.hues : []) }
        if m.kind == .brush {
            func b(_ label: String, _ key: WritableKeyPath<BrushSettings, Double>) -> BarPart {
                let home = BrushSettings()[keyPath: key], v = brush[keyPath: key]
                func set(_ x: Double) { brush[keyPath: key] = (min(1, max(0, x)) * 100).rounded() / 100 }
                return BarPart(label: label, dial: Dial(label: label, readout: "\(Int((v * 100).rounded()))", position: v, origin: home, begin: {}, move: set, end: {}, reset: { set(home) },
                                                        adjust: { set(v + 0.05 * Double($0)) }, hint: "For the next stroke.", changed: abs(v - home) > 0.005), on: abs(v - home) > 0.005)
            }
            parts += [b("Size", \.size), b("Softness", \.feather), b("Flow", \.flow),
                      BarPart(label: "Erase", on: brush.erase, hint: "Strokes take away from the area.") { brush.erase.toggle() },
                      BarPart(label: "Clear", enabled: !m.strokes.isEmpty, hint: "Takes every stroke off.") { model.clearStrokes(id); brush.erase = false }]
        }
        parts += [BarPart(label: "Inside out", on: m.invert, hint: "Edits change everything but the area.") { model.endGesture(); model.change { $0[mask: id].invert.toggle() } },
                  BarPart(label: "Show", on: overlay, hint: "Tints the area red here. Never saved.") { overlay.toggle() },
                  BarPart(label: "Remove", hint: "Undo brings it back.") { picked[place] = "Whole photo"; chosen = nil; model.deleteMask(id) }]
        return BarItem(id: id.uuidString, label: AreaWords.title(model.recipe, id), icon: .mark(AreaWords.symbol(m.kind)), parts: parts, changed: m.local != LocalAdjustments(),
                       hint: m.kind == .brush ? "Paint on the photo with a finger." : "Then choose Light, Colour or Detail to change only this part.")
    }

    private func add(_ k: MaskKind) {
        guard let id = model.addMask(k) else { return say(AreaWords.addHint(count: model.recipe.masks.count)) }
        chosen = id; picked[place] = id.uuidString
        switch k {
        case .brush: brush.erase = false; say("Paint the part to change.")
        case .linear: say("Drag it into place. Pull its ends apart to soften it.")
        case .radial: say("Drag the shape into place.")
        case .colour: say("Tap a colour on the photo.")
        case .subject: if let line = AreaWords.subjectLine(renderer?.subject ?? .notAsked) { say(line) }
        case .depth, .brightness: break
        }
    }

    private func localItems(_ m: Mask, _ s: LocalSection) -> [BarItem] { Tool.local(m.id, s).map(item) }

    // MARK: A tap on the photo

    /// What a tap does with this tool in the middle; nil where a tap means nothing.
    func aim(_ item: BarItem?) -> ((CGPoint, CGSize) -> Void)? {
        func at(_ act: @escaping (SIMD2<Double>) async -> String?) -> (CGPoint, CGSize) -> Void {
            { p, size in
                guard let q = BrushMath.point(p, in: size, crop: model.recipe.crop, fullSize: fullSize), (0...1).contains(q.x), (0...1).contains(q.y) else { return }
                feel(.lockBump)
                Task { if let line = await act(q) { say(line) } }
            }
        }
        switch item?.id {
        case "Pick white"?: return at { p in
            guard let w = await renderer?.white(at: p) else { return "That spot is too dark to read." }
            model.endGesture(); model.change { $0.temperature = (w.kelvin / 50).rounded() * 50; $0.tint = (w.tint * 100).rounded() / 100 }
            return "White set."
        }
        case "Pick colour"?: return at { p in
            guard let h = await renderer?.hue(at: p, model.recipe) else { return "That spot has no colour." }
            func away(_ b: MixerBand) -> Double { let d = abs(b.hue - h).truncatingRemainder(dividingBy: 360); return min(d, 360 - d) }
            if let b = MixerBand.allCases.min(by: { away($0) < away($1) }) { picked[place] = b.title }
            return nil
        }
        case "Lens blur"? where renderer?.hasDepth == true: return at { p in
            guard let d = renderer?.depth(at: p) else { return nil }
            model.endGesture(); model.change { $0.detail.focus = (d * 100).rounded() / 100; if $0.detail.blur == 0 { $0.detail.blur = 0.5 } }
            return nil
        }
        default: break
        }
        if tab == .area, let m = area, m.kind == .colour, item?.id == m.id.uuidString {
            return at { p in
                guard let h = await renderer?.hue(at: p, model.recipe) else { return "That spot has no colour." }
                model.endGesture(); model.change { $0[mask: m.id].hue = h.rounded() }
                return nil
            }
        }
        return nil
    }

    // MARK: From a tool to its dial

    private func changed(_ t: Tool) -> Bool { abs(model.recipe[keyPath: t.key] - home(t)) > t.step / 2 }
    /// Where Reset puts it: the film's own grain, the tool's own value if it has one, else the neutral recipe's.
    private func home(_ t: Tool) -> Double { t.key == \Recipe.film.grain ? FilmStock.stock(id: model.recipe.film.stockID).grain : t.resetsTo ?? Recipe.neutral[keyPath: t.key] }

    private func item(_ t: Tool) -> BarItem {
        let v = model.recipe[keyPath: t.key], most = max(abs(t.range.lowerBound), abs(t.range.upperBound))
        let tints = t.key == \Recipe.grade.balance ? Tool.tones.map { tint(model.recipe[keyPath: $0.key]) } : []
        return BarItem(id: t.label, label: t.label, icon: t.glyph.map { .glyph($0, v.isFinite ? v / most : 0, tints) } ?? .mark(.more), parts: [part(t)], changed: changed(t), hint: t.hint ?? "")
    }

    private func part(_ t: Tool, label: String? = nil, tints: [Color] = []) -> BarPart {
        BarPart(label: label ?? t.label, dial: dial(t, tints: tints), on: changed(t))
    }

    /// The crop's own geometry, which the window moves with; the lens corrections leave it alone.
    nonisolated static func movesCrop(_ t: Tool) -> Bool { Tool.tools(.crop).contains { $0.key == t.key } }

    private func dial(_ t: Tool, label: String? = nil, tints: [Color] = []) -> Dial {
        let lo = t.range.lowerBound, span = t.range.upperBound - lo
        let v = model.recipe[keyPath: t.key], crop = Self.movesCrop(t)
        func set(_ new: Double) {
            let snapped = Tool.snap(new, t)
            guard snapped != model.recipe[keyPath: t.key] else { return }
            // The crop's geometry moves the window with it and keeps it inside the picture.
            if crop { model.changeCrop(fullSize: fullSize) { c in var r = Recipe.neutral; r.crop = c; r[keyPath: t.key] = snapped; c = r.crop } }
            else { model.change { $0[keyPath: t.key] = snapped } }
        }
        let steps = Int((span / t.step).rounded())
        let marks = span == 360 ? 72 : steps > 200 ? 90 : steps
        return Dial(label: label ?? t.label, readout: Tool.readout(v, t), position: v.isFinite ? min(1, max(0, (v - lo) / span)) : 0,       // a recipe file may hold any value
                    origin: (home(t) - lo) / span,
                    begin: { model.beginGesture(); if let why = Tool.needs(t, in: model.recipe) { say(why) } }, move: { set(lo + $0 * span) }, end: model.endGesture,
                    reset: { model.endGesture(); set(home(t)) },
                    adjust: { set(model.recipe[keyPath: t.key] + Double($0) * t.step) }, hint: t.hint, changed: changed(t), isLive: { model.gesturing },
                    run: steps > 100 ? 540 : 500, marks: marks, every: marks == 12 ? 3 : marks == 90 ? 5 : marks == 72 ? 6 : 10, tints: tints)
    }

    /// A few named settings, each a stop on the dial.
    private func list<T: Equatable>(_ label: String, _ all: [T], _ now: @escaping () -> T, _ name: KeyPath<T, String>, _ set: @escaping (T) -> Void) -> Dial {
        let n = max(1, all.count - 1), i = all.firstIndex(of: now()) ?? 0
        func go(_ j: Int) { let j = min(n, max(0, j)); if j < all.count, all[j] != now() { set(all[j]) } }
        return Dial(label: label, readout: all[i][keyPath: name], position: Double(i) / Double(n), origin: 0, begin: model.beginGesture, move: { go(Int(($0 * Double(n)).rounded())) }, end: model.endGesture,
                    reset: { model.endGesture(); go(0) }, adjust: { go(i + $0) }, changed: i != 0, isLive: { model.gesturing }, run: 74 * CGFloat(n), marks: n, every: 1, isList: true)
    }

    /// Absolute Kelvin; with none set the frame is as shot, which is also where the marks start and where a reset returns.
    private var temperature: Dial {
        let shot = asShot?.kelvin ?? WhitePoint.d65.kelvin, k = model.recipe.temperature ?? shot
        func set(_ new: Double) { if new != model.recipe.temperature { model.change { $0.temperature = new } } }
        return Dial(label: "Temperature", readout: Tool.readout(kelvin: k), position: Tool.slider(kelvin: k), origin: Tool.slider(kelvin: shot),
                    begin: model.beginGesture, move: { set(Tool.kelvin(slider: $0)) }, end: model.endGesture, reset: { model.resetTool(\.temperature) },
                    adjust: { d in
                        // Rounded to 50 K, a 1% move can land on the same figure near the warm end: move until it changes.
                        var s = Tool.slider(kelvin: k)
                        repeat { s += 0.01 * Double(d) } while Tool.kelvin(slider: s) == k && s > 0 && s < 1
                        set(Tool.kelvin(slider: s))
                    }, changed: model.recipe.temperature != nil, isLive: { model.gesturing }, run: 540)
    }

    // MARK: Colours

    static let hues = stride(from: 0.0, through: 360, by: 60).map { hueColour($0) }

    /// A band's colour in Display P3, at OKLCH lightness and chroma.
    static func bandColour(_ b: MixerBand, lightness: Float = 0.7, chroma: Float = 0.15) -> Color { hueColour(b.hue, lightness: lightness, chroma: chroma) }

    /// An OKLCH hue in degrees, in Display P3.
    static func hueColour(_ hue: Double, lightness: Float = 0.7, chroma: Float = 0.15) -> Color {
        let c = OKLab.p3(SIMD3(lightness, chroma * Float(cos(hue * .pi / 180)), chroma * Float(sin(hue * .pi / 180))))
        return Color(.displayP3, red: Double(encode(c.x)), green: Double(encode(c.y)), blue: Double(encode(c.z)))
    }

    /// Linear to Display P3's transfer curve (the sRGB one), clamped for drawing.
    static func encode(_ v: Float) -> Float {
        let x = min(1, max(0, v))
        return x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055
    }
}
