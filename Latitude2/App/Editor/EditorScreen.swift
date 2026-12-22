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
    @State private var picks: [EditorGroup: String] = [:]   // the cell each group's ring turns; none yet is the first; not saved
    @State private var forward = true                // the way the panels slide: to a tab on the right, or back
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
    @State private var hand = Preferences.hand
    private let haptics = ControlHaptics.shared
    @Namespace private var space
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
           let g = EditorGroup.allCases.first(where: { "\($0)" == name }) { _group = State(initialValue: [.effects, .detail, .optics].contains(g) ? EditorTab.holding(g).main : g) }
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

    /// The four plain tabs share one low panel, so the picture is large and stays put between them; a wheel, a curve or a list needs more.
    static func panelHeight(_ g: EditorGroup) -> CGFloat {
        switch g { case .film, .effects, .light, .detail, .colour, .crop, .optics: 200; default: EditorLayout.panelIdeal }
    }

    var body: some View { page.sideStripHost() }

    @ViewBuilder private var page: some View {
        // The insets come from a reader inside the safe area: one that ignores it reports zeros.
        GeometryReader { outer in
            let e = outer.safeAreaInsets
            GeometryReader { geo in
                let (fold, cutouts) = Self.reserved(geo)
                let layout = EditorLayout.resolve(size: geo.size, safe: Insets(top: e.top, left: e.leading, bottom: e.bottom, right: e.trailing),
                                                  fold: fold, cutouts: cutouts, pictureAspect: canvasAspect, hand: hand, panelHeight: Self.panelHeight(group))
                screen(layout)
                    .animation(Motion.of(Motion.slide, reduceMotion), value: layout)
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
            panel(layout.panel.height).disabled(!ready)
                // A drag on the panel being removed would otherwise stay open and join the next drag's undo step.
                .onChange(of: group) { model.endGesture() }
                .onChange(of: band) { model.endGesture() }
                .onChange(of: chosen) { model.endGesture() }
                .onChange(of: picks) { model.endGesture() }
                .frame(width: layout.panel.width, height: layout.panel.height).clipped()     // one page pushes the other out at the panel's own edges
                .place(layout.panel)
            tabs.place(layout.groups)
            HStack(spacing: EditorLayout.keyGap) {
                RowKey(symbol: .close, label: "Close") { if model.changed && !savedInLatitude { discarding = true } else { close() } }
                    // On the key, so the question points at the key that asked it.
                    .confirmationDialog("Discard your edits?", isPresented: $discarding, titleVisibility: .visible) {
                        Button("Discard Edits", role: .destructive, action: close)
                    } message: {
                        Text("The frame keeps its last saved look.")
                    }
                    .disabled(saving && !savedInLatitude)
                RowKey(symbol: .undo, label: "Undo", action: model.undo).disabled(!model.canUndo || !ready)
                RowKey(symbol: .redo, label: "Redo", action: model.redo).disabled(!model.canRedo || !ready)
                compareKey.disabled(!ready)
                moreKey.disabled(!ready)
            }
            .place(layout.actions)
            doneKey(word: layout.done.width >= 96).disabled(saving || failed).place(layout.done)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// The six tabs, evenly across the column.
    private var tabs: some View {
        let open = EditorTab.holding(group)
        return HStack(spacing: 0) {
            ForEach(EditorTab.allCases, id: \.self) { tab in
                let on = tab == open
                Button { haptics.play(.keyClick); go(to: tab.main) } label: {
                    VStack(spacing: 3) {
                        CameraMark(tab.symbol, size: CameraMark.row)
                        Text(tab.title).font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(on ? Color.amber : ControlStyle.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(.rect)
                }
                .buttonStyle(CellPress())
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// Opens a group, its panel coming in from the side it lies on.
    private func go(to g: EditorGroup) {
        guard g != group else { return }
        let all = EditorTab.allCases.flatMap(\.groups)
        forward = all.firstIndex(of: g) ?? 0 > all.firstIndex(of: group) ?? 0
        // The side is set a moment before, or the panel leaving would still go by the last one's.
        Task { withAnimation(Motion.of(Motion.slide, reduceMotion)) { group = g } }
    }

    /// What is wanted once a picture, not at every turn of a ring.
    private var moreKey: some View {
        Menu {
            Button { haptics.play(.keyClick); recipes = true } label: { Label { Text("Recipes") } icon: { Mark.recipe.image } }
            Button { haptics.play(.keyClick); model.copy() } label: { Label { Text("Copy edits") } icon: { Mark.copy.image } }
            Button { haptics.play(.lockBump); model.paste() } label: { Label { Text("Paste edits") } icon: { Mark.paste.image } }.disabled(!model.canPaste)
            Button {
                haptics.play(.autoStop)
                if group == .crop { model.resetCrop() } else { model.reset() }
            } label: { Label { Text(group == .crop ? "Reset crop" : "Reset all edits") } icon: { Mark.reset.image } }
        } label: { RowKey.face(.more) }
        .buttonStyle(PressStyle(onPress: { haptics.play(.keyClick) }))
        .accessibilityLabel("More")
        .accessibilityHint("Recipes, copy, paste and reset.")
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
            Text("Original").font(Barrel.din(16))
                .foregroundStyle(Color.white).lineLimit(1).fixedSize()
                .padding(.horizontal, 9).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 9).fill(Barrel.scrim.opacity(0.88)))
                .padding(14)
                .accessibilityHidden(true)               // the compare key's value says it
        }
    }

    /// Held, the picture shows the frame before any edit, with a badge on it; the glyph is amber while held.
    private var compareKey: some View {
        let held = model.comparing
        return RowKey.face(.compare)
            .foregroundStyle(held ? Color.amber : ControlStyle.text)
            .contentShape(.circle)
            .scaleEffect(held && !reduceMotion ? 0.94 : 1).animation(Motion.key, value: held)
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
                    CameraMark(.check, size: CameraMark.cell)
                    if word { Text("Save").font(.system(size: 16, weight: .semibold)) }
                }
            }
            .foregroundStyle(SettingsStyle.onAmber)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .keyMetal(in: .capsule, interactive: true, lit: true)
        .accessibilityLabel(saving ? "Saving" : "Save")
    }

    // MARK: Panel

    private func panel(_ height: CGFloat) -> some View {
        Group {
            switch group {
            case .curve: VStack(spacing: 6) { curve(\.curve, back: true) }
            case .grade:
                Deck(ring: ring) {
                    HStack(spacing: 6) {
                        backKey
                        ForEach(Self.tones.indices, id: \.self) { i in
                            GlassKey(title: Self.tones[i].name, on: i == tone, size: 14, fill: true) { model.endGesture(); forward = i > tone; Task { withAnimation(Motion.of(Motion.slide, reduceMotion)) { tone = i } } }
                        }
                    }
                    // As big as fits between the keys and the ring, so nothing needs a scroll to be seen whole.
                    wheel(Self.tones[tone].name, Self.tones[tone].key, side: min(168, max(64, height - ToolRing.height - 44 - 36 - 34)))
                        .frame(maxWidth: .infinity)
                        .id(tone)       // a new wheel per tone: a drag held across ends there
                        .transition(reduceMotion ? .opacity : .rail(from: forward ? .trailing : .leading))
                }
            case .masks:
                MaskPanel(model: model, hasDepth: renderer?.hasDepth ?? false, subject: renderer?.subject ?? .notAsked, chosen: $chosen, overlay: $overlay, brush: $brush, slider: ring) { AnyView(curve($0).frame(height: 300)) }
            case .retouch: RetouchPanel(model: model, settings: $retouch, luma: { [renderer] in await renderer?.luma() })
            default:
                Deck(ring: ring) {
                    if group == .film { StockStrip(chosen: model.recipe.film.stockID, thumbnails: thumbnails, pick: model.pick) }
                    if group == .crop { cropKeys }
                    if group == .mixer { mixerBands }
                    ToolCells(tools: rings, chosen: Binding(get: { ring?.label ?? "" }, set: { picks[group] = $0 }), actions: actions, rows: group == .film || group == .crop ? 1 : 2)
                    if group == .mixer, Self.mixerIsBrightnessOnly(model.recipe) {
                        Text("This film is black and white, so only Brightness changes it. Lower the film's strength to bring Hue and Saturation back.")
                            .font(.system(size: 14)).foregroundStyle(ControlStyle.muted)
                    } else if group == .mixer, band == .orange {
                        Text("Skin sits in orange. Keep brightness here and change hue freely.")
                            .font(.system(size: 14)).foregroundStyle(ControlStyle.muted)
                    }
                }
            }
        }
        .id(group)
        .transition(reduceMotion ? .opacity : .rail(from: forward ? .trailing : .leading))
    }

    /// The panel's rings, in the order of their cells: a tab's main group with the ones that have no page of their own.
    private var rings: [ToolRing] {
        switch group {
        case .film: (Tool.tools(.film) + Tool.tools(.effects)).map(ring)
        case .light: (Tool.tools(.light) + Tool.tools(.detail)).map(ring)
        case .colour: [temperature] + Tool.tools(.colour).map(ring)
        case .crop: (Tool.tools(.crop) + Tool.tools(.optics)).map(ring)
        // Brightness is the last of the Mixer's three.
        case .mixer: (Self.mixerIsBrightnessOnly(model.recipe) ? Array(Tool.mixer(band).suffix(1)) : Tool.mixer(band)).map(ring)
        default: Tool.tools(group).map(ring)
        }
    }
    private var ring: ToolRing? {
        let all = rings
        return all.first { $0.label == picks[group] } ?? all.first
    }

    /// The cells that open a page or change something in one tap.
    private var actions: [CellAction] {
        let r = model.recipe, c = r.crop
        switch group {
        case .film:
            return [CellAction(title: "Border", value: r.effects.border.title, on: r.effects.border != .none, hint: "Changes to the next border.") {
                        model.change { $0.effects.border = Self.next(border: $0.effects.border) }
                    },
                    CellAction(title: "Date", value: r.effects.dateStamp ? "On" : "Off", on: r.effects.dateStamp, hint: Self.stampHint(shotAt: negative.shotAt)) {
                        model.change { $0.effects.dateStamp.toggle() }
                    }]
        case .light:
            return [CellAction(title: "Curve", symbol: .curve, on: r.curve != Recipe.neutral.curve, hint: "Opens the curve.") { go(to: .curve) }]
        case .colour:
            return [CellAction(title: "Mixer", symbol: .mixer, on: r.mixer != Recipe.neutral.mixer, hint: "Opens eight colours to change one by one.") { go(to: .mixer) },
                    CellAction(title: "Grade", symbol: .grade, on: r.grade != Recipe.neutral.grade, hint: "Opens the colour wheels.") { go(to: .grade) }]
        case .crop:
            let box = CropGeometry(crop: c, fullSize: fullSize).transformedSize
            return [CellAction(title: "Turn", symbol: .turn, on: c.turned, enabled: Self.canTurn(c),
                               hint: CropWindowMath.isTall(c.rect, in: box) ? "Makes the crop wide." : "Makes the crop tall.") { model.turn(fullSize: fullSize) },
                    CellAction(title: "Rotate", symbol: .rotate, hint: "Turns the picture a quarter turn anti-clockwise.") { model.rotate(fullSize: fullSize) },
                    CellAction(title: "Flip", symbol: .flip, on: c.flipped, hint: "Mirrors the picture left to right.") { model.flip(fullSize: fullSize) },
                    // Reopens the negative with the new flag (the renderer does it); one undo step.
                    CellAction(title: "Lens fix", value: r.optics.lensCorrection ? "On" : "Off", on: r.optics.lensCorrection, hint: "Changes RAW pictures only.") {
                        model.change { $0.optics.lensCorrection.toggle() }
                    }]
        default: return []
        }
    }

    static func next(border b: FilmBorder) -> FilmBorder {
        let all = FilmBorder.allCases
        return all[((all.firstIndex(of: b) ?? 0) + 1) % all.count]
    }

    /// Back from Curve, Mixer or Grade to the tab's cells.
    private var backKey: some View {
        RowKey(symbol: .back, label: "Back to \(EditorTab.holding(group).title)") { go(to: EditorTab.holding(group).main) }.frame(width: 44, height: 44)
    }

    /// Shown in the date toggle's hint: the stamp prints the shot day, and a date the stamp cannot hold shows nothing.
    static func stampHint(shotAt: Date) -> String {
        StampDate(shotAt) == nil ? "This photo has no date." : "Shows the day the photo was taken."
    }

    /// The crop's own geometry, which the window moves with; the Crop tab also holds the lens corrections, which leave it alone.
    nonisolated static func movesCrop(_ t: Tool) -> Bool { Tool.tools(.crop).contains { $0.key == t.key } }

    private func ring(_ t: Tool) -> ToolRing {
        let lo = t.range.lowerBound, span = t.range.upperBound - lo
        let v = model.recipe[keyPath: t.key], crop = Self.movesCrop(t)
        func set(_ new: Double) {
            let snapped = Tool.snap(new, t)
            guard snapped != model.recipe[keyPath: t.key] else { return }
            // The crop's geometry moves the window with it and keeps it inside the picture.
            if crop { model.changeCrop(fullSize: fullSize) { c in var r = Recipe.neutral; r.crop = c; r[keyPath: t.key] = snapped; c = r.crop } }
            else { model.change { $0[keyPath: t.key] = snapped } }
        }
        let position = v.isFinite ? min(1, max(0, (v - lo) / span)) : 0   // a recipe file may hold any value
        return ToolRing(label: t.label, readout: Tool.readout(v, t), position: position, origin: lo < 0 ? 0.5 : 0,
                          begin: model.beginGesture, move: { set(lo + $0 * span) }, end: model.endGesture,
                          reset: { if crop { model.endGesture(); set(Recipe.neutral[keyPath: t.key]) } else { model.resetTool(t) } },
                          adjust: { set(model.recipe[keyPath: t.key] + Double($0) * t.step) }, hint: t.hint,
                        scale: scale(t), changed: abs(v - (t.resetsTo ?? Recipe.neutral[keyPath: t.key])) > t.step / 2, isLive: { model.gesturing })
    }

    /// The panel's sliders: the group's, the chosen band's for the Mixer, and in Crop the perspective pair only once asked for.
    /// A black and white film at full strength takes the Mixer's hue and saturation back out (the shader mixes them away), so only
    /// Brightness is offered.
    static func mixerIsBrightnessOnly(_ r: Recipe) -> Bool { FilmStock.stock(id: r.film.stockID).mono != nil && r.film.strength >= 1 }

    /// The Mixer's rings, and a mask's hue, carry the colours they move through.
    private func scale(_ t: Tool) -> RingScale {
        if group == .masks, t.label == "Hue" { return t.scale.tinted(stride(from: 0.0, through: 360, by: 60).map { Self.hueColour($0) }) }
        guard group == .mixer else { return t.scale }
        let i = MixerBand.allCases.firstIndex(of: band) ?? 0, all = MixerBand.allCases
        let prev = all[(i + all.count - 1) % all.count], next = all[(i + 1) % all.count]
        switch t.label {
        case "Hue": return t.scale.tinted([Self.bandColour(prev), Self.bandColour(band), Self.bandColour(next)])
        case "Saturation": return t.scale.tinted([Self.bandColour(band, chroma: 0), Self.bandColour(band)])
        default: return t.scale.tinted([Self.bandColour(band, lightness: 0.3), Self.bandColour(band), Self.bandColour(band, lightness: 0.92, chroma: 0.06)])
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
    }

    /// Absolute Kelvin; with none set the frame is as shot, which is also where the fill starts and where a double tap returns.
    private var temperature: ToolRing {
        let shot = asShot?.kelvin ?? WhitePoint.d65.kelvin
        let k = model.recipe.temperature ?? shot
        func set(_ new: Double) { if new != model.recipe.temperature { model.change { $0.temperature = new } } }
        return ToolRing(label: "Temperature", readout: Tool.readout(kelvin: k), position: Tool.slider(kelvin: k),
                          origin: Tool.slider(kelvin: shot),
                          begin: model.beginGesture, move: { set(Tool.kelvin(slider: $0)) }, end: model.endGesture,
                          reset: { model.resetTool(\.temperature) },
                          adjust: { d in
                              // Rounded to 50 K, a 1% move can land on the same figure near the warm end: move until it changes.
                              var s = Tool.slider(kelvin: k)
                              repeat { s += 0.01 * Double(d) } while Tool.kelvin(slider: s) == k && s > 0 && s < 1
                              set(Tool.kelvin(slider: s))
                        }, scale: .kelvin, changed: model.recipe.temperature != nil, isLive: { model.gesturing })
    }

    /// A swatch's value for VoiceOver: what the band is set to, or "Unchanged".
    static func swatchValue(_ s: MixerShift, selected: Bool) -> String {
        let parts = [("hue", s.hue), ("saturation", s.saturation), ("brightness", s.brightness)]
            .filter { $0.1 != 0 }.map { "\($0.0) \(Int((min(max($0.1, -1), 1) * 100).rounded()))" }   // as rendered; Int() traps on a huge value
        return ([selected ? "Selected" : nil].compactMap { $0 } + (parts.isEmpty ? ["Unchanged"] : parts)).joined(separator: ", ")
    }

    // Eight 28 pt swatches spread across the panel, each with a target 44 pt tall; the row scrolls sideways if the panel is narrower.
    private var mixerBands: some View {
        HStack(spacing: 6) {
            backKey
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) { swatches(spread: true) }
                ScrollView(.horizontal) { HStack(spacing: 0) { swatches(spread: false) } }.scrollIndicators(.hidden)
            }
        }
    }

    @ViewBuilder private func swatches(spread: Bool) -> some View {
        ForEach(MixerBand.allCases, id: \.self) { b in
            Button { haptics.play(.fullStop); withAnimation(Motion.of(Motion.slide, reduceMotion)) { band = b } } label: {
                Circle().fill(Self.bandColour(b))
                    .frame(width: 28, height: 28)
                    .overlay { if b == band { Circle().strokeBorder(ControlStyle.text, lineWidth: 2.5).padding(-5).matchedGeometryEffect(id: "band", in: space) } }
                    .frame(minWidth: 44, minHeight: 44)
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
    private func curve(_ curves: WritableKeyPath<Recipe, ToneCurves>, back: Bool = false) -> some View {
        let c = Self.channels[channel], key = curves.appending(path: c.key)
        return VStack(spacing: 8) {
            HStack(spacing: 6) {
                if back { backKey }
                ForEach(Self.channels.indices, id: \.self) { i in
                    GlassKey(title: Self.channels[i].name, on: i == channel, size: 14, fill: true) { channel = i }
                }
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

/// One round key of the editor's foot row, filling the square it is given.
struct RowKey: View {
    let symbol: Mark, label: String
    let action: () -> Void
    @Environment(\.feel) private var feel
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        Button(action: action) { Self.face(symbol) }
            .buttonStyle(PressStyle(onPress: { feel(.keyClick) }))
            .opacity(enabled ? 1 : 0.38)
            .accessibilityLabel(label)
    }
    static func face(_ symbol: Mark) -> some View {
        CameraMark(symbol).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(.rect)
    }
}
