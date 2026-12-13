import LatitudeKit
import SwiftUI

/// One frame in the editor, laid out as the mockup: keys, the live picture, the groups, the chosen group's tools, and the
/// actions that are always there. Two panes on a screen wider than tall. Nothing is saved until Done.
struct EditorScreen: View {
    private let negative: Negative, darkroom: Darkroom, images: FrameImages, onClose: () -> Void
    @State private var model: EditorModel
    @State private var renderer: EditorRenderer?
    @State private var group = EditorGroup.film
    @State private var channel = 0
    @State private var perspective = false           // Crop: the Vertical and Horizontal sliders shown; not saved
    @State private var band = MixerBand.red          // the Mixer panel's chosen band; not saved
    @State private var tone = 1                      // the Grade panel's chosen wheel, Midtones first; not saved
    @State private var chosen: UUID?                 // the Masks panel's chosen mask; not saved
    @State private var overlay = true                // the chosen mask tinted red; not saved
    @State private var brush = BrushSettings()       // the Masks panel's brush; not saved
    @State private var retouch = RetouchSettings()   // the Retouch panel's kind and size; not saved
    @State private var luma: LumaImage?              // the Retouch pad's finder input, read when the group opens; not saved
    @State private var aspect: CGFloat = 3 / 4
    @State private var longEdge = 0                  // the decode's long edge, set once from the first screen size
    @State private var opened = false
    @State private var hdr = Preferences.hdrOnScreen           // read as the editor appears, as the camera reads it
    @State private var saving = false
    @State private var savedInLatitude = false       // the store has the edit: Back just closes, Photos may still be updating
    @State private var closed = false
    /// Resets on cancel as well as on lift, so Compare never sticks on.
    @GestureState private var holdingCompare = false
    @State private var discarding = false
    @State private var recipes = false
    @State private var filmSheet = false             // debug screenshots only (LAT2_FILMSHEET)
    @State private var notice: String?               // saved, but not in Photos: said before closing
    @State private var failure: String?
    @State private var thumbnails: [CGImage?] = []   // one per stock, for the Film group's strip
    @State private var thumbnailsFor: Recipe?        // the recipe, film aside, they were rendered for
    @State private var haptics = ControlHaptics()    // made as the editor opens, so the first touch is not late
    @Environment(\.displayScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    static let channels: [(name: String, key: WritableKeyPath<ToneCurves, [Double]>, colour: Color)] = [
        ("All", \.all, ControlStyle.text), ("Red", \.red, Color(hex: 0xFF5A4A)),
        ("Green", \.green, Color(hex: 0x3FCF6A)), ("Blue", \.blue, Color(hex: 0x4F8DFF)),
    ]

    init(negative: Negative, darkroom: Darkroom, images: FrameImages, onClose: @escaping () -> Void) {
        self.negative = negative; self.darkroom = darkroom; self.images = images; self.onClose = onClose
        let model = EditorModel(negative: negative, darkroom: darkroom)
        _model = State(initialValue: model)
        _renderer = State(initialValue: (try? GPU.shared()).map { EditorRenderer(developer: darkroom.developer, gpu: $0) })
        #if DEBUG
        // LAT2_EDITOR=curve (debug builds) opens on that group, for screenshots.
        if let name = ProcessInfo.processInfo.environment["LAT2_EDITOR"],
           let g = EditorGroup.allCases.first(where: { "\($0)" == name }) { _group = State(initialValue: g) }
        // LAT2_COMPARE=1 opens with the picture before the edits shown, as if Compare were held.
        if ProcessInfo.processInfo.environment["LAT2_COMPARE"] == "1" { model.comparing = true }
        // LAT2_RECIPES=1 opens with the recipes sheet up; LAT2_FILMSHEET=1 with the film sheet (as a roll's), for screenshots.
        if ProcessInfo.processInfo.environment["LAT2_RECIPES"] == "1" { _recipes = State(initialValue: true) }
        if ProcessInfo.processInfo.environment["LAT2_FILMSHEET"] == "1" { _filmSheet = State(initialValue: true) }
        #endif
    }

    private var asShot: WhitePoint? {
        if case .ready(let w) = renderer?.state { return w }
        return nil
    }
    private var failed: Bool { renderer == nil || renderer?.state == .failed }

    /// The upright picture's size in pixels; read by the crop tools only once the picture is open (they are disabled before).
    private var fullSize: CGSize { renderer?.fullSize ?? CGSize(width: 1, height: 1) }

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

    /// Turn swaps a ratio against the picture; Original and Square have nothing to swap.
    static func canTurn(_ crop: Crop) -> Bool { crop.aspect != .original && crop.aspect != .square }

    var body: some View { page.sideStripHost().environment(\.feel) { [haptics] in haptics.play($0) } }

    @ViewBuilder private var page: some View {
        // The insets come from a reader inside the safe area: one that ignores it reports zeros.
        GeometryReader { outer in
            let e = outer.safeAreaInsets
            GeometryReader { geo in
                let (fold, cutouts) = Self.reserved(geo)
                let layout = EditorLayout.resolve(size: geo.size, safe: Insets(top: e.top, left: e.leading, bottom: e.bottom, right: e.trailing),
                                                  fold: fold, cutouts: cutouts, pictureAspect: canvasAspect)
                screen(layout)
                    .animation(reduceMotion ? nil : .smooth, value: layout)
                    .onChange(of: max(geo.size.width, geo.size.height), initial: true) { _, long in
                        // Builder's call 12: decoded once, at most 2048 px or the screen's long edge in pixels.
                        if longEdge == 0, long > 0 { longEdge = min(2048, Int((long * scale).rounded(.up))) }
                    }
            }
            .ignoresSafeArea()
        }
        .background(GalleryStyle.background)
        .tint(.amber)
        .task(id: longEdge) { await open() }
        .onChange(of: model.shown) { show() }
        .onChange(of: overlaid) { show() }
        // A Subject mask added (the Add key, a paste, a look) asks for the subject matte; it is found once per session.
        .onChange(of: model.recipe.masks.contains { $0.kind == .subject }) { _, wanted in
            guard wanted, opened, let renderer else { return }
            Task { await renderer.findMattes(for: negative, recipe: model.recipe, with: darkroom.matteMaker) }
        }
        .onChange(of: renderer?.reopenedSize) { _, s in if let s { aspect = s.width / s.height } }
        .task(id: thumbnailKey) { await renderThumbnails() }
        // The finder's input: asked for when Retouch opens (cached by the renderer), so a tap never waits for it. A lens-correction reopen asks again.
        .task(id: group == .retouch && asShot != nil ? model.recipe.optics.lensCorrection : nil) {
            if group == .retouch, asShot != nil { luma = await renderer?.luma() }
        }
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

    private static func reserved(_ geo: GeometryProxy) -> (CGRect?, [CGRect]) {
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

    /// The chosen mask in the Masks group, when it is a brush.
    private var brushMask: UUID? {
        guard group == .masks, let id = chosen, model.recipe.masks.contains(where: { $0.id == id && $0.kind == .brush }) else { return nil }
        return id
    }

    /// The mask tinted on the picture: the chosen one, in the Masks group, with Show mask on and Compare not held.
    private var overlaid: UUID? { group == .masks && overlay && !model.comparing ? chosen : nil }

    private func show() { renderer?.show(model.shown, mask: overlaid) }

    /// What the strip's pictures depend on: the recipe outside the Film group, with its fade and push. Nil (wait) until the
    /// picture is open, while a drag is on, or with another group shown.
    private var thumbnailKey: Recipe? {
        guard group == .film, asShot != nil, !model.gesturing else { return nil }
        return Self.thumbnailLook(model.recipe)
    }

    /// `recipe` less what a card sets itself (stock, strength, grain, grain size): the cards are drawn with the user's fade and push.
    static func thumbnailLook(_ recipe: Recipe) -> Recipe { EditorModel.picking(FilmStock.all[0], in: recipe) }

    private func renderThumbnails() async {
        guard let key = thumbnailKey, key != thumbnailsFor, let renderer else { return }
        try? await Task.sleep(for: .milliseconds(200))     // a tap run on the keys renders once
        guard !Task.isCancelled else { return }
        let recipes = FilmStock.all.map { s -> Recipe in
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
            catch { haptics.play(.refused); failure = "The edit could not be saved."; return }
            haptics.play(.shutterSnap)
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

    private func screen(_ layout: EditorLayout) -> some View {
        let ready = asShot != nil && !saving
        return ZStack(alignment: .topLeading) {
            picture.place(layout.picture)
            BarGlyph(symbol: "xmark", label: "Close") { if model.changed && !savedInLatitude { discarding = true } else { close() } }
                // On the key, so the question points at the key that asked it.
                .confirmationDialog("Discard your edits?", isPresented: $discarding, titleVisibility: .visible) {
                    Button("Discard Edits", role: .destructive, action: close)
                } message: {
                    Text("The frame keeps its last saved look.")
                }
                .disabled(saving && !savedInLatitude)
                .place(layout.back)
            BarGlyph(symbol: "arrow.uturn.backward", label: "Undo") { haptics.play(.keyClick); model.undo() }
                .opacity(model.canUndo ? 1 : 0.38).disabled(!model.canUndo || !ready)
                .place(layout.undo)
            BarGlyph(symbol: "arrow.uturn.forward", label: "Redo") { haptics.play(.keyClick); model.redo() }
                .opacity(model.canRedo ? 1 : 0.38).disabled(!model.canRedo || !ready)
                .place(layout.redo)
            compareKey.disabled(!ready).place(layout.compare)
            doneKey(word: layout.done.width >= 96).disabled(saving || failed).place(layout.done)
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(EditorGroup.allCases, id: \.self) { g in
                            GlassKey(title: g.title, on: g == group, quiet: true) { group = g }.id(g)
                        }
                    }
                    .padding(.horizontal, 12)
                }
                .scrollIndicators(.hidden)
                .onAppear { proxy.scrollTo(group, anchor: .center) }
                .onChange(of: group) { _, g in withAnimation(reduceMotion ? nil : .smooth) { proxy.scrollTo(g, anchor: .center) } }
            }
            .modifier(ToScreenEdges(on: !layout.twoPanes))
            // A drag on the panel being removed would otherwise stay open and join the next drag's undo step.
            .onChange(of: group) { model.endGesture() }
            .onChange(of: band) { model.endGesture() }
            .onChange(of: chosen) { model.endGesture() }
            .place(layout.groups)
            panel(layout.panel.height).disabled(!ready).padding(.horizontal, 4).place(layout.panel)
            HStack(spacing: 8) {     // the camera's 60 pt pitch
                // On the Duo these go to the side strip under Close, Undo and Redo, as every page's keys do.
                BarGlyph(symbol: "square.stack.3d.up", label: "Recipes") { haptics.play(.keyClick); recipes = true }
                BarGlyph(symbol: "doc.on.doc", label: "Copy Edits") { haptics.play(.keyClick); model.copy() }
                BarGlyph(symbol: "doc.on.clipboard", label: "Paste Edits") { haptics.play(.keyClick); model.paste() }
                    .disabled(!model.canPaste)
                BarGlyph(symbol: "arrow.counterclockwise", label: "Reset", hint: group == .crop ? "Resets the crop only." : "") {
                    haptics.play(.keyClick)
                    if group == .crop { model.resetCrop() } else { model.reset() }
                }
            }
            .disabled(!ready)
            .place(layout.actions)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var picture: some View {
        ZStack(alignment: .topLeading) {
            Color.black
            // The canvas stretches to its frame, so it and everything drawn over it take the picture's own shape, centred: the same
            // as the frame at rest, smaller inside it while a held gesture keeps the frame's shape.
            ZStack(alignment: .topLeading) { overPicture }
                .aspectRatio(liveAspect, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            pictureNotes
        }
    }

    @ViewBuilder private var overPicture: some View {
        if let renderer {
            EditorCanvas(renderer: renderer, hdr: hdr,
                         hint: brushMask == nil ? "" : "Brush masks are painted by touch. Brightness and colour masks work with VoiceOver.")
        }
        // The window over the whole picture: handles in the Crop group, a thin line elsewhere. Compare shows no crop.
        if asShot != nil, renderer?.fullSize != nil, !model.comparing,
           group == .crop || model.recipe.crop.rect != CropWindowMath.unit {
            CropWindow(model: model, fullSize: fullSize, editing: group == .crop && !saving)
        }
        // Painting needs a finger on the picture, so it is not offered under VoiceOver.
        if let id = brushMask, asShot != nil, renderer?.fullSize != nil, !model.comparing, !voiceOver, !saving {
            BrushPad(model: model, id: id, brush: brush, fullSize: fullSize)
        }
        // Spots are placed by touch, and each is an accessibility element, so the pad stays under VoiceOver.
        if group == .retouch, asShot != nil, renderer?.fullSize != nil, !model.comparing, !saving {
            RetouchPad(model: model, settings: $retouch, fullSize: fullSize, luma: luma)
        }
    }

    @ViewBuilder private var pictureNotes: some View {
        if failed {
            Text("This frame could not be opened.").font(.system(size: 15)).foregroundStyle(GalleryStyle.labelColour)
                .multilineTextAlignment(.center).padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if asShot == nil {
            ProgressView().tint(Color.white).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        if model.comparing, asShot != nil {
            // Hold to compare: the picture says what it is showing.
            Text("ORIGINAL · RELEASE TO RETURN").font(.system(size: 11, weight: .bold, design: .monospaced)).tracking(0.66)
                .foregroundStyle(Color.white).lineLimit(1).fixedSize()
                .padding(.horizontal, 9).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 9).fill(Color(hex: 0x1C2430).opacity(0.85)))
                .padding(14)
                .accessibilityHidden(true)               // the compare key's value says it
        }
    }

    /// Held, the picture shows the frame before any edit, with a badge on it; the glyph is amber while held.
    private var compareKey: some View {
        let held = model.comparing
        return BarGlyph.face("square.split.2x1")
            .foregroundStyle(held ? Color.amberText : ControlStyle.text)
            .instrumentGlass(in: .circle, interactive: true)
            .gesture(DragGesture(minimumDistance: 0).updating($holdingCompare) { _, h, _ in h = true })
            .onChange(of: holdingCompare) { _, h in model.comparing = h; if h { haptics.play(.lockBump) } }
            .accessibilityElement()
            .accessibilityLabel("Compare")
            .accessibilityHint("Hold to see the picture before your edits.")
            .accessibilityValue(held ? "Before your edits" : "")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.comparing.toggle() }   // VoiceOver cannot hold: a tap turns it on and off
    }

    /// Save, the one lit key, at the bottom row's right: the edit goes to the frame (and Photos), then the editor closes.
    /// Its check alone where the row is too narrow for the word.
    private func doneKey(word: Bool) -> some View {
        Button(action: done) {
            HStack(spacing: 6) {
                if saving {
                    ProgressView().tint(SettingsStyle.onAmber)
                } else {
                    Image(systemName: "checkmark").font(.system(size: 17, weight: .bold))
                    if word { Text("Save").font(.system(size: 17, weight: .semibold)) }
                }
            }
            .foregroundStyle(SettingsStyle.onAmber)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .instrumentGlass(in: .capsule, interactive: true, lit: true)
        .accessibilityLabel(saving ? "Saving" : "Save")
    }

    // MARK: Panel

    @ViewBuilder private func panel(_ height: CGFloat) -> some View {
        Group {
            if group == .curve {
                curve(\.curve)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if group == .film {
                            StockStrip(chosen: model.recipe.film.stockID, thumbnails: thumbnails, pick: model.pick)
                                .padding(.bottom, 2)
                        }
                        if group == .colour { temperature }
                        if group == .mixer { mixerBands }
                        if group == .grade {   // Balance first, so the wheel below it fills the rest and nothing needs a scroll
                            ForEach(panelTools, id: \.key) { slider($0) }
                            gradeWheels(height)
                        }
                        if group == .optics { lensCorrection }
                        if group == .crop { cropKeys }
                        if group == .effects { effectKeys }
                        if group == .masks {
                            MaskPanel(model: model, hasDepth: renderer?.hasDepth ?? false, subject: renderer?.subject ?? .notAsked, chosen: $chosen, overlay: $overlay, brush: $brush, slider: slider) { AnyView(curve($0).frame(height: 300)) }
                        }
                        if group == .retouch {
                            RetouchPanel(model: model, settings: $retouch, luma: { [renderer] in await renderer?.luma() })
                        }
                        // Keyed by key path, so a band change replaces the Mixer's sliders: a drag held across it ends there.
                        // Crop shows Straighten, and the perspective pair once Perspective is on.
                        if group != .grade { ForEach(panelTools, id: \.key) { slider($0) } }
                        if group == .crop { cropActions }
                        if group == .mixer, Self.mixerIsBrightnessOnly(model.recipe) {
                            Text("This film is black and white, so only Brightness changes it. Lower the film's strength to bring Hue and Saturation back.")
                                .font(.system(size: 14)).foregroundStyle(ControlStyle.muted).padding(.top, 4)
                        } else if group == .mixer, band == .orange {
                            Text("Skin sits in orange. Keep brightness here and change hue freely.")
                                .font(.system(size: 14)).foregroundStyle(ControlStyle.muted).padding(.top, 4)
                        }
                    }
                    .padding(.bottom, 8)
                }
                .scrollIndicators(.hidden)
                // Rows fade at the panel's edges instead of being cut, so it reads as a list that scrolls.
                .mask(VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 6)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 18)
                })
            }
        }
        .id(group)
        .transition(.opacity)
        .animation(.easeOut(duration: reduceMotion ? 0.12 : 0.2), value: group)
    }

