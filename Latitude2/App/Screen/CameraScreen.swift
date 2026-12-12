import AVFoundation
import LatitudeKit
import os
import StoreKit
import SwiftUI

/// Every sentence the screen can show, in one place, so they can be tested.
enum ScreenText {
    /// One line: the film; then (while live, once there is a roll) the frame and either "SAVING n" while shots are developing or the
    /// format each shot is kept as, after any fallback ("Harvest 200 · Frame 12 · RAW + JPEG").
    static func pill(roll: Roll?, frame: Int, format: StillFormat, developing: Int, live: Bool) -> String {
        guard live, let roll else { return film(roll) }
        let state = developing > 0 ? "SAVING \(developing)" : format.title
        return film(roll) + " · Frame " + roll.frameLabel(frame) + " · " + state
    }
    /// Where the whole line does not fit (a small phone): the film and the frame ("Harvest 200 · 12").
    static func pillShort(roll: Roll?, frame: Int, live: Bool) -> String {
        guard live, let roll else { return film(roll) }
        return film(roll) + " · " + roll.frameLabel(frame)
    }
    /// A notice keeps the film and takes the rest of the line.
    static func pill(roll: Roll?, notice: String) -> String { film(roll) + " · " + notice }
    static func film(_ roll: Roll?) -> String { FilmStock.stock(id: roll?.stockID ?? CaptureModel.firstStock).name }

    static let needsProRAW = "NEEDS PRORAW"
    static let needsProRAWSentence = "RAW 48 needs ProRAW, which this camera does not have."
    /// "Hold still: exposing for 0.4 seconds." The shutter as the ladder labels it (1/3, 0.4, 1/2, 1): "second" for exactly 1.
    static func exposing(label: String) -> String { "Hold still: exposing for \(label) \(label == "1" ? "second" : "seconds")." }
    static let gettingReady = "Getting ready."
    static let savingStill = "Saving the photograph."
    static let cannotKeep = "Photographs cannot be kept. Restart Film-Prograph."
    static let openSettings = "Open Settings"
    static let filmNotLoaded = "The film could not be loaded."

    /// The meter's foot: the share of lost highlights to a tenth of a percent ("2.1%"); nil below a tenth, or for a reading that is not a number.
    static func lostPercent(_ lost: Double) -> String? {
        guard lost.isFinite, lost >= 0.001 else { return nil }
        return String(format: "%.1f%%", min(lost, 1) * 100)
    }

    /// The chip over the dial while it turns: the lit key's value as the readout writes it ("ISO 800", "1/125", "ƒ1.8", "5600 K").
    static func chip(_ face: KeyFace) -> String {
        switch face.name {
        case "ISO": "ISO " + face.value
        case "FOCUS": "FOCUS " + face.value
        case "WB": kelvin(face.value)
        default: face.value
        }
    }
    /// "5600K" as the readout writes it, "5600 K".
    static func kelvin(_ value: String) -> String { value.hasSuffix("K") ? value.dropLast() + " K" : value }

