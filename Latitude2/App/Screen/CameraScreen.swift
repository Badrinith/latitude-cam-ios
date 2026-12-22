import AVFoundation
import LatitudeKit
import os
import StoreKit
import SwiftUI

/// Every sentence the screen can show, in one place, so they can be tested.
enum ScreenText {
    static let needsProRAWSentence = "RAW 48 needs ProRAW, which this camera does not have."
    /// "Hold still: exposing for 0.4 seconds." The shutter as the ladder labels it (1/3, 0.4, 1/2, 1): "second" for exactly 1.
    static func exposing(label: String) -> String { "Hold still: exposing for \(label) \(label == "1" ? "second" : "seconds")." }
    static let gettingReady = "Getting ready."
    static let savingStill = "Saving the photograph."
    static let cannotKeep = "Photographs cannot be kept. Restart Film-Prograph."
    static let openSettings = "Open Settings"
    static let filmNotLoaded = "The film could not be loaded."

    /// The share of lost highlights to a tenth of a percent ("2.1%"); nil below a tenth, or for a reading that is not a number.
    static func lostPercent(_ lost: Double) -> String? {
        guard lost.isFinite, lost >= 0.001 else { return nil }
        return String(format: "%.1f%%", min(lost, 1) * 100)
    }

    /// The large value over the picture while a ring turns ("ISO 800", "1/125", "5600 K", "Tint +8").
    static func big(_ face: KeyFace, _ key: ControlKey) -> String {
        switch key {
        case .iso: "ISO " + face.value
        case .tint: "Tint " + face.value
        case .whiteBalance: face.value.hasSuffix("K") ? face.value.dropLast() + " K" : face.value
        default: face.value
        }
    }

    static func status(_ s: FeedStatus) -> String? {
        switch s {
        case .running: nil
        case .starting: "Starting the camera"
        case .refused: "Film-Prograph can't use the camera. Allow it in Settings."
        case .noCamera: "This device has no camera Film-Prograph can use."
        case .paused(let reason): reason
        case .failed(let message): message
        }
    }
}

/// The camera screen: the live picture, whole, over the barrel of rings, the shutter and its keys.
struct CameraScreen: View {
    private let source: FrameSource
    private let renderer: ViewfinderRenderer
    private let capture: CaptureModel?               // nil until the store is open and started: the shutter refuses until then
    private let captureFailed: Bool                  // the store or GPU could not be opened
    private let gallery: GalleryModel?, images: FrameImages?   // nil until capture is open
    @State private var cover: Cover?                 // the gallery, the editor or settings, over the camera
    @State private var tap: AmbientTap?             // made once, on first appearance
    @State private var status: FeedStatus
    @State private var pictureSize: CGSize?          // the size of the frames arriving; nil until the first one
    @State private var shapeSeen: CGSize?            // the latest size reported, which `pictureSize` takes once it holds
    @State private var hand = Preferences.hand
    @State private var controls: ControlsModel?      // made once, on first appearance
    @State private var turn = DeviceTurnSource()     // how the phone is held, for the text while the interface is locked
    @State private var preview = QuickPreviewModel()
    @State private var lastShot: CGImage?            // the roll key's picture
    @State private var lensTurns = 0                 // bumped whenever a lens is chosen: the camera is not observable
    @State private var hinge = Hinge.none
    @State private var frontScreen = Preferences.frontScreen
    @State private var hdr = Preferences.hdrOnScreen          // the viewfinder and the front mirror in HDR
    @State private var panel: Panel?
    @State private var blink = false                 // the shutter's black, over the picture
    @State private var firstRun = FirstRunScreen.shouldShow(done: Preferences.firstRunDone)
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @Environment(\.requestReview) private var requestReview
    @Environment(\.feel) private var feel
    private static let log = Logger(subsystem: "com.latitude.cam.two", category: "screen")

    private enum Panel { case films, options }
    /// The gallery may open on a roll or a frame; the editor on the photograph just taken.
    private enum Cover: Identifiable {
        case gallery(start: GalleryRoute?), settings, edit(Negative)
        var id: String { switch self { case .gallery: "gallery"; case .settings: "settings"; case .edit: "edit" } }
    }

    init(source: FrameSource, renderer: ViewfinderRenderer, capture: CaptureModel?, captureFailed: Bool = false,
         gallery: GalleryModel? = nil, images: FrameImages? = nil) {
        self.source = source
        self.renderer = renderer
        self.capture = capture
        self.captureFailed = captureFailed
        self.gallery = gallery
        self.images = images
        _status = State(initialValue: source.status)
    }

