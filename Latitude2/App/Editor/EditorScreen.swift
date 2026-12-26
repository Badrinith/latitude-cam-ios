import LatitudeKit
import SwiftUI

/// One frame in the editor: the photo, and under it one bar. A group opens out of the bar, its tools roll over the bar on a strip, and the
/// bar becomes the dial of the one in the middle. The photo and a column on a screen wider than tall. Nothing is saved until Done.
struct EditorScreen: View {
    let negative: Negative, darkroom: Darkroom, images: FrameImages, onClose: () -> Void
    @State var model: EditorModel
    @State var renderer: EditorRenderer?
    // What is open. None of it is saved.
    @State var tab: EditorTab?
    @State var folder: Folder?
    @State var picked: [String: String] = [:]        // the tool last in the middle, by place
    @State var words: [String: String] = [:]         // the word the dial turns, by tool
    @State var point = 2                             // the curve's point the dial turns
    @State var chosen: UUID?                         // the area the edits are for
    @State var overlay = true                        // it is tinted red while Area is open
    @State var brush = BrushSettings()
    @State var retouch = RetouchSettings()
    @State var recipes = false
    @State var stocks: [FilmStock]                   // in the strip's order, which holds still while the editor is open
    @State var favourites = Set(Preferences.favouriteFilms)
    @State var thumbnails: [CGImage?] = []           // one per stock, for the strip of films
    @State private var luma: LumaImage?              // the repair pad's finder input, read when the group opens
    @State private var aspect: CGFloat = 3 / 4
    @State private var longEdge = 0                  // the decode's long edge, set once from the first screen size
    @State private var opened = false
    @State private var hdr = Preferences.hdrOnScreen           // read as the editor appears, as the camera reads it
    @State private var saving = false
    @State private var savedInLatitude = false       // the frame is written; only Photos is still answering
    @State private var closed = false
    @State private var filmSheet = false             // debug screenshots only (LAT2_FILMSHEET)
    @State private var notice: String?               // saved, but not in Photos: said before closing
    @State private var failure: String?
    @State private var thumbnailsFor: Recipe?        // the recipe, film aside, they were rendered for
    @State private var hand = Preferences.hand
    @State private var spin = DialSpin()
    @State private var still: CGImage?          // the gallery's picture, until the editor's own is developed
    @State private var line: String?                 // said over the photo for a moment
    @State private var busy = false                  // something is being worked out from the photo
    @State private var glide = Ticker()              // the photo on its way to the recipe
    @State private var seen: Recipe?                 // where it is on that way
    @State private var washed = 1.0                  // how far a new film has spread; 1 is all of it
    @State private var washing: Task<Void, Never>?
    @Environment(\.feel) var feel
    @Environment(\.displayScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    init(negative: Negative, darkroom: Darkroom, images: FrameImages, tab: EditorTab? = nil, folder: Folder? = nil, chosen: UUID? = nil, onClose: @escaping () -> Void) {
        _tab = State(initialValue: tab); _folder = State(initialValue: folder); _chosen = State(initialValue: chosen)
        self.negative = negative; self.darkroom = darkroom; self.images = images; self.onClose = onClose
        _stocks = State(initialValue: FilmStock.offered(keeping: negative.recipe.film.stockID))
        let model = EditorModel(negative: negative, darkroom: darkroom)
        _model = State(initialValue: model)
        _renderer = State(initialValue: (try? GPU.shared()).map { EditorRenderer(developer: darkroom.developer, gpu: $0) })
        #if DEBUG
        // LAT2_EDITOR=light (debug builds) opens on that group, light-Curve with that tool in the middle, colour/grading on that page.
        let env = ProcessInfo.processInfo.environment
        if let name = env["LAT2_EDITOR"] {
            let bits = name.split(separator: "-", maxSplits: 1).map(String.init), page = bits[0].split(separator: "/").map(String.init)
            _tab = State(initialValue: EditorTab(rawValue: page[0]))
            if page.count > 1 { _folder = State(initialValue: Folder(rawValue: page[1])) }
            if bits.count > 1 { _picked = State(initialValue: [page.joined(separator: "-"): bits[1]]) }
        }
        // LAT2_COMPARE=1 opens with the picture before the edits shown, as if the photo were held.
        if env["LAT2_COMPARE"] == "1" { model.comparing = true }
        // LAT2_RECIPES=1 opens with the recipes sheet up; LAT2_FILMSHEET=1 with the film sheet (as a roll's), for screenshots.
        if env["LAT2_RECIPES"] == "1" { _recipes = State(initialValue: true) }
        if env["LAT2_FILMSHEET"] == "1" { _filmSheet = State(initialValue: true) }
        #endif
    }

    var asShot: WhitePoint? {
        if case .ready(let w) = renderer?.state { return w }
        return nil
    }
    private var failed: Bool { renderer == nil || renderer?.state == .failed }

    /// The upright picture's size in pixels; read by the crop tools only once the picture is open (they are disabled before).
    var fullSize: CGSize { renderer?.fullSize ?? CGSize(width: 1, height: 1) }

    /// The canvas's shape follows the picture shown: a quarter turn makes it tall, a straighten makes the box larger. While a finger is
    /// down it keeps the shape the gesture began with, so Straighten turns the picture inside a steady frame.
    private var canvasAspect: CGFloat {
        guard let s = renderer?.fullSize else { return aspect }
        return Self.pictureAspect(model.gestureStartCrop ?? model.shown.crop, fullSize: s)
    }
    /// The picture's own shape now, which the canvas fits inside while its frame is held.
    private var liveAspect: CGFloat {
        guard let s = renderer?.fullSize else { return aspect }
        return Self.pictureAspect(model.shown.crop, fullSize: s)
    }

    /// Width over height of the whole transformed box the editor draws (`crop: false`): swapped by an odd quarter turn.
    static func pictureAspect(_ crop: Crop, fullSize: CGSize) -> CGFloat {
        let s = CropGeometry(crop: crop, fullSize: fullSize).uncropped().outputSize
        return s.width / s.height
    }

    var body: some View { page.sideStripHost() }

    @ViewBuilder private var page: some View {
        // The insets come from a reader inside the safe area: one that ignores it reports zeros.
        GeometryReader { outer in
            let e = outer.safeAreaInsets
            GeometryReader { geo in
                let (fold, cutouts) = Self.reserved(geo)
                let layout = EditorLayout.resolve(size: geo.size, safe: Insets(top: e.top, left: e.leading, bottom: e.bottom, right: e.trailing),
                                                  fold: fold, cutouts: cutouts, pictureAspect: canvasAspect, hand: hand, open: tab != nil)
                screen(layout, height: geo.size.height)
                    .animation(Motion.of(Liquid.frame, reduceMotion), value: layout)
                    .onChange(of: max(geo.size.width, geo.size.height), initial: true) { _, long in
                        // Builder's call 12: decoded once, at most 2048 px or the screen's long edge in pixels.
                        if longEdge == 0, long > 0 { longEdge = min(2048, Int((long * scale).rounded(.up))) }
                    }
            }
            .ignoresSafeArea()
        }
        .background(Color.black.ignoresSafeArea())
        .tint(.accent)
        .task(id: longEdge) { await open() }
        .task { still = await images.inHand(negative.id, recipe: negative.recipe, source: Source.chosen(for: negative)) }
        .onChange(of: asShot != nil) { _, open in if open { feel(.lockBump) } }
        .onChange(of: model.shown) { old, new in follow(old, new) }
        .onChange(of: overlaid) { show() }
        // A Subject mask added (from Area, a paste, a look) asks for the subject matte; it is found once per session.
        .onChange(of: model.recipe.masks.contains { $0.kind == .subject }) { _, wanted in
            guard wanted, opened, let renderer else { return }
            Task {
                await renderer.findMattes(for: negative, recipe: model.recipe, with: darkroom.matteMaker)
                if renderer.subject == .none { say(AreaWords.subjectLine(.none) ?? "") }
            }
        }
        .onChange(of: renderer?.reopenedSize) { _, s in if let s { aspect = s.width / s.height } }
        // A drag on a tool that has gone would otherwise stay open and join the next drag's undo step.
        .onChange(of: place) { spin.finish(); model.endGesture() }
        .onChange(of: chosen) { spin.finish(); model.endGesture() }
        .task(id: thumbnailKey) { await renderThumbnails() }
        // The finder's input: asked for when Repair opens (cached by the renderer), so a tap never waits for it. A lens-correction reopen asks again.
        .task(id: tab == .repair && asShot != nil ? model.recipe.optics.lensCorrection : nil) {
            if tab == .repair, asShot != nil { luma = await renderer?.luma() }
        }
        .task(id: line) {
            guard let said = line, !busy else { return }
            try? await Task.sleep(for: .seconds(said.count > 40 ? 3.5 : 1.8))
            if !Task.isCancelled, line == said { line = nil }
        }
        .onDisappear { glide.stop(); washing?.cancel() }
        .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK", action: close)
        }
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {}
        .paneSheet(isPresented: $recipes) { RecipesSheet(shelf: darkroom.shelf, model: model, ready: asShot != nil, preview: { [renderer, scale] in
                await renderer?.thumbnails($0, longEdge: Int((88 * scale).rounded())) ?? []
            }).recipeNotice() }
        .paneSheet(isPresented: $filmSheet) {
            FilmSheet(rollFilm: model.recipe.film.stockID, confirmation: { _ in nil }, pick: { _ in }) { filmSheet = false }
        }
    }