    /// Reopens the negative with the new flag (the renderer does it); one undo step. RAW pictures only.
    private var lensCorrection: some View {
        Toggle("Lens correction", isOn: Binding(get: { model.recipe.optics.lensCorrection },
                                                 set: { on in model.change { $0.optics.lensCorrection = on } }))
            .font(.system(size: 13)).foregroundStyle(ControlStyle.text)
            .frame(minHeight: 44)
            .accessibilityHint("Changes RAW pictures only.")
    }

    /// Shown in the date toggle's hint: the stamp prints the shot day, and a date the stamp cannot hold shows nothing.
    static func stampHint(shotAt: Date) -> String {
        StampDate(shotAt) == nil ? "This photo has no date." : "Shows the day the photo was taken."
    }

    /// The next border style up (+1) or down (-1) the list, stopping at the ends.
    static func border(_ b: FilmBorder, stepped by: Int) -> FilmBorder {
        let all = FilmBorder.allCases, i = all.firstIndex(of: b) ?? 0
        return all[min(all.count - 1, max(0, i + by))]
    }

    /// The border keys, then the date toggle; each choice is one undo step.
    private var effectKeys: some View {
        let chosen = model.recipe.effects.border
        func pick(_ b: FilmBorder) { if b != model.recipe.effects.border { model.change { $0.effects.border = b } } }
        return VStack(spacing: 8) {
            HStack(spacing: 6) {
                ForEach(FilmBorder.allCases, id: \.self) { b in
                    GlassKey(title: b.title, on: b == chosen, size: 13) { pick(b) }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Film border")
            .accessibilityValue(chosen.title)
            .accessibilityAdjustableAction { d in
                switch d {
                case .increment: pick(Self.border(chosen, stepped: 1))
                case .decrement: pick(Self.border(chosen, stepped: -1))
                @unknown default: break
                }
            }
            Toggle("Date stamp", isOn: Binding(get: { model.recipe.effects.dateStamp },
                                               set: { on in model.change { $0.effects.dateStamp = on } }))
                .font(.system(size: 13)).foregroundStyle(.white)
                .frame(minHeight: 44)
                .accessibilityHint(Self.stampHint(shotAt: negative.shotAt))
        }
        .padding(.top, 8)
    }

    private func slider(_ t: Tool) -> ToolSlider {
        let lo = t.range.lowerBound, span = t.range.upperBound - lo
        let v = model.recipe[keyPath: t.key], crop = group == .crop
        func set(_ new: Double) {
            let snapped = Tool.snap(new, t)
            guard snapped != model.recipe[keyPath: t.key] else { return }
            // The crop's geometry moves the window with it and keeps it inside the picture.
            if crop { model.changeCrop(fullSize: fullSize) { c in var r = Recipe.neutral; r.crop = c; r[keyPath: t.key] = snapped; c = r.crop } }
            else { model.change { $0[keyPath: t.key] = snapped } }
        }
        let position = v.isFinite ? min(1, max(0, (v - lo) / span)) : 0   // a recipe file may hold any value
        return ToolSlider(label: t.label, readout: Tool.readout(v, t), position: position, origin: lo < 0 ? 0.5 : 0,
                          begin: model.beginGesture, move: { set(lo + $0 * span) }, end: model.endGesture,
                          reset: { if crop { model.endGesture(); set(Recipe.neutral[keyPath: t.key]) } else { model.resetTool(t) } },
                          adjust: { set(model.recipe[keyPath: t.key] + Double($0) * t.step) }, hint: t.hint,
                          style: trackStyle(t))
    }

    /// The panel's sliders: the group's, the chosen band's for the Mixer, and in Crop the perspective pair only once asked for.
    /// A black and white film at full strength takes the Mixer's hue and saturation back out (the shader mixes them away), so only
    /// Brightness is offered.
    static func mixerIsBrightnessOnly(_ r: Recipe) -> Bool { FilmStock.stock(id: r.film.stockID).mono != nil && r.film.strength >= 1 }

    private var panelTools: [Tool] {
        // Brightness is the last of the Mixer's three.
        if group == .mixer { return Self.mixerIsBrightnessOnly(model.recipe) ? Array(Tool.mixer(band).suffix(1)) : Tool.mixer(band) }
        if group == .crop, !perspective { return Array(Tool.tools(.crop).prefix(1)) }
        return Tool.tools(group)
    }

    /// Straighten is a ruler; the Mixer's sliders show the colour they move through; the rest fill amber from zero.
    private func trackStyle(_ t: Tool) -> TrackStyle {
        if t.key == \Recipe.crop.straighten { return .ruler }
        if group == .masks, t.label == "Hue" { return .gradient(stride(from: 0.0, through: 360, by: 60).map { Self.hueColour($0) }) }
        guard group == .mixer else { return .fill }
        let i = MixerBand.allCases.firstIndex(of: band) ?? 0, all = MixerBand.allCases
        let prev = all[(i + all.count - 1) % all.count], next = all[(i + 1) % all.count]
        switch t.label {
        case "Hue": return .gradient([Self.bandColour(prev), Self.bandColour(band), Self.bandColour(next)])
        case "Saturation": return .gradient([Self.bandColour(band, chroma: 0), Self.bandColour(band)])
        default: return .gradient([Self.bandColour(band, lightness: 0.3), Self.bandColour(band), Self.bandColour(band, lightness: 0.92, chroma: 0.06)])
        }
    }

    /// A band's colour in Display P3, at OKLCH lightness and chroma.
    static func bandColour(_ b: MixerBand, lightness: Float = 0.7, chroma: Float = 0.15) -> Color {
        hueColour(b.hue, lightness: lightness, chroma: chroma)
    }

    /// An OKLCH hue in degrees, in Display P3.
    static func hueColour(_ hue: Double, lightness: Float = 0.7, chroma: Float = 0.15) -> Color {
        let c = OKLab.p3(SIMD3(lightness, chroma * Float(cos(hue * .pi / 180)), chroma * Float(sin(hue * .pi / 180))))
        return Color(.displayP3, red: Double(encode(c.x)), green: Double(encode(c.y)), blue: Double(encode(c.z)))
    }

    /// The aspects, as a row of chips; each one undo step.
    private var cropKeys: some View {
        let c = model.recipe.crop
        return ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(CropAspect.allCases, id: \.self) { a in
                    GlassKey(title: a.title, on: a == c.aspect) { model.pick(a, fullSize: fullSize) }
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .padding(.bottom, 6)
    }

    /// Flip, Rotate, Turn and Perspective, as glyphs with a word under each; each one undo step but Perspective, which shows
    /// the Vertical and Horizontal sliders.
    private var cropActions: some View {
        let c = model.recipe.crop, box = CropGeometry(crop: c, fullSize: fullSize).transformedSize
        return HStack(spacing: 0) {
            ForEach(CropKey.allCases.reversed(), id: \.self) { k in
                switch k {
                case .turn:
                    LabelledGlyph(symbol: "rectangle.portrait.rotate", title: k.rawValue, on: c.turned) { model.turn(fullSize: fullSize) }
                        .opacity(Self.canTurn(c) ? 1 : 0.38).disabled(!Self.canTurn(c))
                        .accessibilityValue(CropWindowMath.isTall(c.rect, in: box) ? "Tall" : "Wide")
                case .rotate:
                    LabelledGlyph(symbol: "arrow.counterclockwise", title: k.rawValue) { model.rotate(fullSize: fullSize) }
                        .accessibilityValue("\((4 - c.quarterTurns) % 4 * 90) degrees anti-clockwise")
                        .accessibilityHint("Turns the picture a quarter turn anti-clockwise.")
                case .flip:
                    LabelledGlyph(symbol: "arrow.left.arrow.right", title: k.rawValue, on: c.flipped) { model.flip(fullSize: fullSize) }
                        .accessibilityValue(c.flipped ? "On" : "Off")
                        .accessibilityHint("Mirrors the picture left to right.")
                }
            }
            LabelledGlyph(symbol: "square.3.layers.3d", title: "Perspective", on: perspective) { perspective.toggle() }
                .accessibilityHint("Shows the vertical and horizontal perspective sliders.")
        }
        .padding(.top, 4)
    }

    /// Absolute Kelvin; with none set the frame is as shot, which is also where the fill starts and where a double tap returns.
    private var temperature: some View {
        let shot = asShot?.kelvin ?? WhitePoint.d65.kelvin
        let k = model.recipe.temperature ?? shot
        func set(_ new: Double) { if new != model.recipe.temperature { model.change { $0.temperature = new } } }
        return ToolSlider(label: "Temperature", readout: Tool.readout(kelvin: k), position: Tool.slider(kelvin: k),
                          origin: Tool.slider(kelvin: shot),
                          begin: model.beginGesture, move: { set(Tool.kelvin(slider: $0)) }, end: model.endGesture,
                          reset: { model.resetTool(\.temperature) },
                          adjust: { d in
                              // Rounded to 50 K, a 1% move can land on the same figure near the warm end: move until it changes.
                              var s = Tool.slider(kelvin: k)
                              repeat { s += 0.01 * Double(d) } while Tool.kelvin(slider: s) == k && s > 0 && s < 1
                              set(Tool.kelvin(slider: s))
                          })
    }

    /// A swatch's value for VoiceOver: what the band is set to, or "Unchanged".
    static func swatchValue(_ s: MixerShift, selected: Bool) -> String {
        let parts = [("hue", s.hue), ("saturation", s.saturation), ("brightness", s.brightness)]
            .filter { $0.1 != 0 }.map { "\($0.0) \(Int((min(max($0.1, -1), 1) * 100).rounded()))" }   // as rendered; Int() traps on a huge value
        return ([selected ? "Selected" : nil].compactMap { $0 } + (parts.isEmpty ? ["Unchanged"] : parts)).joined(separator: ", ")
    }

    // Eight 36 pt swatches spread across the panel, each with a 44 pt target; the row scrolls sideways if the panel is narrower.
    private var mixerBands: some View {
        VStack(spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) { swatches(spread: true) }
                ScrollView(.horizontal) { HStack(spacing: 0) { swatches(spread: false) } }.scrollIndicators(.hidden)
            }
            HStack {
                Text(band.title.uppercased()).galleryLabel()
                Spacer(minLength: 8)
                Text(Self.mixerIsBrightnessOnly(model.recipe) ? "BLACK AND WHITE · BRIGHTNESS ONLY" : "OKLCH · BRIGHTNESS HELD").galleryLabel()
            }
            .padding(.bottom, 4)
        }
    }

    @ViewBuilder private func swatches(spread: Bool) -> some View {
        ForEach(MixerBand.allCases, id: \.self) { b in
            Button { band = b } label: {
                Circle().fill(Self.bandColour(b))
                    .frame(width: 36, height: 36)
                    .overlay { if b == band { Circle().strokeBorder(ControlStyle.text, lineWidth: 2.5).padding(-5.5) } }
                    .frame(width: 44, height: 52)
                    .frame(maxWidth: spread ? .infinity : nil)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(b.title)
            .accessibilityValue(Self.swatchValue(model.recipe.mixer[b], selected: b == band))
            .accessibilityAddTraits(b == band ? .isSelected : [])
        }
    }

    /// Linear to Display P3's transfer curve (the sRGB one), clamped for drawing.
    static func encode(_ v: Float) -> Float {
        let x = min(1, max(0, v))
        return x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055
    }

    static let tones: [(name: String, key: WritableKeyPath<Recipe, GradeWheel>)] = [
        ("Shadows", \.grade.shadows), ("Midtones", \.grade.midtones), ("Highlights", \.grade.highlights),
    ]

    /// Shadows, Midtones and Highlights as three keys over one big wheel for the chosen one. The wheel is as big as fits under
    /// the keys in a panel `height` tall, up to 168 pt, so it never needs a scroll to be seen whole.
    private func gradeWheels(_ height: CGFloat) -> some View {
        // Balance above (56), the keys (44 + 10), the padding (12) and the wheel's name and reading (36) come out of the panel's height.
        let side = min(168, max(64, height - 56 - 44 - 10 - 12 - 36))
        return
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                ForEach(Self.tones.indices, id: \.self) { i in
                    GlassKey(title: Self.tones[i].name, on: i == tone, fill: true) { model.endGesture(); tone = i }
                }
            }
            wheel(Self.tones[tone].name, Self.tones[tone].key, side: side).id(tone)   // a new wheel per tone: a drag held across ends there
        }
        .padding(.top, 6).padding(.bottom, 6)
    }