    // In four steps, each within what the compiler type-checks in good time: the picture and controls, the pages over them, what follows
    // the capture, and what follows the controls and the app.
    private var stage: some View {
        // The insets come from a reader inside the safe area: one that ignores it reports zeros.
        GeometryReader { outer in
            let e = outer.safeAreaInsets
            // The whole screen, safe area included: the outer screen is held to portrait, the inner one rotates (OrientationPolicy).
            let whole = CGSize(width: outer.size.width + e.leading + e.trailing, height: outer.size.height + e.top + e.bottom)
            let locked = !OrientationPolicy.isLarge(whole)
            GeometryReader { geo in
                let safe = Insets(top: e.top, left: e.leading, bottom: e.bottom, right: e.trailing), degrees = DeviceTurn.shown(turn.degrees, locked: locked)
                let layout = BarrelLayout.resolve(size: geo.size, safe: safe, wide: pictureSize.map { $0.width > $0.height } ?? (geo.size.width > geo.size.height),
                                                  hand: hand, degrees: degrees, fold: hinge == .halfOpen ? Self.fold(geo) : nil)
                if let tap, let controls {
                    screen(layout, tap, controls)
                        .environment(\.uprightDegrees, degrees)
                        .animation(Motion.of(Motion.slide, reduceMotion), value: panel)
                        #if DEBUG
                        .onChange(of: "size \(geo.size) safe \(safe) picture \(String(describing: pictureSize)) \(layout)", initial: true) { _, inputs in
                            Self.log.notice("layout: \(inputs, privacy: .public)")
                            print("layout: \(inputs)")   // stdout, for `devicectl ... launch --console`
                        }
                        #endif
                }
            }
            .ignoresSafeArea()
            .onChange(of: locked, initial: true) { _, _ in OrientationPolicy.refresh() }
        }
        .environment(\.colorScheme, .dark)   // the camera stays dark whatever the system appearance
        .hingeState($hinge)
        .frontScreenMirror($frontScreen, hdr: hdr)
        .background(.black)
        .onAppear {
            guard tap == nil else { return }
            // The renderer was made on the shared GPU, so it exists here; without it the ambient copy still works on the CPU.
            let made = AmbientTap(source, device: (try? GPU.shared())?.device)
            tap = made
            if let camera = source as? CameraControl {
                let model = ControlsModel(camera: camera, feel: ControlHaptics.shared, reduceMotion: { UIAccessibility.isReduceMotionEnabled })
                #if DEBUG
                Self.demo(model)
                #endif
                controls = model
                wire()
            }
            if scenePhase == .active { begin(made) }   // the phase may have been seen before the tap existed
        }
    }

    private var pages: some View {
        stage
        .task(id: images != nil) { await findLastShot() }
        .onAppear { turn.start() }
        .onDisappear { turn.stop() }
        .fullScreenCover(isPresented: $firstRun, onDismiss: reopen) {
            FirstRunScreen { firstRun = false }.recipeNotice()
        }
        .fullScreenCover(item: $cover, onDismiss: reopen) { c in
            Group {
                if let gallery, let images, let capture {
                    switch c {
                    case .gallery(let start): GalleryScreen(model: gallery, images: images, darkroom: capture.darkroom, start: start,
                                                              onSettings: { cover = .settings }) { cover = nil }
                    case .settings: SettingsScreen(gallery: gallery, capture: capture, abilities: abilities, hand: $hand) { cover = nil }
                    case .edit(let n): EditorScreen(negative: n, darkroom: capture.darkroom, images: images) { cover = nil }
                    }
                }
            }
            .recipeNotice()
        }
    }

    private var followed: some View {
        pages
        .onChange(of: capture?.quick?.id) {
            preview.offer(capture?.quick)
            if let image = capture?.quick?.image { lastShot = image }
            // A photo kept: count it for the review prompt (AppReview), which never comes while a still is being saved.
            if let capture, capture.quick != nil,
               AppReview.photoKept(saving: capture.firing || capture.developing > 0 || controls?.isCapturing == true) { requestReview() }
        }
        // The camera stops while a page is over it, and the page turns with the phone.
        .onChange(of: cover != nil) { _, up in
            OrientationPolicy.pageIsUp = up
            if up { tap?.stop() }
            else if let capture { Task { await capture.refreshRoll() } }   // the gallery may have changed this roll's film
        }
        // The viewfinder shows the roll's film, without grain; set at start (wire) and whenever the roll changes.
        .onChange(of: capture?.roll) { renderer.recipe = capture?.liveRecipe ?? renderer.recipe }
    }

