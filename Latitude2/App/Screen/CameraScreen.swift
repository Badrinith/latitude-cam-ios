import AVFoundation
import LatitudeKit
import os
import SwiftUI

/// Every sentence the screen can show, in one place, so they can be tested.
enum ScreenText {
    /// Two lines: the film; then (while live, once there is a roll) the frame and either "SAVING n" while shots are developing or the size.
    /// A nil size is the camera's processed photograph.
    static func pill(roll: Roll?, frame: Int, size: StillSize?, developing: Int, live: Bool) -> String {
        guard live, let roll else { return film(roll) }
        let state = developing > 0 ? "SAVING \(developing)" : size.map { $0 == .proRAW48 ? "RAW 48" : "RAW 12" } ?? "PROCESSED"
        return film(roll) + "\n" + roll.frameLabel(frame) + " · " + state
    }
    /// A notice keeps the film on the first line and takes the second.
    static func pill(roll: Roll?, notice: String) -> String { film(roll) + "\n" + notice }
    static func film(_ roll: Roll?) -> String { FilmStock.stock(id: roll?.stockID ?? CaptureModel.firstStock).name.uppercased() }

    static let needsProRAW = "NEEDS PRORAW"
    static let needsProRAWSentence = "RAW 48 needs ProRAW, which this camera does not have."
    /// "Hold still: exposing for 0.4 seconds." The shutter as the ladder labels it (1/3, 0.4, 1/2, 1): "second" for exactly 1.
    static func exposing(label: String) -> String { "Hold still: exposing for \(label) \(label == "1" ? "second" : "seconds")." }
    static let gettingReady = "Getting ready."
    static let savingStill = "Saving the photograph."
    static let cannotKeep = "Photographs cannot be kept. Restart Latitude."
    static let openSettings = "Open Settings"
    static let filmNotLoaded = "The film could not be loaded."

    /// The reading block's second label line: what is lost, then ΔE to one decimal (alone when nothing is lost).
    static func readingLine(lost: Double, match: Double?) -> String {
        guard let match else { return reading(lost: lost).uppercased() }
        let delta = "ΔE " + String(format: "%.1f", match)
        return lost.isFinite && lost >= 0.001 ? reading(lost: lost).uppercased() + " · " + delta : delta
    }

    /// "nothing lost" below a tenth of a percent (or for a reading that is not a number); otherwise a whole percentage, never "0% lost".
    static func reading(lost: Double) -> String {
        guard lost.isFinite, lost >= 0.001 else { return "nothing lost" }
        return "\(max(1, Int((min(lost, 1) * 100).rounded())))% lost"
    }