    private func wheel(_ title: String, _ key: WritableKeyPath<Recipe, GradeWheel>, side: CGFloat) -> some View {
        let w = model.recipe[keyPath: key]
        func set(_ hue: Double, _ amount: Double) {
            let h = GradeWheelMath.wrapped((hue * 10).rounded() / 10), a = (amount * 100).rounded() / 100
            if h != model.recipe[keyPath: key].hue || a != model.recipe[keyPath: key].amount {
                // Leaf writes: a whole-wheel write would drop its unknown fields.
                model.change { $0[keyPath: key.appending(path: \.hue)] = h; $0[keyPath: key.appending(path: \.amount)] = a }
            }
        }
        return GradeWheelView(title: title, hue: w.hue, amount: w.amount,
                              begin: model.beginGesture, move: set, end: model.endGesture,
                              reset: { model.change { $0[keyPath: key.appending(path: \.amount)] = 0 } },
                              nudge: { dh, da in
                                  let now = model.recipe[keyPath: key]   // read at the action: two quick nudges must add up
                                  set(now.hue + dh, min(1, max(0, now.amount + da)))
                              }, side: side)
    }

    /// The channel keys over the plate for `curves`: the picture's, or a mask's.
    private func curve(_ curves: WritableKeyPath<Recipe, ToneCurves>) -> some View {
        let c = Self.channels[channel], key = curves.appending(path: c.key)
        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                ForEach(Self.channels.indices, id: \.self) { i in
                    GlassKey(title: Self.channels[i].name, on: i == channel) { channel = i }
                }
                Spacer(minLength: 0)
            }
            CurvePlate(points: model.recipe[keyPath: key], colour: c.colour, channel: c.name,
                       begin: model.beginGesture,
                       move: { i, v in
                           let v = (v * 100).rounded() / 100
                           if model.recipe[keyPath: key][i] != v { model.change { $0[keyPath: key][i] = v } }
                       },
                       end: model.endGesture,
                       reset: { model.resetTool(key) },
                       adjust: { i, d in
                           let v = min(1, max(0, ((model.recipe[keyPath: key][i] + 0.01 * Double(d)) * 100).rounded() / 100))
                           model.change { $0[keyPath: key][i] = v }
                       })
        }
        .padding(.bottom, 4)
    }
}

/// Upright on a phone the group chips run to the screen's edges, as the picture does. With a side strip (the Duo, folded or open)
/// or in the open Duo's right pane they stop at their column, clear of the strip's keys.
private struct ToScreenEdges: ViewModifier {
    let on: Bool
    @Environment(\.sideStrip) private var strip
    func body(content: Content) -> some View {
        let edges = on && !strip
        content.scrollClipDisabled(edges).padding(.horizontal, edges ? -12 : 0)
    }
}