    /// "nothing lost" below a tenth of a percent (or for a reading that is not a number); otherwise a whole percentage, never "0% lost".
    static func reading(lost: Double) -> String {
        guard lost.isFinite, lost >= 0.001 else { return "nothing lost" }
        return "\(max(1, Int((min(lost, 1) * 100).rounded())))% lost"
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

/// The camera screen: the live picture at the layout's frame, with the meter, the reading, the status, the dial and the keys.
struct CameraScreen: View {
    private let source: FrameSource
    private let renderer: ViewfinderRenderer
    private let capture: CaptureModel?               // nil until the store is open and started: the lens refuses until then
    private let captureFailed: Bool                  // the store or GPU could not be opened
    private let gallery: GalleryModel?, images: FrameImages?   // nil until capture is open
    @State private var cover: Cover?                 // the gallery or settings, over the camera
    @State private var tap: AmbientTap?             // made once, on first appearance
    @State private var status: FeedStatus
    @State private var pictureSize: CGSize?          // the size of the frames arriving; nil until the first one
    @State private var shapeSeen: CGSize?            // the latest size reported, which `pictureSize` takes once it holds
    private var pictureIsWide: Bool? { pictureSize.map { $0.width > $0.height } }
    @State private var hand = Preferences.hand
    @State private var controls: ControlsModel?      // made once, on first appearance
    @State private var tilt = TiltSource()
    @State private var turn = DeviceTurnSource()     // how the phone is held, for the text while the interface is locked
    @State private var preview = QuickPreviewModel()
    @State private var lensTurns = 0                 // bumped by the camera switch, so the lens key shows the lens it chose
    @State private var hinge = Hinge.none            // the Duo's: open, the picture fills the screen; half open like a laptop, it splits at the fold
    @State private var frontScreen = Preferences.frontScreen
    @State private var hdr = Preferences.hdrOnScreen          // the viewfinder and the front mirror in HDR
    @State private var meterHeld = false             // a finger pressing on the meter: the zebra shows
    @State private var zebraOff: Task<Void, Never>?  // hides the zebra a moment after the last adjustment
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @Environment(\.requestReview) private var requestReview
    @Environment(\.dynamicTypeSize) private var type
    private static let log = Logger(subsystem: "com.latitude.cam.two", category: "screen")

    /// The gallery may open on a frame (the quick preview's).
    private enum Cover: Identifiable {
        case gallery(start: GalleryRoute?), settings
        var id: String { if case .gallery = self { "gallery" } else { "settings" } }
    }
    @State private var choosingFilm = false          // the film sheet is up
    @State private var swipeFilm: FilmStock?         // the film under a swipe across the picture; nil when none
    @State private var panelled = false              // a wide screen: the film sheet is a panel on the hand's side
    @Namespace private var sheetSource
    @State private var firstRun = FirstRunScreen.shouldShow(done: Preferences.firstRunDone)
    @State private var walk: Int?                     // the walkthrough's step while it is up
    @State private var walkWasPro = true              // Pro as it was before the walkthrough turned it on
    @State private var design = Preferences.design    // the chosen look; read again when settings closes
    @State private var shownDesign = Preferences.design   // what is drawn: the choice, or Classic where the choice does not fit
    @State private var hintsDone: Set<CameraDesign> = []  // hints dismissed this run
    @State private var winder: Winder?                // Loaded's wind lever while Loaded is shown; a new one, wound, each time it comes up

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

    var body: some View {
        // The insets come from a reader inside the safe area: one that ignores it reports zeros.
        GeometryReader { outer in
            let e = outer.safeAreaInsets
            // The whole screen, safe area included: the outer screen is held to portrait, the inner one rotates (OrientationPolicy).
            let whole = CGSize(width: outer.size.width + e.leading + e.trailing, height: outer.size.height + e.top + e.bottom)
            let locked = !OrientationPolicy.isLarge(whole)
            GeometryReader { geo in
                let (fold, cutouts) = reserved(geo)
                let safe = Insets(top: e.top, left: e.leading, bottom: e.bottom, right: e.trailing)
                let layout = CameraLayout.resolve(size: geo.size, safe: safe, fold: fold, cutouts: cutouts, pictureIsWide: pictureIsWide, hand: hand,
                                                  readingHeight: ReadingType(type).height, hinge: hinge)
                if let tap {
                    let shown = CameraDesign.shown(chosen: design, wide: layout.dial == .quarter, fold: fold, hinge: hinge)
                    let avoid = (fold.map { [$0] } ?? []) + cutouts
                    Group {
                        if shown == .classic { screen(layout, geo.size, tap, safe: safe, fold: fold, avoid: avoid) }
                        else { deckScreen(shown, geo.size, tap, safe: safe) }
                    }
                        .environment(\.colorScheme, .dark)   // the viewfinder stays dark whatever the system appearance
                        .environment(\.uprightDegrees, DeviceTurn.shown(turn.degrees, locked: locked))
                        .animation(reduceMotion ? nil : .smooth, value: layout)
                        .onChange(of: layout.dial == .quarter, initial: true) { _, wide in panelled = wide }
                        .onChange(of: shown, initial: true) { _, now in designShown(now) }
                        #if DEBUG
                        .onChange(of: "size \(geo.size) safe \(safe) fold \(String(describing: fold)) cutouts \(cutouts) picture wide \(String(describing: pictureIsWide)) picture size \(String(describing: pictureSize))", initial: true) { _, inputs in
                            Self.log.notice("layout inputs: \(inputs, privacy: .public)")
                            print("layout inputs: \(inputs)")   // stdout, for `devicectl ... launch --console`
                        }
                        #endif
                }
            }
            .ignoresSafeArea()
            .onChange(of: locked, initial: true) { _, _ in OrientationPolicy.refresh() }
        }
        .hingeState($hinge)
        .frontScreenMirror($frontScreen, hdr: hdr)
        .background(Color(hex: 0x05070A))   // the Liquid Glass background, round the picture
        .onAppear {
            guard tap == nil else { return }
            // The renderer was made on the shared GPU, so it exists here; without it the ambient copy still works on the CPU.
            let made = AmbientTap(source, device: (try? GPU.shared())?.device)
            tap = made
            if let camera = source as? CameraControl {
                let model = ControlsModel(camera: camera, feel: ControlHaptics(), reduceMotion: { UIAccessibility.isReduceMotionEnabled })
                #if DEBUG
                Self.demo(model)
                #endif
                controls = model
                wire()
            }
            if scenePhase == .active { begin(made) }   // the phase may have been seen before the tap existed
            startWalkthrough()
        }
        .onAppear { turn.start() }
        .onDisappear { tilt.stop(); turn.stop() }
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
                    }
                }
            }
            .recipeNotice()
        }
        .onChange(of: capture?.quick?.id) {
            preview.offer(capture?.quick)
            // A photo kept: count it for the review prompt (AppReview), which never comes while a still is being saved.
            if let capture, capture.quick != nil,
               AppReview.photoKept(saving: capture.firing || capture.developing > 0 || controls?.isCapturing == true) { requestReview() }
        }
        // The camera stops while the gallery or settings is up.
        .onChange(of: cover != nil) { _, up in
            if up { tap?.stop(); tilt.stop() }
            else if let capture { Task { await capture.refreshRoll() } }   // the gallery may have changed this roll's film
        }
        // A sheet on a phone and the folded Duo; a panel on the open Duo's hand side (see `screen`).
        .sheet(isPresented: Binding(get: { choosingFilm && !panelled }, set: { choosingFilm = $0 })) {
            filmSheet
        }
        // The viewfinder shows the roll's film, without grain; set at start (wire) and whenever the roll changes.
        .onChange(of: capture?.roll) { renderer.recipe = capture?.liveRecipe ?? renderer.recipe }
        // The zebra shows only while you adjust: a finger on the dial (isTurning already lingers 0.8 s) or on the meter, and 1 s after.
        .onChange(of: dialTurning) { (_: Bool, on: Bool) in zebra(on, after: 0.2) }
        .onChange(of: meterHeld) { (_: Bool, on: Bool) in zebra(on, after: 1) }
        .onChange(of: captureFailed) { wire() }
        .onChange(of: controls?.exposingLabel) { _, label in
            if let label { controls?.show("EXPOSING", saying: ScreenText.exposing(label: label)) }
        }
        .onChange(of: controls?.noticeSentence) { _, sentence in
            if let sentence { AccessibilityNotification.Announcement(sentence).post() }
        }
        .onChange(of: capture != nil) { _, ready in
            wire()
            #if DEBUG
            if ready, let capture, let controls { Self.demo(capture, controls) }
            if ready, let capture { Self.demoFilm(capture) { choosingFilm = true } }
            #endif
        }
        // No motion updates at all under Reduce Motion: started and stopped as the setting changes.
        .onChange(of: reduceMotion) { _, reduce in
            if reduce { tilt.stop() } else if scenePhase == .active { startTilt() }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                guard cover == nil, !firstRun else { break }   // the camera starts again when the cover closes
                if let tap { begin(tap) }
                startTilt()
                if let capture {
                    capture.checkSpace()
                    Task { await capture.resume() }
                }
            case .background:
                tap?.stop()
                tilt.stop()
            default: break
            }
        }
    }

    /// The gallery or settings closed: the camera starts again. Tilt reads its setting on start, so turning it off in settings
    /// takes effect here. A delete in the gallery may have taken a shot still waiting to develop, so the queue is looked at again.
    /// Settings may have asked for the tour again: it and the walkthrough are read afresh.
    private func reopen() {
        frontScreen = Preferences.frontScreen
        hdr = Preferences.hdrOnScreen
        let was = design
        design = Preferences.design
        winder?.auto = Preferences.autoWind
        firstRun = FirstRunScreen.shouldShow(done: Preferences.firstRunDone)
        guard !firstRun else { return }                   // the tour opens again; the camera starts when it closes
        if CameraDesign.shownStays(was: was, now: design, shown: shownDesign) { startWalkthrough() }
        guard scenePhase == .active else { return }       // coming back to the app starts it instead
        if let tap { begin(tap) }
        startTilt()
        if let capture { Task { await capture.resume() } }
    }

    /// Before capture is open, or while a still is being taken (the cover stops the session), the gallery and settings refuse, as the lens does.
    private func open(_ c: Cover) {
        guard gallery != nil, images != nil, capture != nil else {
            let sentence = captureFailed ? ScreenText.cannotKeep : ScreenText.gettingReady
            controls?.show(captureFailed ? "CANNOT KEEP" : "GETTING READY", saying: sentence)
            return
        }
        if let controls, controls.isCapturing {
            controls.show("SAVING", saying: ScreenText.savingStill)
            return
        }
        cover = c
    }

    /// What is drawn changed. Loaded comes up with a new winder, wound, whose refusal joins the shutter's; any other design drops it.
    /// The grey card and tilt follow Classic.
    private func designShown(_ now: CameraDesign) {
        shownDesign = now
        winder = now == .loaded ? Winder(auto: Preferences.autoWind) : nil
        wire()
        if now == .classic, scenePhase == .active, cover == nil, !firstRun { startTilt() } else { tilt.stop() }
        if now == .classic { startWalkthrough() } else { leaveWalkthrough() }   // it is drawn only over Classic
    }

    /// Tilt's 60 Hz motion updates, only while Classic is drawn (no design draws tilt) and never under Reduce Motion.
    private func startTilt() {
        if !reduceMotion, shownDesign == .classic { tilt.start() }
    }

    /// The walkthrough of the buttons, once, after the tour: Pro goes on for it, so the dial, the keys and reset show, and back after.
    private func startWalkthrough() {
        guard !firstRun, cover == nil, walk == nil, !Walkthrough.done, shownDesign == .classic, let controls else { return }
        walkWasPro = controls.isPro
        withAnimation(reduceMotion ? nil : .smooth) { controls.isPro = true; walk = 0 }
    }

    private func endWalkthrough() {
        Walkthrough.done = true
        withAnimation(reduceMotion ? nil : .smooth) { walk = nil; controls?.isPro = walkWasPro }
    }

    /// Classic gave way to another design mid-walkthrough: it stops, not done, and Pro goes back as it was.
    private func leaveWalkthrough() {
        guard walk != nil else { return }
        walk = nil
        controls?.isPro = walkWasPro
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

    /// Classic's grey card: a held shutter in Pro with WB lit reads the centre. The designs teach no such hold, so there it shoots.
    static func greyCardSample(shown: CameraDesign, renderer: ViewfinderRenderer) -> (() -> (centre: SIMD3<Double>, at: Double)?)? {
        shown == .classic ? { [renderer] in renderer.centreSample } : nil
    }

    /// Joins the lens to the capture model. Before it exists the lens refuses with "Getting ready.", or says the store could not be opened.
    private func wire() {
        guard let controls else { return }
        controls.greyCardSample = Self.greyCardSample(shown: shownDesign, renderer: renderer)
        controls.announce = { AccessibilityNotification.Announcement($0).post() }
        guard let capture else {
            let refusal = captureFailed ? ScreenText.cannotKeep : ScreenText.gettingReady
            controls.onFire = nil
            controls.shootingRefusal = winding { refusal }
            return
        }
        renderer.recipe = capture.liveRecipe
        capture.bins = { [renderer] in renderer.reading.bins }
        // The wait follows the held shutter: at 1" the viewfinder draws once a second.
        capture.snapshot = { [renderer, weak controls] in
            let request = renderer.requestSnapshot(timeout: ViewfinderRenderer.snapshotTimeout(shutter: controls?.shutterSeconds ?? 0))
            return { await request.value() }
        }
        // The preview card is 72 pt: about 3 x that, once, at fire time.
        capture.previewSnapshot = { [renderer, weak controls] in
            let request = renderer.requestSnapshot(timeout: ViewfinderRenderer.snapshotTimeout(shutter: controls?.shutterSeconds ?? 0), longEdge: 256)
            return { await request.value() }
        }
        controls.onFire = { await capture.fire() }
        capture.white = { [weak controls] in controls?.capturedWhite }
        controls.frameLabel = { capture.roll?.frameLabel($0) ?? String(format: "%02d", $0) }
        controls.shootingRefusal = winding { capture.checkSpace() }   // the free space at most every 3 s; returns the refusal
        // fire() returns its own result, which ControlsModel shows; onResult carries only the develop queue's.
        capture.onResult = { [weak controls] in controls?.show($0) }
    }

    /// The screen's refusal, then, while Loaded is shown, the winder's.
    private func winding(_ refusal: @escaping @MainActor () -> String?) -> @MainActor () -> String? { winder?.guarding(refusal) ?? refusal }

    private var abilities: StillAbilities { (source as? StillCamera)?.stillAbilities ?? StillAbilities(sensorRAW: false, proRAW: false) }

    /// The format the camera will really keep: the processed photo where it has no RAW.
    private var takenFormat: StillFormat { capture.map { StillPlan.plan($0.format, $0.size, abilities: abilities).format } ?? .heif }

    /// The film pill opens the film sheet; it refuses as the gallery does before capture is open or while a still is being taken.
    /// The film sheet: its glass grows out of the pill; with Reduce Motion it comes up plainly.
    @ViewBuilder private var filmSheet: some View {
        let sheet = Group { if let capture { FilmSheet(capture: capture, abilities: abilities, live: filmLook, scene: { [renderer] in renderer.reading }) { choosingFilm = false } } }.recipeNotice()
        if reduceMotion { sheet } else { sheet.navigationTransition(.zoom(sourceID: "pill", in: sheetSource)) }
    }

    /// The viewfinder's next frame developed in `stock`, small, for the film sheet's swatches.
    private func filmLook(_ stock: FilmStock) async -> CGImage? {
        await renderer.requestSnapshot(timeout: 0.3, longEdge: 240, recipe: CaptureModel.liveRecipe(stock)).value()
    }

    private func openFilm() { if filmCanChange() { choosingFilm = true } }

    private var loadedStock: FilmStock { FilmStock.stock(id: capture?.roll?.stockID ?? CaptureModel.firstStock) }

    private var dialTurning: Bool { controls?.isTurning ?? false }

    /// Shows the zebra at once, or hides it `after` seconds unless an adjustment started again.
    private func zebra(_ on: Bool, after seconds: Double) {
        zebraOff?.cancel()
        if on { renderer.zebra = true; return }
        zebraOff = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            renderer.zebra = dialTurning || meterHeld
        }
    }

    private func showSwipe(_ stock: FilmStock?) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) { swipeFilm = stock }
    }

    /// A sideways swipe across the picture steps through the films, one every 70 pt, the viewfinder showing each as it passes; lifted
    /// (`width` nil) on another film, that film loads.
    private func swipeAcross(_ width: CGFloat?) {
        guard let width else {
            if let s = swipeFilm, s.id != loadedStock.id { pickFilm(s) }
            showSwipe(nil)
            return
        }
        let next = FilmCartridge.film(from: loadedStock, by: -width * FilmCartridge.stride / 70)
        if next.id != (swipeFilm ?? loadedStock).id { controls?.detent(); renderer.recipe = CaptureModel.liveRecipe(next) }
        if swipeFilm?.id != next.id { showSwipe(next) }
    }

    /// A film either side, from the rail's neighbours or VoiceOver's swipe: one detent, and it loads.
    private func stepFilm(_ by: Int) {
        controls?.detent()
        pickFilm(FilmCartridge.film(from: loadedStock, by: CGFloat(by) * FilmCartridge.stride))
    }

    /// A swipe across the picture lifted on another film: load it. Refused, or failing, the viewfinder goes back to the roll's film.
    private func pickFilm(_ stock: FilmStock) {
        guard filmCanChange(), let capture else { renderer.recipe = capture?.liveRecipe ?? renderer.recipe; return }
        Task {
            do { try await capture.load(stock) } catch { controls?.show("NOT LOADED", saying: ScreenText.filmNotLoaded) }
            renderer.recipe = capture.liveRecipe
        }
    }

    private func filmCanChange() -> Bool {
        guard capture != nil else {
            controls?.show(captureFailed ? "CANNOT KEEP" : "GETTING READY", saying: captureFailed ? ScreenText.cannotKeep : ScreenText.gettingReady)
            return false
        }
        if let controls, controls.isCapturing {
            controls.show("SAVING", saying: ScreenText.savingStill)
            return false
        }
        return true
    }

    /// The quick preview: in the first free spot from the bottom, clear of the lens, the dial and every key, so it never blocks them.
    @ViewBuilder private func quickPreview(_ layout: CameraLayout, _ size: CGSize, safe: Insets, fold: CGRect?, avoid: [CGRect]) -> some View {
        if let shot = preview.shot, let card = QuickPreviewModel.place(layout: layout, size: size, safe: safe, avoid: avoid, fold: fold) {
            QuickPreviewCard(shot: shot) { preview.dismiss(); open(.gallery(start: .frame(roll: shot.roll, frame: shot.id))) }
                .frame(minWidth: 44, minHeight: 44)
                .place(card)
                .transition(reduceMotion ? .identity : .opacity)
        }
    }

    /// A design other than Classic: its own drawing over the same picture and the same controls model, with the camera control
    /// button and, the first time, its hint. Each design draws its own quick preview (Pop's print, Loaded's negatives).
    private func deckScreen(_ shown: CameraDesign, _ size: CGSize, _ tap: AmbientTap, safe: Insets) -> some View {
        ZStack(alignment: .topLeading) {
            if let controls {
                let deck = CameraDeck(
                    picture: AnyView(GeometryReader { geo in
                        // Fitted to the frames' own shape in whatever rect the design gives it; 3:4 upright until the first frame.
                        let fitted = CameraDeck.fit(CameraDeck.fitSize(seen: shapeSeen, held: pictureSize) ?? CGSize(width: 3, height: 4), in: geo.size)
                        ViewfinderView(renderer: renderer, source: tap, hdr: hdr)
                            .overlay { Self.designFocus(feed: source as? CameraFeed, lensTurns: lensTurns) }
                            .frame(width: fitted.width, height: fitted.height)
                            .position(x: fitted.midX, y: fitted.midY)
                            .transaction { $0.animation = nil }   // snaps to a new shape, as Classic's picture does: a tween would squash it
                    }
                    .contentShape(.rect)),   // the bars round the fitted picture still take the design's own taps (lower, close), not focus
                    controls: controls, capture: capture, film: loadedStock, size: size, safe: safe, hand: hand,
                    openGallery: { open(.gallery(start: nil)) }, openSettings: { open(.settings) }, openFilmSheet: openFilm,
                    onStepFilm: stepFilm, onStepLens: stepLens, onSetPro: { controls.isPro = $0 },
                    lens: (source as? LensCamera)?.lens, lenses: Lens.wheel((source as? LensCamera)?.lenses ?? []), preview: preview,
                    openShot: { shot in preview.dismiss(); open(.gallery(start: .frame(roll: shot.roll, frame: shot.id))) }, winder: winder)
                CameraDeck.view(for: shown, deck: deck)
                CameraControlButton(model: controls, feed: source as? CameraFeed, lensTurns: $lensTurns)
            }
            message.frame(width: size.width, height: size.height)
            if !hintsDone.contains(shown), !Preferences.hintSeen(shown) {
                DesignHint(design: shown) { withAnimation(reduceMotion ? nil : .smooth) { _ = hintsDone.insert(shown) } }
                    .frame(width: size.width, height: size.height)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: preview.shot?.id)
        .onChange(of: controls?.shots) { winder?.fired() }   // a shot leaves Loaded's lever to be wound
    }

    /// A design's focus tap, without Classic's sideways film swipe: no design shows the rail that explains it, and it would start a
    /// new roll mid-roll. Each design changes film with its own control.
    static func designFocus(feed: CameraFeed?, lensTurns: Int) -> FocusTap { FocusTap(feed: feed, lensTurns: lensTurns) }

    /// A design's lens step: every lens in the lens wheel's order (the front camera, then the back by zoom), round the list.
    private func stepLens(_ by: Int) {
        guard let camera = source as? LensCamera else { return }
        let all = Lens.wheel(camera.lenses)
        guard all.count > 1, let at = all.firstIndex(where: { $0 == camera.lens }) else { return }
        controls?.detent()
        camera.choose(all[((at + by) % all.count + all.count) % all.count])
        lensTurns += 1
    }

    private func screen(_ layout: CameraLayout, _ size: CGSize, _ tap: AmbientTap, safe: Insets, fold: CGRect?, avoid: [CGRect]) -> some View {
        // Nearer layers shift more (TiltShift): 2 / 4 / 6 / 9 pt for readings / status / dial / lens at full tilt (0.09 pt a unit of depth);
        // the other touchable layers are held to 6 pt.
        ZStack(alignment: .topLeading) {
            ViewfinderView(renderer: renderer, source: tap, hdr: hdr)
                .overlay { FocusTap(feed: source as? CameraFeed, lensTurns: lensTurns, swipe: swipeAcross) }
                .place(layout.frame)
                .transaction { $0.animation = nil }   // the picture snaps to its new frame; a 3:4 to 4:3 tween would squash it
            TimelineView(.periodic(from: .now, by: 1.0 / 8)) { _ in     // the reading changes about 7.5 times a second; faster only redraws the glass
                let live = status == .running
                let reading = live ? renderer.reading : .empty   // never waits: the last finished reading; none without a live picture
                ZStack(alignment: .topLeading) {
                    if layout.meter.height > 0 {
                        // The band is the live recipe's: its film, strength and push, so it follows a film change or a push at once.
                        let recipe = renderer.recipe, band = recipe.latitude
                        let fits = reading.span().map { Fit(scene: $0, film: band, lost: reading.lost).fits } ?? false
                        MeterView(reading: reading, band: band, film: FilmStock.stock(id: recipe.film.stockID).name)
                            .onLongPressGesture(minimumDuration: 0.15, perform: {}, onPressingChanged: { meterHeld = $0 })
                            // One soft tap when the scene first fits the film while you adjust; not again until it leaves.
                            .sensoryFeedback(.impact(flexibility: .soft), trigger: fits) { was, now in
                                !was && now && Preferences.clicks && (controls?.isTurning == true || meterHeld)
                            }
                            .place(layout.meter)
                    }
                    if live, layout.reading.height > 0, let controls {
                        Readout(model: controls, lost: reading.lost, match: capture?.lastMatch, type: ReadingType(type)).place(layout.reading)
                    }
                }
                .tilted(tilt, depth: 22)
            }
            message.frame(width: size.width, height: size.height)   // centred on the screen: the picture may be smaller than it
            statusPill.place(layout.status).tilted(tilt, depth: 44, touchable: true)
            if let controls {
                if controls.isPro {
                    DialView(model: controls, layout: layout, screen: size).tilted(tilt, depth: 67, touchable: true)
                        .transition(.opacity)
                    KeysLayer(model: controls, layout: layout).tilted(tilt, depth: 67, touchable: true)
                        .transition(.opacity)
                }
                CameraControlButton(model: controls, feed: source as? CameraFeed, lensTurns: $lensTurns)
                LensView(model: controls, renderer: renderer, layout: layout).tilted(tilt, depth: 100)   // its full 9 pt: see TiltShift
                Callout(model: controls).place(layout.callout.offsetBy(dx: 0, dy: Self.railDrop(layout, pro: controls.isPro))).tilted(tilt, depth: 67)
            }
            ZStack(alignment: .topLeading) { tools(layout) }
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .tilted(tilt, depth: 140, touchable: true)
            // The film rail: the loaded film, or the one under a swipe along it or across the picture.
            FilmRail(stock: swipeFilm ?? loadedStock, swiping: swipeFilm != nil,
                     snapshot: { [renderer] in await renderer.requestSnapshot(timeout: 0.3, longEdge: 384).value() },
                     previewBelow: hinge == .halfOpen,
                     open: openFilm, swipe: swipeAcross, step: stepFilm)
                .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: (swipeFilm ?? loadedStock).id)
                .place(layout.film.offsetBy(dx: 0, dy: Self.railDrop(layout, pro: controls?.isPro ?? false)))
                .tilted(tilt, depth: 44, touchable: true)
            quickPreview(layout, size, safe: safe, fold: fold, avoid: avoid)
            // On a wide screen (the open Duo) the film sheet is a panel on the hand's side of the fold, with the tools, not a sheet
            // across the fold.
            if choosingFilm, layout.dial == .quarter, let capture {
                Color.black.opacity(0.35)
                    .frame(width: size.width, height: size.height)
                    .contentShape(.rect)
                    .onTapGesture { choosingFilm = false }
                    .accessibilityHidden(true)
                FilmSheet(capture: capture, abilities: abilities, live: filmLook, scene: { [renderer] in renderer.reading }) { choosingFilm = false }
                    .recipeNotice()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(ControlStyle.plate, in: .rect(cornerRadius: 32))
                    .clipShape(.rect(cornerRadius: 32))
                    .accessibilityAddTraits(.isModal)
                    .accessibilityAction(.escape) { choosingFilm = false }
                    .place(Self.panel(layout: layout, size: size, safe: safe, fold: fold))
                    .transition(reduceMotion ? .opacity : .move(edge: hand == .right ? .trailing : .leading).combined(with: .opacity))
            }
            if walk != nil {
                WalkthroughOverlay(stops: Walkthrough.stops(layout: layout, lenses: ((source as? LensCamera)?.lenses.count ?? 0) > 1),
                                   size: size, safe: safe, fold: fold, step: Binding { walk ?? 0 } set: { walk = $0 }, finish: endWalkthrough)
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: preview.shot?.id)
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: choosingFilm)
    }

    /// The camera's panel on a wide screen: the half on the dial's side of the screen (past the fold, where there is one), inside the
    /// safe area, 8 pt in.
    static func panel(layout: CameraLayout, size: CGSize, safe: Insets, fold: CGRect?) -> CGRect {
        let right = layout.dialCentre.x > size.width / 2
        let x0 = right ? max(size.width / 2, fold?.maxX ?? 0) + 8 : safe.left + 8
        let x1 = right ? size.width - safe.right - 8 : min(size.width / 2, fold?.minX ?? size.width) - 8
        let y0 = safe.top + 8, y1 = size.height - max(safe.bottom, 8)
        return CGRect(x: x0, y: y0, width: max(0, x1 - x0), height: max(0, y1 - y0))
    }

    /// With Pro off the dial is gone: the film rail (and the callout over it) settles down into its room, 20 pt over the lens, never
    /// past a readout under it. Pro on, or nothing freed below, it stays.
    static func railDrop(_ layout: CameraLayout, pro: Bool) -> CGFloat {
        guard !pro else { return 0 }
        let film = layout.film
        var floor = layout.lens.minY - 20
        if layout.reading.height > 0, layout.reading.minY >= film.maxY { floor = min(floor, layout.reading.minY - 8) }
        return max(0, floor - film.maxY)
    }

    /// The 52 pt glass circles, in the layout's slots: settings, Pro (the manual controls), the gallery, Pro's reset, and on a wide
    /// screen the hand swap. `layout[.lens]` is kept free for the lens picker.
    @ViewBuilder private func tools(_ layout: CameraLayout) -> some View {
        let pro = controls?.isPro ?? false, side = CameraLayout.toolSide
        toolButton("gearshape", label: "Settings") { open(.settings) }
        .place(layout[.settings])
        Button { withAnimation(reduceMotion ? nil : .spring(duration: 0.55, bounce: 0.18)) { controls?.isPro.toggle() } } label: {   // the rail glides as the dial goes
            Text("PRO").font(.system(size: 14, weight: .bold, design: .monospaced)).tracking(0.4)
                .foregroundStyle(pro ? Color.onAmber : .white)
                .lineLimit(1).minimumScaleFactor(0.6)
                .dynamicTypeSize(...DynamicTypeSize.large)    // a fixed 52 pt cap: the large content viewer has the word
                .upright()
        }
        .buttonStyle(Keycap(lit: pro, size: side) { controls?.press() })
        .accessibilityLabel("Pro controls")
        .accessibilityValue(pro ? "on" : "off, automatic")
        .accessibilityHint("Shows the manual controls. Off, the camera sets exposure, focus and white balance itself.")
        .accessibilityShowsLargeContentViewer { Text("PRO") }
        .place(layout[.pro])
        toolButton("photo.on.rectangle", label: "Photos") { open(.gallery(start: nil)) }
        .place(layout[.gallery])
        if pro, let controls {
            toolButton("arrow.counterclockwise", label: ControlsModel.resetSentence, clicks: false) {   // the reset plays its own click
                withAnimation(reduceMotion ? nil : .smooth) { controls.resetToAutomatic() }
            }
            .accessibilityHint("Sets every key back to automatic.")
            .place(layout[.reset])
            .transition(.opacity)
        }
        let wheel = layout.openWheel()
        LensPicker(camera: source as? LensCamera, onChoose: { lensTurns += 1 }, row: layout[.flip].width == 0, turns: lensTurns,
                   onStep: { controls?.detent() }, open: wheel.size, lift: layout[.lens].midY - wheel.midY) { controls?.press() }
            .place(layout[.lens]).zIndex(1)   // opened out over the picture, clear of the dial
        if layout[.flip].width > 0, let camera = source as? LensCamera, let front = camera.lenses.first(where: \.front),
           let back = Lens.nextBack(after: nil, in: Lens.sorted(camera.lenses)) {
            // The camera switch: the front camera, or back to the wide. The lens key reads the camera afresh after it.
            toolButton("arrow.triangle.2.circlepath.camera", label: "Switch camera") {
                camera.choose(camera.lens?.front == true ? back : front)
                lensTurns += 1
            }
            .accessibilityValue(camera.lens?.front == true ? "front" : "back")
            .place(layout[.flip])
        }
        if hinge != .none, let last = layout.tools.filter({ $0.width > 0 }).max(by: { $0.maxY < $1.maxY }) {
            // Open or half open, the front-screen viewfinder's key, one slot under the tools: lit while the outside screen shows it.
            Button {
                frontScreen.toggle()
                Preferences.frontScreen = frontScreen
                controls?.show(frontScreen ? "FRONT ON" : "FRONT OFF",
                               saying: frontScreen ? "The front screen shows the viewfinder." : "The front screen is off.")
            } label: {
                Image(systemName: "rectangle.portrait.on.rectangle.portrait").font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(frontScreen ? Color.onAmber : .white)
                    .dynamicTypeSize(...DynamicTypeSize.large).upright()
            }
            .buttonStyle(Keycap(lit: frontScreen, size: CameraLayout.toolSide) { controls?.press() })
            .accessibilityLabel("Viewfinder on the front screen")
            .accessibilityValue(frontScreen ? "on" : "off")
            .accessibilityHint("Shows the picture on the outside screen, so the people you photograph can see it.")
            .accessibilityShowsLargeContentViewer { Label("Front screen", systemImage: "rectangle.portrait.on.rectangle.portrait") }
            .place(last.offsetBy(dx: 0, dy: last.height + 8))
        }
        if let swap = layout.swap {
            toolButton("arrow.left.arrow.right", label: "Move the controls to the other side") {
                hand = hand == .right ? .left : .right
                Preferences.hand = hand
            }
            .place(swap)
        }
    }

    private func toolButton(_ symbol: String, label: String, clicks: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 22, weight: .semibold)).foregroundStyle(.white)
                .dynamicTypeSize(...DynamicTypeSize.large).upright()
        }
        .buttonStyle(Keycap(size: CameraLayout.toolSide) { if clicks { controls?.press() } })
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer { Label(label, systemImage: symbol) }
    }

    /// What the camera is doing, in the screen's centre, while it is not running.
    @ViewBuilder private var message: some View {
        if let text = ScreenText.status(status) {
            VStack(spacing: 16) {
                Text(text)
                    .font(.callout.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)
                if status == .refused, let settings = URL(string: UIApplication.openSettingsURLString) {
                    Button { openURL(settings) } label: {
                        Text(ScreenText.openSettings).frame(minHeight: 44)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .tint(.amberDeep)
                }
            }
            .padding(24)
            .upright()
        }
    }

    private var statusPill: some View {
        let live = status == .running
        let notice = controls?.notice
        let text = notice.map { ScreenText.pill(roll: capture?.roll, notice: $0) }
            ?? ScreenText.pill(roll: capture?.roll, frame: capture?.frame ?? 0, format: takenFormat, developing: capture?.developing ?? 0, live: live)
        let short = notice.map { ScreenText.pill(roll: capture?.roll, notice: $0) } ?? ScreenText.pillShort(roll: capture?.roll, frame: capture?.frame ?? 0, live: live)
        let spoken = controls?.noticeSentence ?? text
        let (band, _) = FilmCartridge.colours(loadedStock.family)
        return Button { openFilm() } label: {
            // The film key: a 52 pt glass capsule filling its slot between settings and Pro, with the film's band dot, and the keys'
            // side wall and shadow under it so the three read as one row of the same raised keys.
            HStack(spacing: 8) {
                Circle().fill(band).frame(width: 7, height: 7)
                PillLabel(text: text, short: short, locked: controls?.isLocked ?? false)
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity)
            .frame(height: CameraLayout.toolSide)
            .instrumentGlass(in: .capsule, interactive: true)
            .background {
                Capsule().fill(LinearGradient(colors: [Color(hex: 0x2A2C31), Color(hex: 0x0B0C0E)], startPoint: .top, endPoint: .bottom))
                    .overlay(Capsule().strokeBorder(.black.opacity(0.6), lineWidth: 0.5))
                    .offset(y: ControlStyle.wall)
                    .outerShadow(Capsule(), color: .black.opacity(0.6), radius: 5, y: ControlStyle.wall + 2.5)
            }
            .matchedTransitionSource(id: "pill", in: sheetSource)
            .dynamicTypeSize(...DynamicTypeSize.large)   // the key holds one line; the large content viewer has the text
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Film and frame")
        .accessibilityValue(spoken)
        .accessibilityHint("Double-tap to choose the film.")
        .accessibilityAction { openFilm() }
        .accessibilityShowsLargeContentViewer { Text(spoken) }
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

    /// LAT2_DEMO_FILM=<stock id> loads that film; LAT2_FILM_SHEET=1 then opens the film sheet, for screenshots.
    private static func demoFilm(_ capture: CaptureModel, openSheet: @escaping @MainActor () -> Void) {
        let env = ProcessInfo.processInfo.environment
        guard env["LAT2_DEMO_FILM"] != nil || env["LAT2_FILM_SHEET"] != nil else { return }
        Task {
            for _ in 0..<50 where !capture.counted { try? await Task.sleep(for: .milliseconds(100)) }   // start() counts the roll's frames
            if let id = env["LAT2_DEMO_FILM"] { try? await capture.load(FilmStock.stock(id: id)) }
            if env["LAT2_FILM_SHEET"] != nil { openSheet() }
        }
    }

    /// LAT2_DEMO_CONTROLS=n (0 shutter … 4 white balance) lights that key and steps its dial three stops off automatic (LAT2_DEMO_STEPS
    /// stops, if set), for screenshots.
    private static func demo(_ model: ControlsModel) {
        let env = ProcessInfo.processInfo.environment
        guard let n = env["LAT2_DEMO_CONTROLS"].flatMap(Int.init), let key = ControlKey(rawValue: n) else { return }
        model.light(key)
        let ladder = model.dial.ladders[key], steps = env["LAT2_DEMO_STEPS"].flatMap(Int.init) ?? 3
        model.step(ladder?.autoIndex == (ladder?.stops.count ?? 0) - 1 ? -steps : steps)   // away from an automatic stop at the end
    }
    #endif

    private func reserved(_ geo: GeometryProxy) -> (CGRect?, [CGRect]) {
        if #available(iOS 27.1, *) {
            return (geo.reservedRegions(kind: .division).first?.frame, geo.reservedRegions(kind: .occlusion).map(\.frame))
        }
        return (nil, [])
    }
}

/// The five keys. Their own view, so only it follows the model's faces, not the whole screen.
private struct KeysLayer: View {
    let model: ControlsModel
    let layout: CameraLayout

    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let faces = model.keys
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                if type > .accessibility3 {
                    // Above AX3 the 44 pt keys cannot carry the type: they hide, and the lit key is one large amber plate above the dial.
                    // The dial still turns it, and VoiceOver reads the dial.
                    let face = faces[model.dial.lit.rawValue], top = layout.keys[ControlKey.aperture.rawValue]
                    VStack(spacing: 0) {
                        Text(["SHUTTER": "SPEED", "APERTURE": "ƒ"][face.name] ?? face.name).font(.system(size: 15, weight: .bold, design: .monospaced)).tracking(0.9)
                        ControlStyle.valueText(face.value, size: 34, weight: .bold)
                        if let mark = ControlStyle.markText(for: face) { Text(mark).font(.system(size: 11, weight: .bold, design: .monospaced)) }
                    }
                    .foregroundStyle(Color.onAmber)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .padding(.horizontal, 22).padding(.vertical, 8)
                    .frame(maxWidth: min(geo.size.width - 32, 240))
                    .instrumentGlass(in: .capsule, lit: true)
                    .fixedSize()
                    .upright()
                    // In the ring, where the top key stood, above the lens.
                    .position(x: min(max(top.midX, 130), geo.size.width - 130), y: top.midY)
                    .accessibilityHidden(true)
                } else {
                    ForEach(ControlKey.allCases, id: \.self) { key in
                        let rect = layout.keys[key.rawValue]
                        KeyView(face: faces[key.rawValue], scale: max(1, rect.height / 44), action: { model.light(key) },
                                adjust: { model.light(key); model.step($0) }).place(rect)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// The film key's text, in Mono caps: the whole line where it fits, else the film and the frame. Sideways (the interface held upright while the phone
/// turns) the pill keeps the short form, shrunk to fit; VoiceOver has the whole sentence either way.
private struct PillLabel: View {
    let text: String
    let short: String
    var locked = false
    @Environment(\.uprightDegrees) private var degrees

    var body: some View {
        let sideways = Int(degrees) % 180 != 0
        HStack(spacing: 5) {
            // Exposure and focus locked: the lock glyph in amber, the one tint on the pill.
            if locked { Image(systemName: "lock.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.amber) }
            ViewThatFits(in: .horizontal) {
                if !sideways { line(text) }
                line(short)
                line(short).minimumScaleFactor(0.5)
            }
        }
        .upright(fit: sideways ? min(0.9, 34 / (8.3 * CGFloat(max(1, short.count)))) : 1)
    }

    private func line(_ s: String) -> some View {
        Text(s.uppercased()).font(.system(size: 13, weight: .semibold, design: .monospaced)).tracking(0.4).lineLimit(1)
            .foregroundStyle(ControlStyle.text)
    }
}

/// The readout's type. It follows Dynamic Type to AX3 (13 pt at the default size, 22 at AX3, as the mockup sets it), where it wraps to
/// two rows; the layout gives the strip the height it needs (30 pt at the default size).
struct ReadingType {
    let size: CGFloat, rows: Int

    init(_ type: DynamicTypeSize) {
        let t = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(min(type, .accessibility3)))
        size = min(UIFontMetrics(forTextStyle: .footnote).scaledValue(for: 13, compatibleWith: t), 22)
        rows = type >= .accessibility3 ? 2 : 1
    }

    var height: CGFloat { rows == 1 ? max(30, (size * 1.3 + 12).rounded(.up)) : (2 * size * 1.3 + 22).rounded(.up) }
}

/// How far a vertical drag on the readout's EV item moves the bias: one third of a stop per 24 pt, up brighter, rounded toward zero.
enum ReadoutBias {
    static func thirds(forDrag dy: CGFloat) -> Int { Int(-dy / 24) }
}

/// The readout strip above the dial: shutter · aperture · ISO (a small amber A when the camera sets it) · white balance · EV in thirds,
/// in SF Mono on a glass plate with a hairline edge. At AX3 the five wrap to two rows.
private struct Readout: View {
    let model: ControlsModel
    let lost: Double
    let match: Double?
    let type: ReadingType
    /// Thirds already applied in the drag now under the finger, so each new third ticks once; resets if the drag is cancelled.
    @GestureState private var dragThirds = 0

    var body: some View {
        let k = model.keys
        let iso = HStack(alignment: .firstTextBaseline, spacing: 1) {
            item("ISO " + k[ControlKey.iso.rawValue].value)
            if k[ControlKey.iso.rawValue].mark == .auto {
                Text("A").font(.system(size: type.size * 0.7, weight: .bold, design: .monospaced)).foregroundStyle(Color.amber)
                    .baselineOffset(type.size * 0.45)
            }
        }
        Group {
            if type.rows > 1 {
                VStack(spacing: 4) {
                    HStack(spacing: 16) { item(k[ControlKey.shutter.rawValue].value); item(k[ControlKey.aperture.rawValue].value); iso }
                    HStack(spacing: 16) { item(ScreenText.kelvin(k[ControlKey.whiteBalance.rawValue].value)); evItem }
                }
            } else {
                HStack(spacing: 0) {
                    item(k[ControlKey.shutter.rawValue].value); Spacer(minLength: 6)
                    item(k[ControlKey.aperture.rawValue].value); Spacer(minLength: 6)
                    iso; Spacer(minLength: 6)
                    item(ScreenText.kelvin(k[ControlKey.whiteBalance.rawValue].value)); Spacer(minLength: 6)
                    evItem
                }
            }
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .foregroundStyle(ControlStyle.text)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .instrumentGlass(in: .rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.35), lineWidth: 1).allowsHitTesting(false) }   // the hairline edge
        .upright(fit: 0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Exposure")
        .accessibilityValue(spoken + ", " + ScreenText.reading(lost: lost)
                            + (match.map { String(format: ", Viewfinder matched the photo within delta E %.1f", $0) } ?? ""))
        .accessibilityShowsLargeContentViewer { Text(shown + (match.map { String(format: " · \u{394}E %.1f", $0) } ?? "")) }
        .overlay(alignment: .trailing) {   // auto only: the EV item is its own element, beside the readout's summary
            if !model.isPro {
                Color.clear.frame(width: 64).allowsHitTesting(false)
                    .accessibilityElement().accessibilityLabel("Exposure compensation").accessibilityValue(model.biasLabel)
                    .accessibilityAdjustableAction { direction in
                        switch direction { case .increment: model.nudgeBias(1); case .decrement: model.nudgeBias(-1); @unknown default: break }
                    }
            }
        }
    }

    /// The EV item: the meter's offset, or in auto the bias once it is set, which a vertical drag moves.
    @ViewBuilder private var evItem: some View {
        if model.isPro { item(model.ev) }
        else {
            item(evText)
                .padding(14).contentShape(Rectangle()).padding(-14)   // a 44 pt touch target each way, same look
                .gesture(DragGesture(minimumDistance: 6)
                    .updating($dragThirds) { g, applied, _ in
                        let now = ReadoutBias.thirds(forDrag: g.translation.height)
                        if now != applied { model.nudgeBias(now - applied); applied = now }
                    })
        }
    }

    /// What the EV item reads: the bias once it is set in auto, otherwise the meter's offset.
    private var evText: String { !model.isPro && model.bias != 0 ? model.biasLabel : model.ev }

    private func item(_ s: String) -> some View { ControlStyle.valueText(s, size: type.size, weight: .medium) }

    private var shown: String {
        let k = model.keys
        return [k[0].value, k[2].value, "ISO " + k[1].value, ScreenText.kelvin(k[4].value), evText].joined(separator: " · ")
    }

    private var spoken: String {
        let k = model.keys
        let iso = ControlStyle.spoken(k[1].value, iso: true) + (k[1].mark == .auto ? ", automatic" : "")
        return [ControlStyle.spoken(k[0].value), ControlStyle.spoken(k[2].value), iso, ControlStyle.spoken(k[4].value), evText].joined(separator: ", ")
    }
}

/// The toast or chip over the readout, one at a time: why the lens refuses (red bar), why the dial will not turn, the lock while the
/// lens rests ("AE · AF LOCK", amber), or the value riding above the dial while it turns ("ISO 800").
private struct Callout: View {
    let model: ControlsModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Kind: Equatable { case refused(String), toast(String), lock, value(String) }

    var body: some View {
        let kind: Kind? = if let why = model.lensIsRefusing ?? model.refusal { .refused(why) }
            else if let toast = model.toast { .toast(toast) }
            else if model.isLocked { .lock }
            else if model.isTurning { .value(ScreenText.chip(model.keys[model.dial.lit.rawValue])) }
            else { nil }
        ZStack(alignment: .bottom) {
            switch kind {
            case .refused(let why):
                Text(why)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ControlStyle.text)
                    .lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.center)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .instrumentGlass(in: .rect(cornerRadius: 14))
                    .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.35), lineWidth: 1) }
                    .overlay(alignment: .leading) { Capsule().fill(.red).frame(width: 3).padding(.vertical, 8).padding(.leading, 5) }   // the red leading bar
            case .toast(let text):
                Text(text)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ControlStyle.text)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 16).frame(height: 36)
                    .instrumentGlass(in: .capsule)
            case .lock:
                Text("AE · AF LOCK")
                    .font(.system(size: 11, weight: .bold, design: .monospaced)).tracking(0.7)
                    .foregroundStyle(Color.onAmber)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(Color.amber))
            case .value(let text):
                ControlStyle.valueText(text, size: 26, weight: .bold)
                    .foregroundStyle(Color.amber)
                    .padding(.horizontal, 20).frame(height: 44)
                    .instrumentGlass(in: .capsule)
            case nil:
                EmptyView()
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .upright()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: kind)
        .allowsHitTesting(false)
        .accessibilityHidden(true)   // each is announced where it is raised, or read by the dial and the lens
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