    private var marked: some View {
        followed
        // Lost highlights and shadows are marked only while a ring turns; sharp edges while the focus ring is up.
        .onChange(of: controls?.isTurning ?? false) { (_: Bool, on: Bool) in renderer.zebra = on && Preferences.warnClipping }
        .onChange(of: controls?.rings == .focus) { (_: Bool, _: Bool) in markFocus() }
        .onChange(of: controls?.isLocked ?? false) { (_: Bool, on: Bool) in if on { preview.dismiss() } }
        .onChange(of: controls?.shots ?? 0) { (_: Int, _: Int) in
            blink = true
            Task { try? await Task.sleep(for: .milliseconds(90)); blink = false }
        }
    }

    var body: some View {
        marked
        .onChange(of: HomeAction.waiting.action, initial: true) { runHomeAction() }
        .onChange(of: gallery != nil && images != nil) { runHomeAction() }
        .onChange(of: captureFailed) { wire() }
        .onChange(of: controls?.exposingLabel) { _, label in
            if let label { controls?.show("Hold still", saying: ScreenText.exposing(label: label)) }
        }
        .onChange(of: controls?.noticeSentence) { _, sentence in
            if let sentence { AccessibilityNotification.Announcement(sentence).post() }
        }
        .onChange(of: capture != nil) { _, ready in
            wire()
            #if DEBUG
            if ready, let capture, let controls { Self.demo(capture, controls) }
            if ready, let capture { Self.demoFilm(capture) { panel = $0 } }
            #endif
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                guard cover == nil, !firstRun else { break }   // the camera starts again when the cover closes
                if let tap { begin(tap) }
                if let capture {
                    capture.checkSpace()
                    Task { await capture.resume() }
                }
            case .background:
                controls?.cancelTimer()
                HomeAction.waiting.action = nil        // one that never got its turn is not kept for next time
                tap?.stop()
            default: break
            }
        }
    }

    /// A page closed: the camera starts again. A delete in the gallery may have taken a shot still waiting to develop, so the queue is
    /// looked at again. Settings may have asked for the tour again.
    private func reopen() {
        frontScreen = Preferences.frontScreen
        hdr = Preferences.hdrOnScreen
        markFocus()
        firstRun = FirstRunScreen.shouldShow(done: Preferences.firstRunDone)
        guard !firstRun, scenePhase == .active else { return }   // coming back to the app, or the tour's end, starts it instead
        if let tap { begin(tap) }
        if let capture { Task { await capture.resume() } }
        Task { await findLastShot() }
        runHomeAction()
    }

    /// The shortcut chosen on the app's icon, once the camera is ready. A page that is up is never closed for it, as the editor may
    /// hold unsaved work: the shortcut runs when the page closes.
    private func runHomeAction() {
        guard let action = HomeAction.waiting.action, let controls, let capture, gallery != nil, images != nil, cover == nil, !firstRun else { return }
        HomeAction.waiting.action = nil
        guard isFree() else { return }
        switch action {
        case .selfie:
            closePanel()
            if let front = (source as? LensCamera)?.lenses.first(where: \.front) { choose(front) }
        case .film: panel = .films
        case .pro:
            closePanel()
            controls.isPro = true
        case .last:
            Task {
                if let n = await capture.darkroom.store.allNegatives().last { open(.edit(n)) } else { controls.refuse("No photos yet.") }
            }
        }
    }

    /// The newest photograph, for the roll key.
    private func findLastShot() async {
        guard let images, let capture else { return }
        guard let last = await capture.darkroom.store.allNegatives().last else { lastShot = nil; return }
        if let image = await images.image(last.id, recipe: last.recipe, longEdge: 192) { lastShot = image }
    }

    /// Before capture is open, or while a still is being taken (the cover stops the session), a page refuses, as the shutter does.
    private func open(_ c: Cover) {
        guard isFree() else { return }
        preview.dismiss()
        closePanel()
        cover = c
    }

    private func show(_ p: Panel) {
        guard isFree() else { return }
        preview.dismiss()
        panel = p
    }

    /// True when nothing is being taken or still opening; otherwise says which.
    private func isFree() -> Bool {
        controls?.cancelTimer()
        guard gallery != nil, images != nil, capture != nil else {
            controls?.refuse(captureFailed ? ScreenText.cannotKeep : ScreenText.gettingReady)
            return false
        }
        if controls?.isCapturing == true {
            controls?.refuse(ScreenText.savingStill)
            return false
        }
        return true
    }

    /// The photograph just taken, in the editor; from its roll if it cannot be read.
    private func edit(_ shot: CaptureModel.Preview) {
        guard isFree(), let capture else { return }
        Task {
            if let n = await capture.darkroom.store.allNegatives().first(where: { $0.id == shot.id }) { open(.edit(n)) }
            else { open(.gallery(start: .roll(shot.roll))) }
        }
    }

    /// Callbacks first, then start, then read the status, so a status the source reports inside start() is not missed.
    /// The frame callback is set by ViewfinderView when it is made. CameraFeed checks permission again on every start,
    /// so allowing the camera in Settings takes effect when the app comes back.
    private func begin(_ tap: AmbientTap) {
        guard !firstRun else { return }                   // the first-run screen asks for the camera; it starts when that closes
        tap.onStatus = { status = $0 }
        // A switched camera's first frames arrive before their rotation (landscape on an upright phone): a shape is taken only once it has
        // held for 0.3 s, so the whole screen does not jump to the wide layout and back with each change of lens. The first shape is taken at once.
        tap.onShape = { size in
            shapeSeen = size
            guard pictureSize != nil else { pictureSize = size; return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                if shapeSeen == size { pictureSize = size }
            }
        }
        tap.start()
        status = tap.status
    }

    /// Joins the lens to the capture model. Before it exists the lens refuses with "Getting ready.", or says the store could not be opened.
    private func wire() {
        guard let controls else { return }
        controls.greyCardSample = { [renderer] in renderer.centreSample }
        controls.announce = { AccessibilityNotification.Announcement($0).post() }
        guard let capture else {
            let refusal = captureFailed ? ScreenText.cannotKeep : ScreenText.gettingReady
            controls.onFire = nil
            controls.shootingRefusal = { refusal }
            return
        }
        renderer.recipe = capture.liveRecipe
        capture.bins = { [renderer] in renderer.reading.bins }
        // The wait follows the held shutter: at 1" the viewfinder draws once a second.
        capture.snapshot = { [renderer, weak controls] in
            let request = renderer.requestSnapshot(timeout: ViewfinderRenderer.snapshotTimeout(shutter: controls?.shutterSeconds ?? 0))
            return { await request.value() }
        }
        // Shown over the whole picture for a moment, once, at fire time.
        capture.previewSnapshot = { [renderer, weak controls] in
            let request = renderer.requestSnapshot(timeout: ViewfinderRenderer.snapshotTimeout(shutter: controls?.shutterSeconds ?? 0), longEdge: 1400)
            return { await request.value() }
        }
        controls.onFire = { await capture.fire() }
        capture.white = { [weak controls] in controls?.capturedWhite }
        controls.frameLabel = { capture.roll?.frameLabel($0) ?? String(format: "%02d", $0) }
        controls.shootingRefusal = { capture.checkSpace() }   // the free space at most every 3 s; returns the refusal
        // fire() returns its own result, which ControlsModel shows; onResult carries only the develop queue's.
        capture.onResult = { [weak controls] in controls?.show($0) }
    }

    private var abilities: StillAbilities { (source as? StillCamera)?.stillAbilities ?? StillAbilities(sensorRAW: false, proRAW: false) }
    private var loadedStock: FilmStock { FilmStock.stock(id: capture?.roll?.stockID ?? CaptureModel.firstStock) }

    private func load(_ stock: FilmStock) {
        guard isFree(), let capture else { return }
        panel = nil
        Task {
            do { try await capture.load(stock); feel(.lockBump) } catch { controls?.refuse(ScreenText.filmNotLoaded) }
            renderer.recipe = capture.liveRecipe
        }
    }

    /// Sharp edges are marked while the focus ring is up, if the menu asks for it.
    private func markFocus() { renderer.peaking = controls?.rings == .focus && Preferences.peaking }

    private func closePanel() {
        panel = nil
        markFocus()
        renderer.recipe = capture?.liveRecipe ?? renderer.recipe     // a film only looked at goes back to the roll's
    }

    private func choose(_ lens: Lens) {
        guard let camera = source as? LensCamera, lens != camera.lens else { return }
        feel(.fullStop)
        camera.choose(lens)
        lensTurns += 1
    }

    private func screen(_ layout: BarrelLayout, _ tap: AmbientTap, _ controls: ControlsModel) -> some View {
        let camera = source as? LensCamera, _ = lensTurns, live = status == .running
        let picture = panel == nil ? layout.picture : layout.panelPicture, bins: () -> MeterReading = { [renderer] in renderer.reading }
        let lenses = Lens.sorted(camera?.lenses ?? [])
        let deck = DeckLayout(width: layout.deckTurn == 0 ? layout.deck.width : layout.deck.height, lenses: lenses.count, hasOptions: layout.options == nil)
        // The edge the thumb is at: the deck and the trays live behind it.
        let edge: Edge = layout.deckTurn == 0 ? .bottom : layout.deckTurn < 0 ? .trailing : .leading
        return ZStack(alignment: .topLeading) {
            ViewfinderView(renderer: renderer, source: tap, hdr: hdr)
                .overlay { FocusTap(feed: source as? CameraFeed, lensTurns: lensTurns) { feel(.keyClick) } }
                .overlay { if live { TurnedLayer { PictureOverlay(model: controls, film: loadedStock.name, bins: bins, live: live, hasReadouts: layout.readouts != nil || panel != nil) } } }
                .overlay { message }
                .overlay {
                    ZStack {
                    if let shot = preview.shot {
                        Image(decorative: shot.image, scale: 1).resizable().interpolation(.medium).scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: .infinity).background(.black)
                            .contentShape(.rect).onTapGesture { preview.dismiss() }
                            .accessibilityElement().accessibilityLabel("The photograph just taken").accessibilityHint("Goes back to the viewfinder.")
                            .accessibilityAddTraits(.isButton).accessibilityAction { preview.dismiss() }
                            // It is wound in from the top as the curtain clears, and goes down to the roll key, where it is kept.
                            .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .top),
                                                                              removal: .opacity.combined(with: .scale(scale: 0.12, anchor: layout.deck.minX > picture.midX ? .bottomTrailing : .bottomLeading))))
                    }
                    }
                    .clipped()
                    .animation(Motion.of(Motion.slide, reduceMotion), value: preview.shot?.id)
                }
                // The curtain: it falls across the frame and leaves at the other side, as a focal-plane shutter's does.
                .overlay {
                    ZStack { if blink { Color.black.transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .top), removal: .move(edge: .bottom))) } }
                        .animation(.easeInOut(duration: 0.07), value: blink).clipped().allowsHitTesting(false)
                }
                .place(picture)
                .transaction(value: picture.width > picture.height) { $0.animation = nil }   // a new shape snaps: a 3:4 to 4:3 tween would squash it
            CameraControlButton(model: controls, feed: source as? CameraFeed, lensTurns: $lensTurns)
            if let panel {
                Drawer(edge: edge, close: closePanel) {
                    switch panel {
                    case .films:
                        FilmsPanel(loaded: loadedStock.id, frame: capture?.frame ?? 0, preview: { renderer.recipe = CaptureModel.liveRecipe($0) }, load: load, close: closePanel)
                    case .options:
                        OptionsPanel(capture: capture, abilities: abilities, hand: $hand, front: hinge == .none ? nil : frontBinding,
                                     openSettings: { open(.settings) }, close: closePanel)
                    }
                }
                .place(layout.panel)
                .transition(.stowed(edge, travel: (edge == .bottom ? layout.panel.height : layout.panel.width) + 80, reduceMotion: reduceMotion))
                .zIndex(1)
            } else {
                BarrelDeck(model: controls, layout: deck, lenses: lenses, lens: camera?.lens, film: loadedStock, lastShot: lastShot, review: preview.shot,
                           chooseLens: choose, openRoll: { open(.gallery(start: nil)) }, openFilms: { show(.films) }, openOptions: { show(.options) },
                           edit: edit, see: { shot in open(.gallery(start: .roll(shot.roll))) })
                    .modifier(DeckTurn(degrees: layout.deckTurn))
                    .position(x: layout.deck.midX, y: layout.deck.midY)
                    .transition(.stowed(edge, travel: BarrelLayout.deckHeight + 60, reduceMotion: reduceMotion))
                if let options = layout.options { OptionsKey(press: controls.press) { show(.options) }.place(options).transition(.stowed(edge, travel: 380, reduceMotion: reduceMotion)) }
                if let r = layout.readouts { Readouts(model: controls, film: loadedStock.name, bins: bins, live: live, isRow: r.width > r.height * 2).place(r).transition(.stowed(.bottom, travel: r.height + 60, reduceMotion: reduceMotion)) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(Motion.of(Motion.slide, reduceMotion), value: preview.shot?.id)
    }

    private var frontBinding: Binding<Bool> { Binding { frontScreen } set: { frontScreen = $0; Preferences.frontScreen = $0 } }

    /// What the camera is doing, in the picture's centre, while it is not running.
    @ViewBuilder private var message: some View {
        if let text = ScreenText.status(status) {
            VStack(spacing: 16) {
                Text(text)
                    .font(.callout.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)
                if status == .refused, let settings = URL(string: UIApplication.openSettingsURLString) {
                    Button { openURL(settings) } label: {
                        Text(ScreenText.openSettings).font(.body.weight(.semibold))
                    }
                    .buttonStyle(BarrelKeyStyle(lit: true)).frame(width: 180, height: 48)
                }
            }
            .padding(24)
            .upright()
        }
    }

    #if DEBUG
    /// LAT2_DEMO_SHOTS=n fires n shots as soon as capture is ready, one after another, for screenshots of the pill while saving.
    /// Only a shot that was not simply saved shows its notice, so the SAVING count shows (LAT2_FAIL_CAPTURE=1 makes the first fail).
    private static func demo(_ capture: CaptureModel, _ controls: ControlsModel) {
        guard let n = ProcessInfo.processInfo.environment["LAT2_DEMO_SHOTS"].flatMap(Int.init), n > 0 else { return }
        Task {
            for _ in 0..<n {
                let result = await capture.fire()
                if case .saved = result { continue }
                controls.show(result)
            }
        }
    }

    /// LAT2_DEMO_FILM=<stock id> loads that film; LAT2_FILM_SHEET=1 then opens the films, LAT2_FILM_SHEET=options the options, for screenshots.
    private static func demoFilm(_ capture: CaptureModel, openSheet: @escaping @MainActor (Panel) -> Void) {
        let env = ProcessInfo.processInfo.environment
        guard env["LAT2_DEMO_FILM"] != nil || env["LAT2_FILM_SHEET"] != nil else { return }
        Task {
            for _ in 0..<50 where !capture.counted { try? await Task.sleep(for: .milliseconds(100)) }   // start() counts the roll's frames
            if let id = env["LAT2_DEMO_FILM"] { try? await capture.load(FilmStock.stock(id: id)) }
            if let sheet = env["LAT2_FILM_SHEET"] { openSheet(sheet == "options" ? .options : .films) }
        }
    }

    /// LAT2_DEMO_CONTROLS=n (0 shutter … 4 white balance) lights that key and steps its dial three stops off automatic (LAT2_DEMO_STEPS
    /// stops, if set); LAT2_RINGS=focus or white brings those rings up, for screenshots.
    private static func demo(_ model: ControlsModel) {
        let env = ProcessInfo.processInfo.environment
        if let rings = env["LAT2_RINGS"] { model.show(rings == "white" ? .white : .focus) }
        guard let n = env["LAT2_DEMO_CONTROLS"].flatMap(Int.init), let key = ControlKey(rawValue: n) else { return }
        model.light(key)
        let ladder = model.dial.ladders[key], steps = env["LAT2_DEMO_STEPS"].flatMap(Int.init) ?? 3
        model.step(ladder?.autoIndex == (ladder?.stops.count ?? 0) - 1 ? -steps : steps)   // away from an automatic stop at the end
    }
    #endif

    /// The Duo's fold across the screen, where iOS reports one.
    private static func fold(_ geo: GeometryProxy) -> CGRect? {
        if #available(iOS 27.1, *) { return geo.reservedRegions(kind: .division).first?.frame }
        return nil
    }
}

/// The deck stood on its end for the open Duo sideways, its words turned back to read upright.
private struct DeckTurn: ViewModifier {
    let degrees: Double
    func body(content: Content) -> some View {
        if degrees == 0 { content } else { content.environment(\.uprightDegrees, -degrees).rotationEffect(.degrees(degrees)) }
    }
}

extension View {
    /// The Duo's hinge (iOS 27.1): none on a phone, or while it is closed.
    @ViewBuilder func hingeState(_ hinge: Binding<Hinge>) -> some View {
        if #available(iOS 27.1, *) {
            onHingeChange { _, new in
                hinge.wrappedValue = switch new.hinge?.status {
                case .partiallyOpen?: .halfOpen
                case .fullyOpen?: .open
                default: .none
                }
            }
        } else {
            self
        }
    }
}