    static func reserved(_ geo: GeometryProxy) -> (CGRect?, [CGRect]) {
        if #available(iOS 27.1, *) {
            return (geo.reservedRegions(kind: .division).first?.frame, geo.reservedRegions(kind: .occlusion).map(\.frame))
        }
        return (nil, [])
    }

    /// Shows the first recipe and decodes the negative, once; the picture keeps the negative's own shape.
    private func open() async {
        // Once: a second open would drop the recipe shown to the first.
        guard longEdge > 0, !opened, let renderer else { return }
        opened = true
        let source = Source.chosen(for: negative)
        if let s = try? await darkroom.developer.fullSize(negative.id, source: source, lensCorrection: model.shown.optics.lensCorrection, cropped: false), s.width > 0, s.height > 0 {
            aspect = s.width / s.height
        }
        show()
        await renderer.open(negative.id, source: source, longEdge: longEdge, lensCorrection: model.shown.optics.lensCorrection)
        await renderer.findMattes(for: negative, recipe: model.recipe, with: darkroom.matteMaker)   // after the first picture: Vision never holds it up
    }

    // MARK: Moving about

    /// Opens a group, or with nil goes back a step: out of its page, then out of the group.
    private func go(_ to: EditorTab?) {
        spin.finish(); model.endGesture()
        withAnimation(Motion.of(Liquid.open, reduceMotion)) {
            if let to {
                // An area has light, colour and detail of its own; the rest of the tools are the whole photo's.
                if to != .area, !to.isLocal { chosen = nil }
                tab = to; folder = nil
            } else if folder != nil { folder = nil } else { tab = nil }
        }
        if to == .colour, area == nil, Self.mixerIsBrightnessOnly(model.recipe) { say("This film is black and white, so Colours changes only brightness.") }
    }

    func enter(_ f: Folder) { withAnimation(Motion.of(Liquid.open, reduceMotion)) { folder = f } }

    private func choose(_ id: String, _ all: [BarItem]) {
        guard let item = all.first(where: { $0.id == id }) else { return }
        if tab == .film, folder == nil {
            guard id != model.recipe.film.stockID, let s = stocks.first(where: { $0.id == id }) else { return }
            model.change { $0 = EditorModel.picking(s, in: $0) }          // rolled past or tapped: one undo step either way
            return
        }
        picked[place] = item.id
        if tab == .area { if id == "Whole photo" { chosen = nil } else if let u = UUID(uuidString: id) { chosen = u } }
        if tab == .repair, let k: SpotKind = id == "Heal" ? .heal : id == "Clone" ? .clone : nil { retouch.kind = k }
    }

    /// The next tool along, from a finger sliding up or down the photo.
    private func step(_ d: Int, _ all: [BarItem]) {
        guard let now = current(all), let i = all.firstIndex(where: { $0.id == now.id }), all.indices.contains(i + d) else { return }
        feel(.tick)
        choose(all[i + d].id, all)
    }

    /// Says a short line over the photo, and to VoiceOver.
    func say(_ s: String) {
        guard !s.isEmpty else { return }
        line = s
        AccessibilityNotification.Announcement(s).post()
    }

    /// Works something out from the photo, saying so meanwhile; `act` returns what to say after.
    func work(_ meanwhile: String, _ act: @escaping () async -> String?) {
        guard !busy else { return }
        busy = true; line = meanwhile
        Task {
            let after = await act()
            busy = false; line = after
            if let after { AccessibilityNotification.Announcement(after).post() }
        }
    }

    // MARK: The photo's way to a recipe

    /// The area tinted on the photo: the chosen one, while Area is open, unless the photo is shown before its edits.
    private var overlaid: UUID? { tab == .area && overlay && !model.comparing ? area?.id : nil }

    private func show() { renderer?.show(seen ?? model.shown, mask: overlaid) }

    /// Under a finger the photo is the recipe at once. An undo, a reset or Auto glides there, and a new film spreads up from the bar.
    private func follow(_ old: Recipe, _ new: Recipe) {
        let from = seen ?? old
        glide.stop(); seen = nil
        guard opened, asShot != nil, !reduceMotion, !model.comparing else { washing?.cancel(); washed = 1; return show() }
        if old.film.stockID != new.film.stockID { return wash(from) }
        guard !model.gesturing, from.crop == new.crop else { return show() }
        var t = 0.0
        glide.run { dt in
            t += dt / 0.32
            seen = t < 1 ? EditorModel.between(from, new, 1 - pow(1 - t, 3)) : nil
            show()
            return t < 1
        }
    }

    private func wash(_ from: Recipe) {
        washing?.cancel()
        washing = Task {
            let held = await renderer?.hold(from) ?? false
            guard !Task.isCancelled else { return }
            if held { var t = Transaction(); t.disablesAnimations = true; withTransaction(t) { washed = 0 } }
            show()
            if held { withAnimation(Liquid.spring(52, 14.5)) { washed = 1 } }
        }
    }

    /// What the strip's pictures depend on: the recipe outside the film, with its fade and push. Nil (wait) until the picture is open,
    /// while a drag is on, or with another group shown.
    private var thumbnailKey: Recipe? {
        guard tab == .film, asShot != nil, !model.gesturing else { return nil }
        return Self.thumbnailLook(model.recipe)
    }

    /// `recipe` less what a card sets itself (stock, strength, grain, grain size): the cards are drawn with the user's fade and push.
    static func thumbnailLook(_ recipe: Recipe) -> Recipe { EditorModel.picking(FilmStock.all[0], in: recipe) }

    private func renderThumbnails() async {
        guard let key = thumbnailKey, key != thumbnailsFor, let renderer else { return }
        try? await Task.sleep(for: .milliseconds(200))     // a tap run on the keys renders once
        guard !Task.isCancelled else { return }
        let recipes = stocks.map { s -> Recipe in
            var r = EditorModel.picking(s, in: model.recipe)
            r.film.grain = 0
            return r
        }
        let images = await renderer.thumbnails(recipes, longEdge: Int((96 * scale).rounded()))
        guard !Task.isCancelled, images.contains(where: { $0 != nil }) else { return }
        thumbnails = images
        thumbnailsFor = key
    }

    private func done() {
        guard !saving else { return }
        guard model.changed else { return close() }
        saving = true
        Task {
            defer { saving = false }
            let update: Task<EditSaved, Never>
            do { update = try await darkroom.saveEdit(model.id, recipe: model.saving) }
            catch { feel(.refused); failure = "The edit could not be saved."; return }
            feel(.shutterSnap)
            savedInLatitude = true
            await images.forget(model.id)
            // Photos gets 3 s to answer (an iCloud original can take minutes); after that the update finishes on its own and is logged.
            let saved = await Darkroom.result(of: update, within: .seconds(3))
            if case .inLatitudeOnly(let why)? = saved, !closed { notice = why } else { close() }
        }
    }

    /// Once: Back may close while Done still waits for Photos.
    private func close() {
        guard !closed else { return }
        closed = true
        onClose()
    }

    // MARK: Layout

    private func screen(_ layout: EditorLayout, height: CGFloat) -> some View {
        let ready = asShot != nil && !saving, all = ready ? items : [], now = current(all), i = partIndex(now)
        let part = now.flatMap { $0.parts.indices.contains(i) ? $0.parts[i] : nil }
        return ZStack(alignment: .topLeading) {
            picture(now, part, all)
                .modifier(Leaning(spin: spin, on: tab != .frame))
                .scaleEffect(saving && !reduceMotion ? 0.93 : 1)
                .animation(Motion.of(Liquid.spring(240, 18), reduceMotion), value: saving)
                .place(layout.picture)
            if tab != nil, ready {
                ToolWords(item: now, part: i, pick: { n in if let now { words[now.id] = now.parts[n].label } },
                          side: layout.standing ? (layout.words.midX < layout.strip.midX ? .trailing : .leading) : nil)
                    .place(layout.words)
                    .transition(.opacity)
                ToolStrip(items: all, selected: now?.id ?? "", choose: { choose($0, all) }, say: say,
                          rolling: { on in if tab == .film, folder == nil { if on { model.beginGesture() } else { model.endGesture() } } }, standing: layout.standing)
                    .id(place)
                    .modifier(Quiet(spin: spin))
                    .place(layout.strip)
                    .transition(.asymmetric(insertion: .identity, removal: reduceMotion ? .opacity : .offset(x: -70).combined(with: .opacity)))
            }
            LiquidBar(tabs: EditorTab.docked, tab: tab, inside: folder != nil, item: now, part: part, spin: spin, side: BarSide(mark: area.map { AreaWords.symbol($0.kind) } ?? .area, name: "Area", hint: "Chooses the part of the photo the edits are for.",
                                                                                                               lit: area != nil) { go(tab == .area ? nil : .area) }, changed: changedTabs,
                      rise: Self.rise(layout), standing: layout.standing, go: go)
                .disabled(!ready)
                .arrives(asShot != nil, from: layout.standing ? CGSize(width: layout.bar.midX < layout.picture.midX ? -90 : 90, height: 0) : CGSize(width: 0, height: 90))
                .place(layout.bar)
            EditorKeys(standing: layout.standing, ready: ready, saving: saving, canSave: !failed, canClose: !saving || savedInLatitude, asks: model.changed && !savedInLatitude, keeps: "The frame keeps its last saved look.",
                       canUndo: model.canUndo, canRedo: model.canRedo, undo: { spin.finish(); model.undo() }, redo: { spin.finish(); model.redo() }, close: close, done: done)
                .modifier(Quiet(spin: spin)).place(layout.keys)
            if let line {
                Text(line).font(.system(size: 15, weight: .medium)).multilineTextAlignment(.center).foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .glassEffect(.regular, in: .capsule)
                    .transition(reduceMotion ? .opacity : .offset(y: 14).combined(with: .opacity))
                    .frame(width: max(0, layout.picture.width - 24), height: max(0, layout.picture.height - 16), alignment: .bottom)
                    .offset(x: layout.picture.minX + 12, y: layout.picture.minY)
                    .allowsHitTesting(false).accessibilityHidden(true)       // announced
            }
        }
        .animation(Motion.of(Liquid.key, reduceMotion), value: line)
        .animation(Motion.of(Liquid.open, reduceMotion), value: place)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Over the tools, or on the open Duo sideways onto the photo beside them, clear of the finger.
    static func rise(_ l: EditorLayout) -> CGSize {
        if l.standing { return CGSize(width: l.bar.midX > l.words.midX ? l.words.minX - 110 - l.bar.midX : l.words.maxX + 110 - l.bar.midX, height: 0) }
        return CGSize(width: 0, height: -(l.twoPanes ? min(200, (l.bar.minY - l.keys.maxY) / 2 + 30) : 192))
    }

    // MARK: The photo

    private func picture(_ now: BarItem?, _ part: BarPart?, _ all: [BarItem]) -> some View {
        ZStack(alignment: .topLeading) {
            // The canvas stretches to its frame, so it and everything drawn over it take the picture's own shape, centred: the same
            // as the frame at rest, smaller inside it while a held gesture keeps the frame's shape.
            ZStack(alignment: .topLeading) { overPicture(now, part, all) }
                .aspectRatio(liveAspect, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .modifier(Swing(turns: model.shown.crop.quarterTurns, mirrored: model.shown.crop.flipped, aspect: liveAspect))
            pictureNotes
        }
    }

    @ViewBuilder private func overPicture(_ now: BarItem?, _ part: BarPart?, _ all: [BarItem]) -> some View {
        let live = asShot != nil && renderer?.fullSize != nil && !saving, editing = live && !model.comparing
        if let renderer {
            EditorCanvas(renderer: renderer, hdr: hdr, hint: tab == .area && area?.kind == .brush ? "Brush areas are painted by touch. The other kinds work with VoiceOver." : "",
                         compare: { model.comparing.toggle(); say(model.comparing ? "The original." : "With your edits.") })
            EditorCanvas(renderer: renderer, hdr: hdr, wash: true)
                .mask { WashCover(p: washed) }.opacity(washed < 1 ? 1 : 0)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
        // The window over the whole picture: handles in Frame, a thin line elsewhere. The original shows no crop.
        if editing, tab == .frame || model.recipe.crop.rect != CropWindowMath.unit {
            CropWindow(model: model, fullSize: fullSize, editing: tab == .frame)
        }
        let drawing = tab == .area ? area : nil
        if let m = drawing, m.kind == .brush, editing {
            // Painting needs a finger on the picture, so it is not offered under VoiceOver.
            if !voiceOver { BrushPad(model: model, id: m.id, brush: brush, fullSize: fullSize) }
        } else if tab == .repair, editing {
            // Spots are placed by touch, and each is an accessibility element, so the pad stays under VoiceOver.
            RetouchPad(model: model, settings: $retouch, fullSize: fullSize, luma: luma)
        } else if tab != .frame, live {
            // Under the shape's and the curve's own handles, and there while the original is held.
            PhotoTouch(spin: spin, dial: part?.dial, hold: { model.comparing = $0 }, step: { step($0, all) }, tap: aim(now))
        }
        if let m = drawing, m.kind == .linear || m.kind == .radial, editing { ShapePad(model: model, id: m.id, fullSize: fullSize) }
        if let c = openCurve, editing {
            CurvePlate(points: model.recipe[keyPath: c.key], colour: c.colour, channel: c.name, focus: $point,
                       begin: model.beginGesture, move: { setPoint(c.key, $0, $1) }, end: model.endGesture, reset: { model.resetTool(c.key) },
                       adjust: { i, d in setPoint(c.key, i, model.recipe[keyPath: c.key][i] + 0.01 * Double(d)) })
                .transition(reduceMotion ? .opacity : .scale(scale: 0.9, anchor: .bottom).combined(with: .opacity))
        }
    }

    @ViewBuilder private var pictureNotes: some View {
        if failed {
            Text("This frame could not be opened.").font(.system(size: 15)).foregroundStyle(GalleryStyle.labelColour)
                .multilineTextAlignment(.center).padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if asShot == nil {
            ZStack { if let still { Image(decorative: still, scale: 1).resizable().scaledToFit() }; ProgressView().tint(Color.white) }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        if model.comparing, asShot != nil {
            // Held: the photo says what it is showing.
            Text("Original").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.white).fixedSize()
                .padding(.horizontal, 12).padding(.vertical, 7).glassEffect(.regular, in: .capsule).padding(12)
                .allowsHitTesting(false).accessibilityHidden(true)               // announced
        }
    }
}

/// What steps back while the dial turns, so only the photo and the figure are left.
struct Quiet: ViewModifier {
    let spin: DialSpin
    func body(content: Content) -> some View {
        content.opacity(spin.turning ? 0.12 : 1).animation(.easeOut(duration: 0.2), value: spin.turning)
    }
}

/// Close at one end, Save at the other; Undo and Redo come out of Save when there is something to take back.
struct EditorKeys: View {
    let standing: Bool, ready: Bool, saving: Bool, canSave: Bool, canClose: Bool
    /// Closing would lose something: it asks first, and says what `keeps`.
    let asks: Bool, keeps: String
    let canUndo: Bool, canRedo: Bool
    let undo: () -> Void, redo: () -> Void, close: () -> Void, done: () -> Void
    @State private var discarding = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.feel) private var feel

    var body: some View {
        GlassEffectContainer(spacing: 6) {
            (standing ? AnyLayout(VStackLayout(spacing: EditorLayout.keyGap)) : AnyLayout(HStackLayout(spacing: 10))) {
                key(.close, "Close") { if asks { discarding = true } else { close() } }
                    // On the key, so the question points at the key that asked it.
                    .confirmationDialog("Discard your edits?", isPresented: $discarding, titleVisibility: .visible) {
                        Button("Discard Edits", role: .destructive, action: close)
                    } message: {
                        Text(keeps)
                    }
                    .disabled(!canClose)
                if standing { doneKey } else { Spacer(minLength: 0) }        // standing, Save is far from the tools
                if canUndo { key(.undo, "Undo", undo).disabled(!ready).transition(slid) }
                if canRedo { key(.redo, "Redo", redo).disabled(!ready).transition(slid) }
                if standing { Spacer(minLength: 0) } else { doneKey }
            }
        }
        .animation(Motion.of(Liquid.key, reduceMotion), value: canUndo).animation(Motion.of(Liquid.key, reduceMotion), value: canRedo)
    }
    private var slid: AnyTransition { reduceMotion ? .opacity : .offset(x: standing ? 0 : 54, y: standing ? -50 : 0).combined(with: .opacity) }

    private func key(_ m: Mark, _ label: String, _ act: @escaping () -> Void) -> some View {
        Button { feel(.keyClick); act() } label: { CameraMark(m, size: 20).foregroundStyle(.white).frame(width: 44, height: 44).contentShape(.circle) }
            .buttonStyle(PressStyle())
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel(label)
    }

    /// Save, the one lit key: the edit goes to Photos, then the editor closes.
    private var doneKey: some View {
        Button(action: done) {
            Group { if saving { ProgressView().tint(Color.onAccent) } else { CameraMark(.check, size: 20) } }
                .foregroundStyle(Color.onAccent).frame(width: 44, height: 44).contentShape(.circle)
        }
        .buttonStyle(PressStyle())
        .glassEffect(.regular.tint(.accentFill).interactive(), in: .circle)
        .accessibilityLabel(saving ? "Saving" : "Save")
        .disabled(saving || !canSave)
    }
}
