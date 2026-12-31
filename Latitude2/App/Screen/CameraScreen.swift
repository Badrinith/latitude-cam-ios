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

/// The camera screen: a length of film. The live picture is the frame in the gate, the film's edge holds the controls, and taking a
/// photograph runs from it into the gallery's key (Canister.swift).
struct CameraScreen: View {
    private let source: FrameSource
    private let renderer: ViewfinderRenderer
    private let capture: CaptureModel?               // nil until the store is open and started: the shutter refuses until then
    private let captureFailed: Bool                  // the store or GPU could not be opened
    private let gallery: GalleryModel?, images: FrameImages?   // nil until capture is open
    @Namespace private var pagesSpace                // the gallery, the editor and settings grow out of the keys that open them
    @State private var cover: Cover?                 // the gallery, the editor or settings, over the camera
    @State private var tap: AmbientTap?             // made once, on first appearance
    @State private var status: FeedStatus
    @State private var pictureSize: CGSize?          // the size of the frames arriving; nil until the first one
    @State private var shapeSeen: CGSize?            // the latest size reported, which `pictureSize` takes once it holds
    @State private var hand = Preferences.hand
    @State private var controls: ControlsModel?      // made once, on first appearance
    @State private var deck: FilmDeck?               // with it: the film and what is done to it
    @State private var turn = DeviceTurnSource()     // how the phone is held, for the text while the interface is locked
    @State private var hinge = Hinge.none
    @State private var frontScreen = Preferences.frontScreen
    @State private var hdr = Preferences.hdrOnScreen          // the viewfinder and the front mirror in HDR
    @State private var bin = BinRun()
    @State private var told: Negative?               // the wound-back frame whose info is asked for
    @State private var blink = false                 // the shutter's black, over the picture
    @State private var reach: CGFloat = 1            // the picture's own size while the lens changes
    @State private var haze: CGFloat = 0             // and how far out of focus it is
    @State private var flip = 0.0                    // the picture's turn about its upright while the camera is turned round, in degrees
    @State private var change: Task<Void, Never>?    // the change of lens that is on
    @State private var firstRun = FirstRunScreen.shouldShow(done: Preferences.firstRunDone)
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @Environment(\.requestReview) private var requestReview
    @Environment(\.feel) private var feel
    private static let log = Logger(subsystem: "com.latitude.cam.two", category: "screen")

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
                let layout = FilmLayout.resolve(size: geo.size, safe: safe, wide: pictureSize.map { $0.width > $0.height } ?? (geo.size.width > geo.size.height),
                                                long: pictureSize.map { max($0.width, $0.height) / min($0.width, $0.height) > 1.5 } == true ? 16.0 / 9 : 4.0 / 3,
                                                hand: hand, fold: hinge == .halfOpen ? Self.fold(geo) : nil)
                if let tap, let deck {
                    screen(layout, tap, deck)
                        .environment(\.uprightDegrees, degrees)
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
        .background(Film.stage)
        .onAppear {
            guard tap == nil else { return }
            CanisterLayer.warm(); GlassView.warm()
            // The renderer was made on the shared GPU, so it exists here; without it the ambient copy still works on the CPU.
            let made = AmbientTap(source, device: (try? GPU.shared())?.device)
            tap = made
            if let camera = source as? CameraControl {
                let model = ControlsModel(camera: camera, feel: ControlHaptics.shared, reduceMotion: { UIAccessibility.isReduceMotionEnabled })
                #if DEBUG
                Self.demo(model)
                #endif
                controls = model
                deck = FilmDeck(controls: model)
                deck?.camera = source as? LensCamera
                deck?.readLens()
                wire()
            }
            if scenePhase == .active { begin(made) }   // the phase may have been seen before the tap existed
        }
    }