    static func status(_ s: FeedStatus) -> String? {
        switch s {
        case .running: nil
        case .starting: "Starting the camera"
        case .refused: "Latitude can't use the camera. Allow it in Settings."
        case .noCamera: "This device has no camera Latitude can use."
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
    @State private var pictureIsWide: Bool?          // the shape of the frames arriving; nil until the first one
    @State private var hand = Preferences.hand
    @State private var controls: ControlsModel?      // made once, on first appearance
    @State private var tilt = TiltSource()
    @State private var turn = DeviceTurnSource()     // how the phone is held, for the text while the interface is locked
    @State private var preview = QuickPreviewModel()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var type
    private static let log = Logger(subsystem: "com.latitude.cam.two", category: "screen")

    /// The gallery may open on a frame (the quick preview's).
    private enum Cover: Identifiable {
        case gallery(start: GalleryRoute?), settings
        var id: String { if case .gallery = self { "gallery" } else { "settings" } }
    }
    @State private var choosingFilm = false          // the film sheet is up
    @State private var filmFrom = "pill"             // the key the film sheet grows out of: "pill" or "cartridge"
    @State private var swipeFilm: FilmStock?         // the film under a swipe, on the cartridge or across the picture; nil when none
    @State private var swipeVertical = false         // that swipe runs up and down (the cartridge in a column)
    @Namespace private var sheetSource
    @State private var firstRun = FirstRunScreen.shouldShow(done: Preferences.firstRunDone, camera: AVCaptureDevice.authorizationStatus(for: .video))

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
                                                  readingHeight: ReadingType(type).height)
                if let tap {
                    screen(layout, geo.size, tap, safe: safe, avoid: (fold.map { [$0] } ?? []) + cutouts)
                        .environment(\.colorScheme, .dark)   // the viewfinder stays dark whatever the system appearance
                        .environment(\.uprightDegrees, DeviceTurn.shown(turn.degrees, locked: locked))
                        .animation(reduceMotion ? nil : .smooth, value: layout)
                        #if DEBUG
                        .onChange(of: "size \(geo.size) safe \(safe) fold \(String(describing: fold)) cutouts \(cutouts) picture wide \(String(describing: pictureIsWide))", initial: true) { _, inputs in
                            Self.log.notice("layout inputs: \(inputs, privacy: .public)")
                            print("layout inputs: \(inputs)")   // stdout, for `devicectl ... launch --console`
                        }
                        #endif
                }
            }
            .ignoresSafeArea()
            .onChange(of: locked, initial: true) { _, _ in OrientationPolicy.refresh() }
        }
        .background(.black)
        .onAppear {
            // An update from the old app: the camera was already asked, so there is nothing to introduce.
            if !firstRun { Preferences.firstRunDone = true }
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
                    case .gallery(let start): GalleryScreen(model: gallery, images: images, darkroom: capture.darkroom, start: start) { cover = nil }
                    case .settings: SettingsScreen(gallery: gallery, capture: capture, abilities: abilities, hand: $hand) { cover = nil }
                    }
                }
            }
            .recipeNotice()
        }
        .onChange(of: capture?.quick?.id) { preview.offer(capture?.quick) }
        // The camera stops while the gallery or settings is up.
        .onChange(of: cover != nil) { _, up in
            if up { tap?.stop(); tilt.stop() }
            else if let capture { Task { await capture.refreshRoll() } }   // the gallery may have changed this roll's film
        }
        .sheet(isPresented: $choosingFilm) {
            filmSheet
        }
        // The viewfinder shows the roll's film, without grain; set at start (wire) and whenever the roll changes.
        .onChange(of: capture?.roll) { renderer.recipe = capture?.liveRecipe ?? renderer.recipe }
        .onChange(of: controls?.isPro ?? false, initial: true) { _, pro in renderer.zebra = pro }   // the clip zebra with the manual controls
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
            if reduce { tilt.stop() } else if scenePhase == .active { tilt.start() }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                guard cover == nil, !firstRun else { break }   // the camera starts again when the cover closes
                if let tap { begin(tap) }
                if !reduceMotion { tilt.start() }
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
    private func reopen() {
        guard scenePhase == .active else { return }       // coming back to the app starts it instead
        if let tap { begin(tap) }
        if !reduceMotion { tilt.start() }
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

    /// Callbacks first, then start, then read the status, so a status the source reports inside start() is not missed.
    /// The frame callback is set by ViewfinderView when it is made. CameraFeed checks permission again on every start,
    /// so allowing the camera in Settings takes effect when the app comes back.
    private func begin(_ tap: AmbientTap) {
        guard !firstRun else { return }                   // the first-run screen asks for the camera; it starts when that closes
        tap.onStatus = { status = $0 }
        tap.onShape = { pictureIsWide = $0 }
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
        // The preview card is 72 pt: about 3 x that, once, at fire time.
        capture.previewSnapshot = { [renderer, weak controls] in
            let request = renderer.requestSnapshot(timeout: ViewfinderRenderer.snapshotTimeout(shutter: controls?.shutterSeconds ?? 0), longEdge: 256)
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

    /// The size the camera will really take: nil (processed) where it has no RAW of that kind.
    private var takenSize: StillSize? {
        guard let capture else { return nil }
        return capture.size == .proRAW48 ? (abilities.proRAW ? .proRAW48 : nil) : (abilities.sensorRAW ? .sensor12 : nil)
    }

    /// The film pill and the cartridge open the film sheet; it refuses as the gallery does before capture is open or while a still is being taken.
    /// The film sheet: its glass grows out of the key you touched; with Reduce Motion it comes up plainly.
    @ViewBuilder private var filmSheet: some View {
        let sheet = Group { if let capture { FilmSheet(capture: capture, abilities: abilities) { choosingFilm = false } } }.recipeNotice()
        if reduceMotion { sheet } else { sheet.navigationTransition(.zoom(sourceID: filmFrom, in: sheetSource)) }
    }

    private func openFilm() { if filmCanChange() { choosingFilm = true } }

    private var loadedStock: FilmStock { FilmStock.stock(id: capture?.roll?.stockID ?? CaptureModel.firstStock) }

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
        if swipeFilm?.id != next.id { swipeVertical = false; showSwipe(next) }
    }

    /// A swipe on the cartridge lifted on another film: load it. Refused, or failing, the viewfinder goes back to the roll's film.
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

    private func screen(_ layout: CameraLayout, _ size: CGSize, _ tap: AmbientTap, safe: Insets, avoid: [CGRect]) -> some View {
        let away = layout.reading.midX > size.width / 2   // the reading sits on the right when the dial is on the left
        // Nearer layers shift more (TiltShift): 2 / 4 / 6 / 9 pt for readings / status / dial / lens at full tilt (0.09 pt a unit of depth);
        // the other touchable layers are held to 6 pt.
        return ZStack(alignment: .topLeading) {
            ViewfinderView(renderer: renderer, source: tap)
                .overlay { FocusTap(feed: source as? CameraFeed, swipe: swipeAcross) }
                .place(layout.frame)
                .transaction { $0.animation = nil }   // the picture snaps to its new frame; a 3:4 to 4:3 tween would squash it
            TimelineView(.periodic(from: .now, by: 1.0 / 15)) { _ in
                let live = status == .running
                let reading = live ? renderer.reading : .empty   // never waits: the last finished reading; none without a live picture
                ZStack(alignment: .topLeading) {
                    if layout.meter.height > 0 { MeterView(reading: reading).place(layout.meter) }
                    if live, let controls, controls.isPro { ReadingBlock(model: controls, lost: reading.lost, match: capture?.lastMatch, type: ReadingType(type), trailing: away).place(layout.reading) }
                }
                .tilted(tilt, depth: 22)
            }
            message.frame(width: size.width, height: size.height)   // centred on the screen: the frame runs off its edges
            statusPill.place(layout.status).tilted(tilt, depth: 44, touchable: true)
            if let controls {
                if controls.isPro {
                    DialView(model: controls, layout: layout, screen: size).tilted(tilt, depth: 67, touchable: true)
                        .transition(.opacity)
                    KeysLayer(model: controls, layout: layout).tilted(tilt, depth: 67, touchable: true)
                        .transition(.opacity)
                }
                CameraControlButton(model: controls, feed: source as? CameraFeed)
                LensView(model: controls, renderer: renderer, layout: layout).tilted(tilt, depth: 100)   // its full 9 pt: see TiltShift
            }
            ZStack(alignment: .topLeading) { tools(layout) }
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .tilted(tilt, depth: 140, touchable: true)
            if let swipeFilm {
                FilmCartridge.ribbon(swipeFilm, vertical: swipeVertical)
                    .position(x: size.width / 2, y: size.height * 0.42)
                    .allowsHitTesting(false)
                    .transition(.opacity)
                    .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: swipeFilm.id)
            }
            // The quick preview: in the first free spot from the bottom, clear of the lens, the dial and every key, so it never blocks them.
            if let shot = preview.shot, let card = QuickPreviewModel.place(layout: layout, size: size, safe: safe, avoid: avoid) {
                QuickPreviewCard(shot: shot) { preview.dismiss(); open(.gallery(start: .frame(roll: shot.roll, frame: shot.id))) }
                    .frame(minWidth: 44, minHeight: 44)
                    .place(card)
                    .transition(reduceMotion ? .identity : .opacity)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: preview.shot?.id)
    }

    /// The right-hand panel, in the layout's slots top first: settings, Pro (the manual controls), the gallery, and on a wide screen the hand swap.
    @ViewBuilder private func tools(_ layout: CameraLayout) -> some View {
        let pro = controls?.isPro ?? false
        toolButton("gearshape", label: "Settings") { open(.settings) }
        .place(layout.tools[0])
        Button { withAnimation(reduceMotion ? nil : .smooth) { controls?.isPro.toggle() } } label: {
            Text("PRO").font(.system(size: 11, weight: .bold, design: .monospaced)).tracking(0.4)
                .foregroundStyle(pro ? Color.onAmber : .white)
                .upright()
        }
        .buttonStyle(Keycap(lit: pro) { controls?.press() })
        .accessibilityLabel("Pro controls")
        .accessibilityValue(pro ? "on" : "off, automatic")
        .accessibilityHint("Shows the manual controls. Off, the camera sets exposure, focus and white balance itself.")
        .place(layout.tools[1])
        toolButton("photo.on.rectangle", label: "Photos") { open(.gallery(start: nil)) }
        .place(layout.tools[2])
        FilmCartridge(stock: FilmStock.stock(id: capture?.roll?.stockID ?? CaptureModel.firstStock), vertical: layout.film.height > layout.film.width,
                      onDown: { controls?.press() },
                      onStep: { stock in controls?.detent(); renderer.recipe = CaptureModel.liveRecipe(stock)
                                      swipeVertical = layout.film.height > layout.film.width; showSwipe(stock) },
                      onPick: pickFilm, onTap: { filmFrom = "cartridge"; openFilm() }, onLift: { showSwipe(nil) })
        .matchedTransitionSource(id: "cartridge", in: sheetSource)
        .place(layout.film)
        if let swap = layout.swap {
            toolButton("arrow.left.arrow.right", label: "Move the controls to the other side") {
                hand = hand == .right ? .left : .right
                Preferences.hand = hand
            }
            .place(swap)
        }
    }

    private func toolButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).upright()
        }
        .buttonStyle(Keycap { controls?.press() })
        .accessibilityLabel(label)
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
        let text = controls?.notice.map { ScreenText.pill(roll: capture?.roll, notice: $0) }
            ?? ScreenText.pill(roll: capture?.roll, frame: capture?.frame ?? 0, size: takenSize, developing: capture?.developing ?? 0, live: live)
        let spoken = controls?.noticeSentence ?? text.replacingOccurrences(of: "\n", with: ", ")
        return Button { filmFrom = "pill"; openFilm() } label: {
            // Two lines of at most 17 characters fit the 120 x 44 pill at 0.85 or more of caption 2.
            PillLabel(text: text, locked: controls?.isLocked ?? false)
                .padding(.horizontal, 8)
                .dynamicTypeSize(...DynamicTypeSize.large)   // the pill is 120 pt wide: larger sizes would clip; the large content viewer has the text
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            .frame(minHeight: 44)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .instrumentGlass(in: .capsule)
        .matchedTransitionSource(id: "pill", in: sheetSource)
        // Nearer than the meter, so lighter: the same glass as the dial, with its top edge catching the light.
        .overlay {
            Capsule().inset(by: 0.5).stroke(LinearGradient(colors: [.white.opacity(0.4), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.35)),
                                            lineWidth: 1)
                .allowsHitTesting(false)
        }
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
                    let face = faces[model.dial.lit.rawValue]
                    VStack(spacing: 2) {
                        Text(ControlStyle.fullName(face.name)).font(.headline)
                        ControlStyle.valueText(face.value, size: 34, weight: .bold)
                        if let mark = ControlStyle.markText(for: face) { Text(mark).font(.caption.monospaced().weight(.bold)) }
                    }
                    .foregroundStyle(Color.onAmber)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .padding(.horizontal, 20).padding(.vertical, 12)
                    .frame(maxWidth: min(geo.size.width - 32, 360))
                    .instrumentGlass(in: .rect(cornerRadius: 22), lit: true)
                    .upright()
                    .position(x: geo.size.width / 2,
                              y: max(geo.safeAreaInsets.top + 60, layout.dialCentre.y - layout.dialRadius - 70))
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

/// The status pill's text. Sideways the pill is 44 pt for the text's length, so it keeps only the short part (the frame, or the notice
/// word), shrunk to fit; VoiceOver has the whole sentence either way.
private struct PillLabel: View {
    let text: String
    var locked = false
    @Environment(\.uprightDegrees) private var degrees

    var body: some View {
        let sideways = Int(degrees) % 180 != 0
        let lines = text.split(separator: "\n").map(String.init)
        let shown = sideways && lines.count > 1 ? String(lines[1].split(separator: "·").first ?? "").trimmingCharacters(in: .whitespaces) : text
        let fit = min(0.9, 40 / (6.6 * CGFloat(max(1, shown.count))))
        Text(shown)
            .font(.caption2.weight(.semibold).monospaced())
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.85)
            .foregroundStyle(ControlStyle.muted)
            .fixedSize(horizontal: sideways, vertical: false)
            .overlay(alignment: .leading) {
                // Exposure and focus locked: the lock glyph in amber, the one tint on the pill.
                if locked { Image(systemName: "lock.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.amber).offset(x: -11) }
            }
            .upright(fit: fit)
    }
}

/// The exposure figure, what it means, and what the meter says about lost light, set in one monospaced family.
/// The reading block's type sizes. They follow Dynamic Type up to AX3, where each label line may wrap to a second row; the layout
/// gives the block the height they need (64 pt at the default size).
struct ReadingType {
    let figure: CGFloat, label: CGFloat, rows: Int

    init(_ type: DynamicTypeSize) {
        let t = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(min(type, .accessibility3)))
        figure = min(UIFontMetrics(forTextStyle: .largeTitle).scaledValue(for: 42, compatibleWith: t), 52)   // the 120 pt width holds "−2.3" at 52
        label = UIFontMetrics(forTextStyle: .caption2).scaledValue(for: 10, compatibleWith: t)
        rows = type >= .accessibility3 ? 2 : 1
    }

    /// 64 at the default sizes, growing by what the figure and the label rows add.
    var height: CGFloat { max(64, (64 + (figure - 42) * 1.2 + (CGFloat(2 * rows) * label - 20) * 1.25).rounded(.up)) }
}

private struct ReadingBlock: View {
    let model: ControlsModel
    let lost: Double
    let match: Double?
    let type: ReadingType
    let trailing: Bool

    var body: some View {
        VStack(alignment: trailing ? .trailing : .leading, spacing: 2) {
            Text(model.exposureFigure)
                .font(.system(size: type.figure, weight: .semibold, design: .monospaced))
                .lineLimit(1)
                .tracking(-1.5)
            // The label lines stay quieter than the figure and the dial's value.
            Group {
                Text(model.exposureWords.uppercased())
                Text(ScreenText.readingLine(lost: lost, match: match))
            }
            .font(.system(size: type.label, weight: .semibold, design: .monospaced))
            .tracking(0.6)
            .foregroundStyle(.white.opacity(0.7))
            .lineLimit(type.rows)
        }
        .foregroundStyle(.white)
        .minimumScaleFactor(0.5)
        .upright(fit: min(120 / type.height, type.height / 120))   // on its side the 120 pt wide block must fit its own frame
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: trailing ? .topTrailing : .topLeading)
        // A soft dark pool keeps the white legible over a bright picture without a hard shadow.
        .background {
            Ellipse()
                .fill(.black.opacity(0.35))
                .padding(-12)
                .blur(radius: 18)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Exposure")
        .accessibilityValue("Exposure \(model.exposureFigure) \(model.exposureWords), \(ScreenText.reading(lost: lost))"
                            + (match.map { String(format: ", Viewfinder matched the photo within delta E %.1f", $0) } ?? ""))
        .accessibilityShowsLargeContentViewer {
            Text("\(model.exposureFigure) \(ScreenText.reading(lost: lost))" + (match.map { String(format: ", \u{394}E %.1f", $0) } ?? ""))
        }
    }
}