    private var pages: some View {
        stage
        .task(id: [images != nil ? 1 : 0, capture?.takenIn ?? 0]) { await fillReel() }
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
            .recipeNotice().grows(from: c.id, held: c.id == "edit")
        }
        .environment(\.pages, pagesSpace)
    }

    private var followed: some View {
        pages
        .onChange(of: capture?.quick?.id) {
            if let shot = capture?.quick, let capture { deck?.took(shot, number: capture.frame, film: loadedStock.name) }
            // A photo kept: count it for the review prompt (AppReview), which never comes while a still is being saved.
            if let capture, capture.quick != nil,
               AppReview.photoKept(saving: capture.firing || capture.developing > 0 || controls?.isCapturing == true) { requestReview() }
        }
        // What was just shot is developed once the shooting pauses, so the gallery opens on it at once; the next press calls it off.
        .task(id: capture?.quick?.id) {
            guard capture?.quick != nil, let images, let deck else { return }
            try? await Task.sleep(for: .seconds(2))
            for f in deck.frames.suffix(6).reversed() where !Task.isCancelled && !deck.films {
                await images.prepare(f.id)
                if f.isQuick { await deck.see(f.id) }
            }
        }
        // The camera stops while a page is over it, and the page turns with the phone.
        .onChange(of: cover != nil) { _, up in
            OrientationPolicy.pageIsUp = up
            if up { tap?.stop(); Whereabouts.shared.camera(false) }
            else if let capture { Task { await capture.refreshRoll() } }   // the gallery may have changed this roll's film
        }
        // The viewfinder shows the roll's film, without grain; set at start (wire) and whenever the roll changes.
        .onChange(of: capture?.roll) { renderer.recipe = capture?.liveRecipe ?? renderer.recipe; deck?.stock = loadedStock }
    }

    private var marked: some View {
        followed
        // Clipping and Peaking keep their marks on the picture; without them they show while a control turns, and while the focus scale is up.
        .onChange(of: deck?.clipping == true || controls?.isTurning == true, initial: true) { (_: Bool, on: Bool) in renderer.zebra = on }
        .onChange(of: deck?.peaking == true || controls?.rings == .focus, initial: true) { (_: Bool, on: Bool) in renderer.peaking = on }
        .onChange(of: [deck?.lensTurns ?? 0, status == .running ? 1 : 0, hinge == .none ? 0 : 1], initial: true) { readAbilities() }
        // Asked again once the camera has changed: until then it answers for the lens before.
        .task(id: [deck?.lensTurns ?? 0, deck?.films == true ? 1 : 0]) { await (source as? CameraFeed)?.settled(); readAbilities() }
        .onChange(of: controls == nil, initial: true) { (source as? CameraFeed)?.onNoLight = { [weak controls] in controls?.refuse("The light is off until the iPhone cools down.") } }
        .onChange(of: deck?.light ?? .off, initial: true) { (_: Flash, now: Flash) in (source as? CameraFeed)?.setFlash(now) }
        .onChange(of: controls?.shots ?? 0) { (_: Int, _: Int) in
            blink = true
            Task { try? await Task.sleep(for: .milliseconds(90)); blink = false }
        }
        // Turned round, the picture turns over like a card: its edge is to the eye until the other camera's first picture.
        .onChange(of: deck?.lens?.front) { was, now in
            guard was != nil, let now, status == .running else { return }
            let way = now ? 1.0 : -1
            swap(leaving: .easeIn(duration: 0.2), for: 0.2) { flip = 90 * way } arriving: { flip = -90 * way } landing: { flip = 0 }
        }
        // Another lens: the picture swells towards a longer one, or draws back from a wider one's, out of focus where the two meet.
        .onChange(of: deck?.lensTurns) {
            guard let nearer = deck?.nearer, status == .running else { return }
            swap(leaving: .easeIn(duration: 0.24), for: 0.24) { haze = 14; reach = min(max(nearer, 1), 4) }
                arriving: { reach = min(max(1 / nearer, 1), 4) } landing: { reach = 1; haze = 0 }
        }
    }

    /// One camera's picture leaves, the next one's first picture takes its place unseen, and it lands. Under Reduce Motion it fades through black.
    private func swap(leaving: Animation, for seconds: Double, _ leave: () -> Void, arriving: @escaping () -> Void, landing: @escaping () -> Void) {
        change?.cancel()
        if reduceMotion { blink = true } else { reach = 1; haze = 0; flip = 0; withAnimation(leaving, leave) }
        change = Task {
            async let gone: Void? = try? Task.sleep(for: .seconds(seconds))
            await nextCamera()
            _ = await gone
            guard !Task.isCancelled else { return }
            if reduceMotion { blink = false } else {
                arriving()
                try? await Task.sleep(for: .milliseconds(20))       // drawn there once, so that it starts from there
                guard !Task.isCancelled else { return }
                withAnimation(.spring(response: 0.46, dampingFraction: 0.86), landing)
            }
        }
    }

    /// Returns with the first picture of the camera just chosen.
    private func nextCamera() async {
        await (source as? CameraFeed)?.settled()
        let drawn = renderer.framesDrawn
        for _ in 0..<20 where renderer.framesDrawn == drawn { try? await Task.sleep(for: .milliseconds(16)) }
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
            if ready, let capture, let deck { Self.demoFilm(capture, deck) }
            #endif
        }
        // A call, another app or a fault took the camera: the clip ends with what it has.
        .onChange(of: status) { _, now in if now != .running { controls?.clips?.stop() } }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                guard cover == nil, !firstRun else { break }   // the camera starts again when the cover closes
                if let tap { begin(tap) }
                if let capture {
                    capture.checkSpace()
                    Task { await capture.resume(); await controls?.clips?.send() }
                }
            case .background:
                controls?.cancelTimer(); controls?.clips?.stop()
                HomeAction.waiting.action = nil        // one that never got its turn is not kept for next time
                tap?.stop()
                Whereabouts.shared.camera(false)
            default: break
            }
        }
    }

    /// A page closed: the camera starts again. A delete in the gallery may have taken a shot still waiting to develop, so the queue is
    /// looked at again. Settings may have asked for the tour again.
    private func reopen() {
        ControlHaptics.shared.play(.lockBump)
        frontScreen = Preferences.frontScreen
        hdr = Preferences.hdrOnScreen
        deck?.read(); deck?.front = frontScreen
        firstRun = FirstRunScreen.shouldShow(done: Preferences.firstRunDone)
        // Asked of the app itself: a cover's onDismiss keeps the scenePhase from when it was put up, which for the tour is before the app was active.
        guard !firstRun, UIApplication.shared.applicationState == .active else { return }   // coming back to the app, or the tour's end, starts it instead
        if let tap { begin(tap) }
        if let capture { Task { await capture.resume() } }
        Task { await fillReel(); await deck?.findClip(again: true) }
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
            settle()
            if let front = (source as? LensCamera)?.lenses.first(where: \.front) { deck?.choose(front) }
        case .film: deck?.unfold(.film)
        case .pro:
            settle()
            withAnimation(Motion.of(Film.sheet, reduceMotion)) { controls.isPro = true }
        case .last:
            Task {
                if let n = await capture.darkroom.store.allNegatives().last { open(.edit(n)) } else { controls.refuse("No photos yet.") }
            }
        }
    }

    /// The film already wound on: the newest photographs, of any roll, as they follow each other.
    private func fillReel() async {
        guard let images, let capture, let deck else { return }
        let kept = await capture.darkroom.store.allNegatives()
        var numbers: [UUID: Int] = [:], reel: [ReelFrame] = []
        for n in kept {
            numbers[n.rollID, default: 0] += 1
            let was = deck.frames.first { $0.id == n.id && $0.recipe == n.recipe }
            reel.append(ReelFrame(id: n.id, roll: n.rollID, number: numbers[n.rollID]!, film: FilmStock.stock(id: n.recipe.film.stockID).name, recipe: n.recipe, image: was?.image, small: was?.small, isQuick: was?.isQuick ?? false))
        }
        deck.develop = { frame, edge in
            guard let n = await capture.darkroom.store.allNegatives().first(where: { $0.id == frame.id }) else { return nil }
            // No more pixels than the picture has, and a large one is kept on disk only, as in the gallery.
            let big = edge > 1200, full = big ? await images.fullLongEdge(n.id) : nil
            return await images.image(n.id, recipe: n.recipe, longEdge: min(edge, full ?? edge), inMemory: !big)
        }
        deck.fill(Array(reel.suffix(FilmDeck.kept)))
        if let last = deck.frames.last { await deck.see(last.id) }
    }

    /// Before capture is open, or while a still is being taken (the cover stops the session), a page refuses, as the shutter does.
    private func open(_ c: Cover) {
        guard isFree() else { return }
        settle()
        cover = c
    }

    /// True when nothing is being taken or still opening; otherwise says which.
    private func isFree() -> Bool {
        controls?.cancelTimer()
        guard gallery != nil, images != nil, capture != nil else {
            controls?.refuse(captureFailed ? ScreenText.cannotKeep : ScreenText.gettingReady)
            return false
        }
        if controls?.clips?.isRolling == true {
            controls?.refuse(ClipModel.filming)
            return false
        }
        if controls?.isCapturing == true {
            controls?.refuse(ScreenText.savingStill)
            return false
        }
        return true
    }

    /// The photograph just taken, in the editor; from its roll if it cannot be read.
    private func edit(_ shot: ReelFrame) {
        guard isFree(), let capture else { return }
        Task {
            if let n = await capture.darkroom.store.allNegatives().first(where: { $0.id == shot.id }) { open(.edit(n)) }
            else { gallery?.showsClips = false; open(.gallery(start: .roll(shot.roll))) }
        }
    }

    /// Out of the store and Photos, its picture into the bin, and the film closes up behind it. Asked as the gallery asks: by Photos when it has a copy, else here.
    private func delete(_ f: ReelFrame, confirmed: Bool = false) {
        guard isFree(), let gallery, let capture, let deck, bin.leaving == nil else { return }
        Task {
            guard (try? await capture.darkroom.store.negative(f.id)) != nil else { return controls?.refuse("This photo is still being saved.") ?? () }
            do {
                let result = try await gallery.delete(f.id, confirmed: confirmed) {
                    await bin.take(deck.frames.first { $0.id == f.id }?.image, of: f.id.uuidString, isLast: true, calm: reduceMotion)
                    deck.drop(f.id)
                    // The next one is seen on the film alone while it is pulled in.
                    if bin.leaving != nil { try? await Task.sleep(for: .seconds(1)); bin.settled() }
                }
                if result == .unasked, let n = try? await capture.darkroom.store.negative(f.id), deck.shown?.id == f.id {
                    let says = FrameViewer.deleteMessage(photosOff: gallery.isOutOfReach(n), imported: n.imported != nil)
                    withAnimation(Motion.of(Film.sheet, reduceMotion)) { deck.doomed = (f, FrameViewer.deleteTitle(frame: f.number) + "\n" + says) }
                }
                if let last = deck.frames.last { await deck.see(last.id) }       // the key shows it
            } catch { feel(.refused); controls?.refuse("The frame could not be deleted.") }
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
        Whereabouts.shared.camera(true)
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
        if controls.clips == nil, let camera = source as? FilmCamera {
            let clips = ClipModel(camera: camera, renderer: renderer, library: capture.darkroom.library, freeSpace: capture.freeSpace)
            clips.say = { [weak controls] in controls?.show($0, saying: $1) }
            clips.refuse = { [weak controls] in controls?.refuse($0) }
            controls.filmGrain = { FilmStock.stock(id: capture.roll?.stockID ?? CaptureModel.firstStock).grain }
            controls.clips = clips
            Task { await clips.send() }          // what an earlier launch could not hand over
        }
        renderer.recipe = capture.liveRecipe
        if let deck {
            deck.capture = capture; deck.stock = loadedStock; deck.load = load
            deck.preview = { [renderer] in renderer.recipe = CaptureModel.liveRecipe($0) }
            deck.newestClip = { [library = capture.darkroom.library] in
                guard let clip = await library.movies().first else { return nil }
                return await library.poster(of: clip.id, longEdge: 256)
            }
            deck.setFront = { frontScreen = $0; Preferences.frontScreen = $0 }
        }
        capture.bins = { [renderer] in renderer.reading.bins }
        // The wait follows the held shutter: at 1" the viewfinder draws once a second.
        // The front camera's viewfinder is a mirror and its photograph is not, unless Settings says so: the picture shown for it is turned as the photograph is.
        let isSelfie: @MainActor () -> Bool = { [source] in (source as? FilmCamera)?.levelling.mirrored == true }
        capture.isSelfie = isSelfie
        capture.snapshot = { [renderer, weak controls] in
            let mirrored = isSelfie() && !Preferences.mirrorSelfies
            let request = renderer.requestSnapshot(timeout: ViewfinderRenderer.snapshotTimeout(shutter: controls?.shutterSeconds ?? 0))
            return { await request.value().flatMap { mirrored ? $0.unmirrored : $0 } }
        }
        capture.lightSnapshot = { [renderer, weak controls] in
            let request = renderer.requestSnapshot(timeout: ViewfinderRenderer.snapshotTimeout(shutter: controls?.shutterSeconds ?? 0), longEdge: 64, recipe: .neutral)
            return { await request.value() }
        }
        capture.onLight = { [images] in await images?.forget($0) }
        // The new frame on the film, wound past as it is taken.
        capture.previewSnapshot = { [renderer, weak controls] in
            let mirrored = isSelfie() && !Preferences.mirrorSelfies
            let request = renderer.requestSnapshot(timeout: ViewfinderRenderer.snapshotTimeout(shutter: controls?.shutterSeconds ?? 0), longEdge: 1400)
            return { await request.value().flatMap { mirrored ? $0.unmirrored : $0 } }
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
        guard isFree(), let capture else { deck?.stock = loadedStock; return }
        Task {
            do { try await capture.load(stock); feel(.lockBump) } catch { controls?.refuse(ScreenText.filmNotLoaded) }
            renderer.recipe = capture.liveRecipe     // the roll's own again if it could not be
            deck?.stock = loadedStock
        }
    }

    /// The scale and the sheet are put away, and a film only looked at goes back to the roll's.
    private func settle() {
        guard let deck else { return }
        deck.stopLooking(); deck.fold(); deck.layOut(false); deck.settle(wind: 0)
        renderer.recipe = capture?.liveRecipe ?? renderer.recipe
    }

    /// What this lens and this phone can do, for the choices along the film.
    private func readAbilities() {
        guard let deck else { return }
        if status == .running, let lens = (source as? LensCamera)?.lens, lens != deck.lens, !deck.isMacro, !deck.isZooming { deck.readLens() }
        deck.abilities = abilities; deck.hasFront = hinge != .none
    }

    private func screen(_ layout: FilmLayout, _ tap: AmbientTap, _ deck: FilmDeck) -> some View {
        let controls = deck.controls, live = status == .running, p = layout.picture
        let bins: () -> MeterReading = { [renderer] in renderer.reading }
        return ZStack(alignment: .topLeading) {
            // The film, moving behind its own gate: the live frame, and the ones taken before it to its left.
            ZStack(alignment: .topLeading) {
                ForEach(Array(deck.frames.enumerated()), id: \.element.id) { i, frame in
                    let back = CGFloat(deck.frames.count - i)
                    TakenFrame(deck: deck, frame: frame, layout: layout, isNear: abs(deck.wind - back) < 1.6, isGone: bin.leaving == frame.id.uuidString)
                        .offset(x: (deck.wind - back) * layout.travel.width, y: (deck.wind - back) * layout.travel.height)
                        .accessibilityHidden(deck.shown?.id != frame.id)
                }
                ZStack(alignment: .topLeading) {
                    Film.base.place(layout.base)
                    LiveEdge(deck: deck, number: (capture?.frame ?? 0) + 1).place(layout.print)
                    ViewfinderView(renderer: renderer, source: tap, hdr: hdr)
                        .blur(radius: haze, opaque: true).scaleEffect(reach).clipped()
                        .rotation3DEffect(.degrees(flip), axis: (0, 1, 0), perspective: 0.5)
                        .overlay { FocusTap(feed: source as? CameraFeed, lensTurns: deck.lensTurns) { feel(.keyClick); controls.focusesByTap() } }
                        .modifier(ExposureSlide(deck: deck, isOn: live && deck.lift == 0))
                        .overlay { if live { TurnedLayer { PictureOverlay(deck: deck, bins: bins, capture: capture) } } }
                        .overlay { message }
                        // The curtain: it falls across the frame and leaves at the other side, as a focal-plane shutter's does.
                        .overlay {
                            ZStack { if blink { Color.black.transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .top), removal: .move(edge: .bottom))) } }
                                .animation(reduceMotion ? .easeInOut(duration: 0.18) : .easeInOut(duration: 0.07), value: blink).clipped().allowsHitTesting(false)
                        }
                        .overlay { if deck.lift > 0 { Color.black.opacity(0.35 * deck.lift).contentShape(.rect).onTapGesture { deck.layOut(false) } } }
                        .place(p)
                        .accessibilityHidden(deck.lift > 0)      // the sheet of controls lies over it
                        .transaction(value: p.width > p.height) { $0.animation = nil }   // a new shape snaps: a 3:4 to 4:3 tween would squash it
                    ZStack(alignment: layout.flips ? .bottomLeading : .topLeading) {
                        FilmSheetRows(deck: deck, layout: layout.lying)
                        FilmBand(deck: deck, layout: layout.lying)
                    }
                    .onBand(layout)
                    // Over the picture and its name, under the controls' scales: the film as glass, while it changes and as a photograph is taken.
                    if live { GlassStage(deck: deck, layout: layout, renderer: renderer, hdr: hdr) }
                    if deck.asks != nil { RollQuestion(deck: deck).place(p.insetBy(dx: min(0, (p.width - min(384, layout.film.width)) / 2), dy: 0)).transition(.opacity) }
                }
                .offset(x: deck.wind * layout.travel.width, y: deck.wind * layout.travel.height)
                .accessibilityHidden(deck.isWound)
                Color.clear.roomOf(bin).allowsHitTesting(false).place(p)
                if !deck.rolls { WindTouch(deck: deck, layout: layout).opacity(bin.leaving == nil ? 1 : 0) }
                // Always there, off the screen while the camera is live, so it comes and goes with the film.
                if !deck.rolls, !deck.frames.isEmpty {
                    RollEdge(deck: deck, layout: layout, leaving: bin.leaving).place(layout.band)
                        .offset(x: min(deck.wind - 1, 0) * layout.travel.width, y: min(deck.wind - 1, 0) * layout.travel.height)
                        .allowsHitTesting(deck.isWound).accessibilityHidden(!deck.isWound).transition(.identity)
                }
                if let gallery { TurnedLayer { PhotoInfo(negative: told, isOut: deck.tells && deck.doomed == nil && told != nil && told?.id == deck.shown?.id, model: gallery) }
                    .place(p.insetBy(dx: min(0, (p.width - min(444, layout.film.width)) / 2), dy: 0)) }      // a small picture's card takes the film's width
                if let d = deck.doomed {
                    PictureQuestion(text: d.says, no: "Keep", yes: "Delete") { yes in
                        withAnimation(Motion.of(Film.sheet, reduceMotion)) { deck.doomed = nil }
                        if yes { delete(d.frame, confirmed: true) } else { feel(.keyClick) }
                    }
                    .place(p.insetBy(dx: min(0, (p.width - min(384, layout.film.width)) / 2), dy: 0)).transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .offset(x: -layout.film.minX).frame(width: layout.film.width, alignment: .topLeading).clipped().offset(x: layout.film.minX)
            .offset(y: deck.sunk(layout))
            // Under the glass keys, over the film.
            ForEach(deck.flights) { f in
                FlightView(flight: f, picture: p.offsetBy(dx: 0, dy: deck.sunk(layout)), key: layout.place(.last), sideways: layout.turn != 0) { deck.land(f.id) }
            }
            FilmButton(deck: deck, layout: layout, taken: capture?.frame ?? 0, bin: bin, edit: edit, remove: { delete($0) },
                       openRoll: { frame in gallery?.showsClips = deck.films; open(.gallery(start: frame.map { .roll($0.roll) })) }, openSettings: { open(.settings) })
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .runsIntoBin(bin)
        .modifier(CameraControlButton(deck: deck, feed: source as? CameraFeed))
        .task(id: deck.tells ? deck.shown?.id : nil) {
            guard deck.tells, let id = deck.shown?.id, let n = try? await capture?.darkroom.store.negative(id), !Task.isCancelled else { return }
            told = n
        }
        .onChange(of: deck.isWound) { _, wound in if !wound { deck.tells = false } }
        .onChange(of: deck.shown?.id) { deck.doomed = nil }
        // A clip ends on what the viewfinder shows then.
        .onChange(of: deck.rolls) { _, rolls in
            guard !rolls else { return }
            let last = renderer.requestSnapshot(longEdge: 1400)
            Task { if let image = await last.value() { deck.filmed(image) } }
        }
        .onChange(of: deck.clips?.isSaving) { _, saving in if saving == false { deck.clipsSaved() } }
    }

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
                    .buttonStyle(BarrelKeyStyle(lit: true)).frame(width: 180, height: 44)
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

    /// LAT2_DEMO_FILM=<stock id> loads that film. LAT2_FILM then puts the screen in a state, for screenshots: open (every control laid
    /// out), video, log (Format open on Log; LAT2_PRO=1), rolling (a clip being filmed), shot and clip (one taken; with LAT2_FLIGHT held on its way into the key), auto, back (wound back a frame), bin (two taken, wound back to the last), info (one taken, wound back to, and its card), macro, glass (half way to the next film), glassrun, ask, or a control's name to open its scale (film, iso, focus…).
    private static func demoFilm(_ capture: CaptureModel, _ deck: FilmDeck) {
        let env = ProcessInfo.processInfo.environment
        guard env["LAT2_DEMO_FILM"] != nil || env["LAT2_FILM"] != nil else { return }
        Task {
            for _ in 0..<50 where !capture.counted { try? await Task.sleep(for: .milliseconds(100)) }   // start() counts the roll's frames
            if let id = env["LAT2_DEMO_FILM"] { try? await capture.load(FilmStock.stock(id: id)) }
            try? await Task.sleep(for: .seconds(1.5))
            switch env["LAT2_FILM"] {
            case "open"?: deck.layOut(true)
            case "auto"?: deck.toggleAuto()
            case "back"?: deck.settle(wind: 1)
            case "bin"?: for _ in 0..<2 { deck.controls.lensRested(); deck.controls.lensLifted(fired: true); try? await Task.sleep(for: .seconds(4)) }; deck.settle(wind: 1)
            case "info"?: deck.controls.lensRested(); deck.controls.lensLifted(fired: true); try? await Task.sleep(for: .seconds(4)); deck.settle(wind: 1); deck.tells = true
            case "macro"?: deck.toggleMacro()
            case "video"?: deck.flip(.video)
            case "log"?: deck.flip(.video); try? await Task.sleep(for: .seconds(1)); deck.unfold(.kind); try? await Task.sleep(for: .seconds(1)); deck.choose(.kind, 2); deck.stay()
            case "rolling"?: deck.flip(.video); try? await Task.sleep(for: .seconds(2)); deck.controls.lensRested(); deck.controls.lensLifted(fired: true)
            case "shot"?: deck.controls.lensRested(); deck.controls.lensLifted(fired: true)
            case "clip"?: deck.flip(.video); try? await Task.sleep(for: .seconds(2)); for _ in 0..<2 { deck.controls.lensRested(); deck.controls.lensLifted(fired: true); try? await Task.sleep(for: .seconds(2)) }
            case "zoom"?: deck.zoom(to: 2.4, settled: true)
            case "glass"?: deck.unfold(.film); deck.grab(.film); deck.turn(.film, by: -deck.pitch(.film) * 0.5)      // held half way to the next film
            case "glassrun"?:      // for a film of it: a slide to the next film, one of the last on the marks, and a photograph
                try? await Task.sleep(for: .seconds(3)); deck.unfold(.film); deck.grab(.film)
                for _ in 0..<40 { deck.turn(.film, by: -deck.pitch(.film) / 40); try? await Task.sleep(for: .milliseconds(16)) }
                deck.release(.film, velocity: 0); try? await Task.sleep(for: .seconds(1.2)); deck.choose(.film, deck.at < 12 ? 16 : 6)
                try? await Task.sleep(for: .seconds(1.6)); deck.fold(); try? await Task.sleep(for: .seconds(1.2)); deck.answer(true); try? await Task.sleep(for: .seconds(1.5)); deck.controls.lensRested(); deck.controls.lensLifted(fired: true)
            case "ask"?: deck.unfold(.film); deck.choose(.film, 4); deck.fold()
            case let name?: if let c = FilmControl.allCases.first(where: { "\($0)" == name }) { deck.unfold(c); deck.stay() }
            case nil: break
            }
        }
    }

    /// LAT2_DEMO_CONTROLS=n (0 shutter … 4 white balance) lights that key and steps its dial three stops off automatic (LAT2_DEMO_STEPS
    /// stops, if set), for screenshots.
    private static func demo(_ model: ControlsModel) {
        let env = ProcessInfo.processInfo.environment
        guard let n = env["LAT2_DEMO_CONTROLS"].flatMap(Int.init), let key = ControlKey(rawValue: n) else { return }
        if key == .exposure { model.light(key) } else { model.show(key) }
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
