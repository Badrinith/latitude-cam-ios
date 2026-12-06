//
//  ViewfinderScreen.swift
//  LatitudeCam
//
//  The camera screen, plus the Manual Controls sheet it presents.
//

import SwiftUI

// MARK: - Live preview
//
// Frames arrive 30 times a second. This view observes the frame buffer alone, so
// SwiftUI reinvalidates a single Image and leaves the chrome — sliders, film
// strip, sheets — untouched. Observing the whole camera (or forcing a new .id on
// the screen) rebuilt every control mid-gesture, which is what made the buttons
// feel dead.

struct CameraPreview: View {
    @ObservedObject var frames: FrameBuffer

    var body: some View {
        GeometryReader { geo in
            if let image = frames.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
            } else {
                StripePattern.viewfinder
                    .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .ignoresSafeArea()
    }
}

/// Dims what the chosen aspect ratio will crop away, so the badge is a promise
/// the user can see rather than a label.
struct AspectMask: View {
    var aspect: String

    var body: some View {
        GeometryReader { geo in
            if let ratio = Pref.aspectRatio(aspect) {
                let keepHeight = min(geo.size.height, geo.size.width * ratio)
                let bar = max(0, (geo.size.height - keepHeight) / 2)
                VStack(spacing: 0) {
                    Color.black.opacity(0.55).frame(height: bar)
                    Spacer(minLength: 0)
                    Color.black.opacity(0.55).frame(height: bar)
                }
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}

/// Reports session state. Separate from the preview because status changes a
/// handful of times per launch, not 30 times a second.
struct CameraStatusPill: View {
    @ObservedObject var camera: CameraManager

    var body: some View {
        if let text = message {
            Text(text)
                .font(.mono(10, .medium))
                .foregroundStyle(Tone.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .glass(radius: 8)
        }
    }

    private var message: String? {
        switch camera.status {
        case .running:              return nil
        case .idle:                 return "STARTING CAMERA…"
        case .requestingPermission: return "AWAITING CAMERA ACCESS"
        case .denied:               return "CAMERA ACCESS DENIED — SETTINGS › LATITUDE"
        case .noDevice:             return "NO CAMERA ON THIS DEVICE"
        case .failed(let reason):   return "CAMERA ERROR — \(reason.uppercased())"
        }
    }
}

// MARK: - Meter readout
//
// Signed deviation from the metering target, with the verdict spelled out. Its
// own leaf so the 4Hz republish does not rebuild the screen around it.

struct MeterReadout: View {
    let frames: FrameBuffer
    var rotation: Angle

    @StateObject private var meter = HistogramSampler(bins: 32, samplesPerSecond: 4)

    var body: some View {
        HStack(spacing: 6) {
            Text(deviation)
                .font(.mono(13, .bold))
                .foregroundStyle(verdictColor)
                .contentTransition(.numericText())
            Text(verdict)
                .font(.mono(8, .semibold))
                .kerning(1.2)
                .foregroundStyle(verdictColor.opacity(0.8))
        }
        .rotationEffect(rotation)
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .glass(radius: 14)
        .onAppear { meter.follow(frames) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Exposure")
        .accessibilityValue(spoken)
    }

    private var stops: Double { meter.data.deviationStops }

    private var deviation: String {
        meter.data.hasData ? String(format: "%+.1f", stops) : "—"
    }

    private var verdict: String {
        guard meter.data.hasData else { return "METER" }
        if meter.data.isWellExposed { return "GOOD" }
        return stops < 0 ? "UNDER" : "OVER"
    }

    /// Severity, not decoration: amber is what "selected" looks like everywhere
    /// else here, so a drift worth acting on gets its own red.
    private var verdictColor: Color {
        guard meter.data.hasData else { return Tone.quaternary }
        if meter.data.isWellExposed { return Color(hex: 0x6FBF8F) }
        return abs(stops) > 1.5 ? Color(hex: 0xE2685A) : Color(hex: 0xE0A44E)
    }

    private var spoken: String {
        guard meter.data.hasData else { return "Metering" }
        return meter.data.isWellExposed
            ? "Good"
            : String(format: "%@ by %.1f stops", stops < 0 ? "Under" : "Over", abs(stops))
    }
}

// MARK: - Live histogram
//
// Owns its sampler so the 5Hz republish stays inside this leaf. Hanging the
// sampler off ViewfinderScreen would drag the whole screen along with it.

struct LiveHistogramView: View {
    let frames: FrameBuffer
    var style: String

    @StateObject private var sampler = HistogramSampler()

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Canvas { context, size in
                if style == "RGB" {
                    draw(sampler.data.red, in: &context, size: size, color: .red)
                    draw(sampler.data.green, in: &context, size: size, color: .green)
                    draw(sampler.data.blue, in: &context, size: size, color: .blue)
                } else {
                    draw(sampler.data.luma, in: &context, size: size, color: Accent.amber, opacity: 0.95)
                }
            }
            .frame(width: 84, height: 30)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .frame(width: 96, alignment: .leading)
        .glass(radius: 8)
        .onAppear { sampler.follow(frames) }
    }

    private func draw(
        _ buckets: [Double],
        in context: inout GraphicsContext,
        size: CGSize,
        color: Color,
        opacity: Double = 0.55
    ) {
        guard buckets.count > 1 else { return }
        let step = size.width / CGFloat(buckets.count - 1)

        var path = Path()
        path.move(to: CGPoint(x: 0, y: size.height))
        for (i, value) in buckets.enumerated() {
            path.addLine(to: CGPoint(
                x: CGFloat(i) * step,
                y: size.height - CGFloat(value) * size.height
            ))
        }
        path.addLine(to: CGPoint(x: size.width, y: size.height))
        path.closeSubpath()

        context.fill(path, with: .color(color.opacity(opacity)))
    }
}

// MARK: - Viewfinder

struct ViewfinderScreen: View {
    @EnvironmentObject var app: AppState

    @AppStorage(Pref.grid) private var gridStyle = "Rule of Thirds"
    @AppStorage(Pref.aspect) private var aspect = "3:2"
    @AppStorage(Pref.histogramStyle) private var histogramStyle = "Luma"
    @AppStorage(Pref.rawProgressDesign) private var rawProgressDesign = "01 Aperture Bloom"
    @AppStorage(Pref.viewfinderControls) private var controlStyle = "Top Plate"
    @AppStorage(Pref.captureFormat) private var captureFormat = "RAW + JPEG"

    @StateObject private var orientation = DeviceOrientation()
    @State private var reticle: CGPoint?
    /// Whether the switch row is unfolded. Collapsed by default is wrong — the
    /// switches are how the frame is set up — but it has to be foldable, since
    /// five buttons across the top is five buttons over the picture.
    @State private var stripMenuOpen = true
    /// Which setting the Strip style's barrel is driving. Held here so the
    /// selector at the top and the barrel at the bottom are the same choice.
    @State private var stripSetting: ActiveDial.Key = .shutter
    /// Pill deck only. Whether the value pill has grown into its scale.
    @State private var pillOpen = false
    /// Pill deck only. Whether the levels are lit and answering.
    ///
    /// Distinct from `proMode`, which is whether they exist at all. A camera
    /// that keeps its dials up after you have stopped using them is covering
    /// the thing you are trying to look at — so they dim themselves and come
    /// back on a touch. Swiping them away is the deliberate act, and that is
    /// what turns PRO off.
    @State private var dialsAwake = true
    @State private var dialIdle: Task<Void, Never>?
    @State private var lastPreviewSize: CGSize?
    @State private var lastPinch: CGFloat = 1
    /// Bellows only. Kept here rather than inside the drawer so the drawer's
    /// position survives the deck being rebuilt by an unrelated state change.
    @State private var bellowsOpen = false
    /// The chrome's width, captured where it is known so the preview inset can
    /// use the same plate height the plate itself uses.
    @State private var chromeWidth: CGFloat = 393
    @State private var chromeSafeTop: CGFloat = 46

    /// Top Plate only. Set while a dial is turning and cleared a beat after it
    /// stops, which is what puts the barrel on screen and takes it away again.
    @State private var activeDial: ActiveDial?
    @State private var dialIdleTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            Ink.base.ignoresSafeArea()

            // Grouped so Top Plate can inset the whole picture below its metal
            // band in one place. The plate is opaque — in the handoff the frame
            // starts under it rather than running behind it — and the mask, the
            // grid, the measured size and the reticle all have to agree about
            // where the picture actually is, or metering lands off the thumb.
            ZStack {
                CameraPreview(frames: app.cameraManager.frames)
                    .contentShape(Rectangle())
                    // A spatial tap rather than a zero-distance drag: a drag gesture
                    // fires on the first finger of a pinch too, so metering used to
                    // jump to wherever the pinch began.
                    .onTapGesture { location in meter(at: location) }
                    .gesture(
                        MagnificationGesture()
                            .onChanged { value in
                                // Relative to the last reading, not to the start of the
                                // gesture — otherwise the zoom snaps back to where the
                                // pinch began every time the scale is re-read.
                                let step = value / lastPinch
                                lastPinch = value
                                app.pinchZoom(by: step)
                            }
                            .onEnded { _ in
                                lastPinch = 1
                                Haptics.detent()
                            }
                    )

                AspectMask(aspect: aspect)

                CompositionGrid(style: gridStyle)

                GeometryReader { geo in
                    Color.clear
                        .onAppear { lastPreviewSize = geo.size }
                        .onChange(of: geo.size) { _, size in lastPreviewSize = size }
                }
                .allowsHitTesting(false)

                if let reticle {
                    Rectangle()
                        .strokeBorder(Accent.amber, lineWidth: 1)
                        .frame(width: 66, height: 66)
                        .position(reticle)
                        .allowsHitTesting(false)
                        .transition(.scale(scale: 1.35).combined(with: .opacity))
                        .zIndex(3)
                }
            }
            // With the dials out, the picture starts below them. Running the
            // frame behind the plate means the top of what the camera sees is
            // under metal — fine when the plate is a thin switch strip, wrong
            // when it is a full deck of dials, because the part of the shot
            // being composed is the part that is covered.
            .padding(.top, controlStyle == "Top Plate" && app.proMode
                     ? TopPlateBand.height(proOpen: true, width: chromeWidth, safeTop: chromeSafeTop) : 0)
            // Always bleeds past every edge; only the top inset holds it clear
            // of the dials. Constraining any edge left a strip of bare
            // background showing under the picture — the bar below the release.
            .ignoresSafeArea()

            chrome

            if app.rawCaptureInProgress {
                RAWCaptureProgressOverlay(
                    design: rawProgressDesign,
                    progress: app.rawCaptureProgress
                )
                .allowsHitTesting(false)
                .zIndex(4)
            }

            if let message = app.lastSaveMessage {
                Text(message)
                    .font(.ui(13, .semibold))
                    .foregroundStyle(Tone.primary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .glass(radius: 12)
                    .transition(.opacity)
                    .zIndex(2)
            }

            if app.proSheetOpen {
                BottomSheet(onDismiss: { app.proSheetOpen = false }) {
                    ManualControlsSheet()
                }
                .zIndex(1)
            }
        }
        // Scoped to the sheet only. Animating the whole ZStack meant every frame
        // arriving from the camera kicked off an implicit animation.
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: app.proSheetOpen)
        .animation(.easeInOut(duration: 0.2), value: app.lastSaveMessage)
    }

    /// The corner instruments. Unlike the barrels these are glyphs in round
    /// buttons, so they turn in place — a round button is the same shape at every
    /// angle, and only what is printed on it needs to come back upright.
    ///
    /// The exposure readouts that used to sit up here are gone: the chips above
    /// the shutter show the same three values and are now the way to change them,
    /// so keeping a second copy at arm's reach was two of everything.
    /// Instruments across the top, in one strip.
    ///
    /// They were a column down the right edge, which put them under the hand
    /// holding the phone and made each one 32pt — small for a control you reach
    /// for while framing. A row along the top is clear of the grip, and the
    /// buttons grow to 42.
    @ViewBuilder private var chrome: some View {
        Group {
            switch controlStyle {
            case "Top Plate": topPlateChrome
            case "Strip":     stripChrome
            case "Pill":      pillChrome
            default:          classicChrome
            }
        }
        // The system's Camera Control HUD draws over the frame while the
        // hardware button is in use. Standing our own dials down for that
        // moment keeps two sets of controls from arguing over the same
        // setting in the same corner of the glass.
        //
        // On every body without the button this flag is false for the life of
        // the app, so this modifier resolves to full opacity and nothing else
        // changes.
        .opacity(app.cameraManager.cameraControlActive ? 0.25 : 1)
        .animation(.easeOut(duration: 0.2), value: app.cameraManager.cameraControlActive)
    }

    /// The classic top, plus the capture readout stationed on the sky edge.
    ///
    /// The readout is turned as one piece rather than term by term — `FrameReadout`
    /// says so in its own doc comment, and turning the terms separately leaves the
    /// capsule lying flat while the words stand on end. Positioned rather than
    /// stacked, so growing tall when turned pushes nothing else down.
    private var pillChrome: some View {
        GeometryReader { geo in
            ZStack {
                VStack(spacing: 9) {
                    controlRow
                        .padding(.top, 6)

                    if !turned { upsideInstruments }

                    Spacer(minLength: 0)
                }

                if turned { turnedInstruments(in: geo.size) }
            }
            // Bounded, and anchored at the bottom.
            //
            // pillDeck is a GeometryReader, which fills whatever it is given —
            // as a plain overlay that was the entire frame, and its
            // contentShape made all of it hit-testable. Every tap meant for the
            // switches at the top was landing on the deck instead. Its internal
            // positions are all measured up from its own foot, so bounding the
            // height leaves them where they were.
            .overlay(alignment: .bottom) {
                pillDeck.frame(height: Self.deckHeight)
            }
        }
    }

    /// Upright: meter and zoom on a line, histogram and status beneath, and the
    /// capture readout under the switches. Three stations down the top of the
    /// frame, which is what the screen's width affords.
    private var upsideInstruments: some View {
        VStack(spacing: 9) {
            FrameReadout(aspect: aspect, format: captureFormat)
                .fixedSize()

            HStack(spacing: 7) {
                MeterReadout(frames: app.cameraManager.frames, rotation: .zero)
                if let wide = app.cameraManager.lenses.first(where: { $0.id == "wide" }) {
                    Text(String(format: "%.1f×", app.zoom / Double(wide.zoom)))
                        .font(.mono(11, .semibold))
                        .foregroundStyle(Accent.amber)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .glass(radius: 14)
                }
            }

            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    LiveHistogramView(frames: app.cameraManager.frames, style: histogramStyle)
                    CameraStatusPill(camera: app.cameraManager)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
        }
    }

    /// Turned: the same three things become one panel along the sky edge.
    ///
    /// They were scattered — the readout on the edge, the histogram left flat
    /// at the top-left, the meter squeezed under the switches — which is three
    /// instruments in three places and only one of them facing the reader. Laid
    /// out on a line and turned as a single piece, they read as one panel down
    /// what is now the top of the frame, in the order you use them: what the
    /// exposure is doing, what the frame contains, what the camera is set to.
    private func turnedInstruments(in size: CGSize) -> some View {
        HStack(spacing: 10) {
            MeterReadout(frames: app.cameraManager.frames, rotation: .zero)
            LiveHistogramView(frames: app.cameraManager.frames, style: histogramStyle)
            FrameReadout(aspect: aspect, format: captureFormat)
        }
        .fixedSize()
        // A shade under full size. At 1.0 the panel is about 440pt long and its
        // foot lands on the setting bar; this buys the clearance without
        // costing legibility.
        .scaleEffect(0.92)
        .rotationEffect(orientation.angle)
        .position(instrumentCentre(in: size))
        // `.position` gives a view its parent's whole frame and then draws the
        // content at a point, so this panel was covering the screen for hit
        // testing. Nothing here is a control.
        .allowsHitTesting(false)
        .animation(.spring(response: 0.32, dampingFraction: 0.84), value: orientation.edge)
    }

    /// Hard against the sky edge, and centred in the run of it the deck leaves.
    ///
    /// Not the screen's midpoint. The deck is the screen's full width now, so a
    /// panel centred on the midpoint puts its foot across the setting bar's far
    /// end. Centred between the switches above and the deck below it clears
    /// both, and with the deck at one end of that edge it still reads as
    /// centred on the run the eye actually sees.
    private func instrumentCentre(in size: CGSize) -> CGPoint {
        switch orientation.edge {
        case .bottom:
            return CGPoint(x: size.width / 2, y: 122)
        case .leading:
            return CGPoint(x: size.width - Self.instrumentBreadth / 2,
                           y: Self.instrumentRun(in: size))
        case .trailing:
            return CGPoint(x: Self.instrumentBreadth / 2,
                           y: Self.instrumentRun(in: size))
        }
    }

    /// Midway between the switches at the head of the frame and the deck at its
    /// foot — the only stretch of the sky edge that belongs to nothing else.
    private static func instrumentRun(in size: CGSize) -> CGFloat {
        let headroom: CGFloat = 96
        return (headroom + (size.height - deckHeight)) / 2
    }

    /// How much of the screen's width the turned panel takes: its upright
    /// height, at 0.92, plus air.
    private static let instrumentBreadth: CGFloat = 56

    /// Meter, histogram and readout on a line, at 0.92.
    private static let instrumentLength: CGFloat = 400

    /// Everything the deck occupies, measured from the bottom of the screen.
    ///
    /// Not private, so a test can hold it down. The deck is a GeometryReader
    /// and will fill whatever it is handed; unbounded it covered the frame and
    /// took every press meant for the switches at the top.
    static let deckHeight: CGFloat =
        bandInset + filmBand + shutterBand + pillBand

    /// Under the switches upright; against whichever side is the sky once the
    /// body is turned, where a tall block has the screen's long edge to lie
    /// along instead of its short one.
    ///
    /// Not centred on that edge: turned, the readout is about 240pt long and the
    /// bar and pill occupy the lower half, so a centred block sat across the
    /// setting bar. A third of the way down clears both it and the meter row
    /// above.
    private func readoutCentre(in size: CGSize) -> CGPoint {
        switch orientation.edge {
        case .bottom:   return CGPoint(x: size.width / 2, y: 122)
        // Turned anticlockwise the left edge is the ground, so the right is the
        // sky, and the readout goes there. Mirrored the other way.
        case .leading:  return CGPoint(x: size.width - 52, y: size.height * 0.32)
        case .trailing: return CGPoint(x: 52, y: size.height * 0.32)
        }
    }

    /// The handoff's screen. Unlike the other three styles this is not a deck
    /// hung under the existing chrome — the metal plate replaces the glass
    /// strip outright, so the whole frame is arranged here rather than layered
    /// over the classic one.
    private var topPlateChrome: some View {
        GeometryReader { chrome in
        let width = chrome.size.width
        let safeTop = chrome.safeAreaInsets.top
        VStack(spacing: 0) {
            TopPlateBand(
                rotation: orientation.angle,
                compact: orientation.edge != .bottom,
                onSettings: { app.go(.settings) },
                onCycleGrid: cycleGrid,
                onCycleAspect: cycleAspect,
                aspect: aspect,
                onDialTurn: showBarrel,
                onResetDial: resetDial,
                width: width,
                safeTop: safeTop
            )

            // In the stack, between the plate and the deck — not floating over
            // them on a padding computed from the plate's height. Three separate
            // attempts to hand-compute that offset each landed the barrel on the
            // histogram, because the number had to duplicate the plate's own
            // geometry (its inset, its PRO state) and stay in step with it.
            //
            // Here nothing is duplicated: the barrel takes its own height out of
            // the stack, and the deck below — instruments and all — is pushed
            // down by exactly that much, whatever the body or the plate is doing.
            if let activeDial, orientation.edge == .bottom {
                DialBarrel(dial: activeDial, rotation: .zero,
                           onScrub: { scrub(activeDial.key, by: $0) })
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
                    .transition(.opacity.combined(with: .offset(y: -10)))
                    .zIndex(4)
            }

            TopPlateDeck(
                rotation: orientation.angle,
                landscape: orientation.edge != .bottom,
                histogramStyle: histogramStyle,
                aspect: aspect,
                onSettings: { app.go(.settings) },
                onFilmSim: { app.go(.filmSim) },
                onLibrary: { app.go(.library) },
                onFire: fire,
                width: width
            )
            .background(alignment: .bottom) {
                deckShade
                    .frame(height: PlateMetrics.deckShadeHeight(forWidth: width))
                    // Gone while the dials are out. With the plate deep and the
                    // picture inset below it, the shade had nothing left to
                    // back and read as a black band under the release.
                    .opacity(app.proMode ? 0 : 1)
                    // Stops where the controls stop. Drawn past them it is a
                    // black band under the release with nothing in it.
                    .allowsHitTesting(false)
            }
        }
        .ignoresSafeArea(edges: .top)
        // Turned, both bands go against the edges that are physically up and
        // down rather than the ones the portrait layout calls top and bottom.
        // Pinning them to .top and .bottom is what put the barrel over the
        // switch row and the film strip on top of the shutter.
        //
        // The barrel takes the ground edge and film takes the sky. The barrel is
        // the one that gets dragged — it is a control, not a readout — so it
        // belongs where the thumb already is when the phone is held one-handed.
        // Film is a swipe you make deliberately, and it can be reached for.
        .overlay {
            if orientation.edge != .bottom {
                GeometryReader { geo in
                    if let activeDial {
                        rotatedBand(
                            DialBarrel(dial: activeDial, rotation: .zero,
                                       onScrub: { scrub(activeDial.key, by: $0) })
                                .padding(.horizontal, 14),
                            thickness: 62, at: orientation.edge, in: geo.size
                        )
                    }
                }
                .transition(.opacity)
                .zIndex(4)
            }
        }
        // One spring for the whole turn. Portrait and landscape are different
        // view trees and SwiftUI cannot interpolate between two trees, so the
        // honest smooth answer is a cross-fade rather than a pretended morph —
        // and everything that does survive the change (the bands' angle and
        // centre) rides the same spring, so nothing arrives on its own beat.
        .animation(.spring(response: 0.42, dampingFraction: 0.86), value: orientation.edge)
        .animation(.spring(response: 0.34, dampingFraction: 0.84), value: app.proMode)
        .animation(.easeOut(duration: 0.22), value: activeDial)
        }
    }

    /// The picture itself: below the plate, above the release and the lens row.
    ///
    /// Landscape bands are laid out inside this rather than against the whole
    /// screen. Measured against the screen, a band is the full height — its top
    /// end reached up into the plate and its foot came down onto the shutter
    /// row, which is the overlap that was reported.
    private func viewfinderRegion(in size: CGSize) -> CGRect {
        let top = TopPlateBand.height(proOpen: app.proMode, width: size.width)
        // Lens row, the release, and the padding under it.
        let bottom: CGFloat = 170
        return CGRect(
            x: 0, y: top,
            width: size.width,
            height: max(140, size.height - top - bottom)
        )
    }

    /// Lays a band along the picture's long side, turns it to face the user, and
    /// parks it against one edge of the picture — never outside it. The frame
    /// stays constant through the rotation, which is what lets the move animate
    /// rather than snap.
    private func rotatedBand<C: View>(
        _ content: C, thickness: CGFloat,
        at edge: DeviceOrientation.Edge, in size: CGSize,
        inset: CGFloat = 0
    ) -> some View {
        let region = viewfinderRegion(in: size)
        let centre: CGPoint
        switch edge {
        case .leading:
            centre = CGPoint(x: region.minX + inset + thickness / 2 + 8, y: region.midY)
        case .trailing:
            centre = CGPoint(x: region.maxX - inset - thickness / 2 - 8, y: region.midY)
        case .bottom:
            centre = CGPoint(x: region.midX, y: region.maxY - inset - thickness / 2 - 8)
        }
        return content
            // Inset from the picture's ends too, so a band never runs edge to
            // edge across the frame it is sitting on.
            .frame(width: region.height - 28, height: thickness)
            .rotationEffect(orientation.angle)
            .position(centre)
    }

    /// Double tapping a dial puts that one control back to automatic, the way
    /// clicking a lens ring back to A does. Only the dial touched — a reset
    /// that quietly took the other four with it would be a trap.
    private func resetDial(_ key: ActiveDial.Key) {
        switch key {
        case .iso, .shutter:
            app.autoExposure = true
        case .white:
            app.whiteBalance = AppState.defaultControls.whiteBalance
        case .exposure:
            app.exposureComp = AppState.defaultControls.exposureComp
        case .aperture:
            // From the same defaults as the others. A literal index here is a
            // second opinion about what "default aperture" means, and the two
            // drift apart silently.
            app.aperture = AppState.defaultControls.aperture
        case .focus:
            // Focus goes back to the camera, the same way shutter and ISO go
            // back to metering for themselves.
            app.autoFocus = true
        }
        activeDial = nil
    }

    /// Dragging the barrel drives the same value its dial does. The key is
    /// carried on the active dial so this does not have to guess which control
    /// is on screen.
    private func scrub(_ key: ActiveDial.Key, by delta: Double) {
        switch key {
        case .aperture:
            // The same continuous step every other control takes. Rounding to
            // an index here and reading it back next frame is what threw away
            // every movement short of half a stop.
            step(\.aperture, by: delta, stops: AppState.apertureStops.count)
        case .iso:
            // Same reason as the dial: a value the camera is not reading is not
            // a control.
            if app.autoExposure { app.autoExposure = false }
            step(\.iso, by: delta, stops: AppState.isoStops.count)
        case .shutter:
            if app.autoExposure { app.autoExposure = false }
            step(\.shutter, by: delta, stops: AppState.shutterStops.count)
        case .white:    step(\.whiteBalance, by: delta, stops: AppState.whiteBalanceStops.count)
        case .exposure: step(\.exposureComp, by: delta, stops: AppState.evDetents)
        case .focus:
            // Scrubbing focus takes it off auto, as turning its dial does.
            if app.autoFocus { app.autoFocus = false }
            let stops = AppState.focusStops.count
            let before = KnobMath.detent(app.focusDial, stops: stops)
            app.focusDial = KnobMath.clamp(app.focusDial + delta)
            if KnobMath.detent(app.focusDial, stops: stops) != before { Haptics.detent() }
        }
        refreshBarrel(key)
    }

    /// Clicks only when the detent actually changes, so the barrel ticks in step
    /// with the number rather than on every pixel of travel.
    private func step(_ path: ReferenceWritableKeyPath<AppState, Double>, by delta: Double, stops: Int) {
        let before = KnobMath.detent(app[keyPath: path], stops: stops)
        app[keyPath: path] = KnobMath.clamp(app[keyPath: path] + delta)
        if KnobMath.detent(app[keyPath: path], stops: stops) != before { Haptics.detent() }
    }

    /// What the named control reads *now*.
    ///
    /// The single place the barrel gets its text, so it can never disagree with
    /// the plate. The dial used to hand its own reading along with the turn,
    /// but a view's stored properties are the values it was last *built* with —
    /// so the string arrived one render stale and the barrel showed the reading
    /// from before the change that summoned it. Most visible on a reset, where
    /// the old value hung there until something else redrew.
    private func reading(of key: ActiveDial.Key) -> String {
        switch key {
        case .aperture: return AppState.apertureLabels[app.apertureIndex]
        case .iso:      return app.isoLabel
        case .shutter:  return app.shutterLabel
        case .white:    return app.kelvinLabel
        case .exposure: return String(format: "%+.1f EV", app.evValue)
        case .focus:    return app.focusLabel
        }
    }

    /// And where it sits on its ladder, for the barrel's travel.
    private func position(of key: ActiveDial.Key) -> Double {
        switch key {
        case .aperture: return app.aperture
        case .iso:      return app.iso
        case .shutter:  return app.shutter
        case .white:    return app.whiteBalance
        case .exposure: return app.exposureComp
        case .focus:    return app.focusDial
        }
    }

    /// Keeps the reading under the index current while the barrel is dragged,
    /// and restarts the clock that retires it.
    private func refreshBarrel(_ key: ActiveDial.Key) {
        present(key, name: activeDial?.name ?? "")
    }

    /// Shows the barrel for the dial being turned, and starts the clock that
    /// retires it. Restarted on every change, so a long adjustment keeps it up
    /// and letting go puts it away.
    ///
    /// Only the key and the name are taken from the caller. The reading and the
    /// position are read from the app, so what the barrel shows is what the
    /// camera is set to rather than what the dial believed a frame ago.
    private func showBarrel(_ dial: ActiveDial) {
        present(dial.key, name: dial.name)
    }

    private func present(_ key: ActiveDial.Key, name: String) {
        activeDial = ActiveDial(key: key, name: name,
                                reading: reading(of: key), value: position(of: key))
        dialIdleTask?.cancel()
        dialIdleTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.4))
            guard !Task.isCancelled else { return }
            activeDial = nil
        }
    }

    private var classicChrome: some View {
        VStack(spacing: 9) {
            controlRow
                .padding(.top, 6)

            HStack(spacing: 7) {
                MeterReadout(
                    frames: app.cameraManager.frames,
                    rotation: orientation.angle
                )

                // The lens buttons name the nearest marked focal length; between
                // them only a number can say where you actually are.
                if let wide = app.cameraManager.lenses.first(where: { $0.id == "wide" }) {
                    Text(String(format: "%.1f×", app.zoom / Double(wide.zoom)))
                        .font(.mono(11, .semibold))
                        .foregroundStyle(Accent.amber)
                        .rotationEffect(orientation.angle)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .glass(radius: 14)
                }
            }

            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    LiveHistogramView(
                        frames: app.cameraManager.frames,
                        style: histogramStyle
                    )
                    CameraStatusPill(camera: app.cameraManager)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.top, 2)

            Spacer(minLength: 0)
        }
        .overlay(alignment: .bottom) { deck }
    }

    /// One capsule rather than five floating circles: the strip reads as a top
    /// plate, and the shared ground is what keeps five glyphs from looking like
    /// five unrelated decisions.
    private var controlRow: some View {
        HStack(spacing: 8) {
            Button { app.flipCamera() } label: {
                optionLabel {
                    Image(systemName: "arrow.triangle.2.circlepath.camera")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(app.usingFrontCamera ? Accent.amber : Tone.primary)
                        .rotationEffect(orientation.angle)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Switch camera")

            Button { app.go(.settings) } label: {
                optionLabel {
                    Image(systemName: "gearshape")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(Tone.primary)
                        .rotationEffect(orientation.angle)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")

            if app.cameraManager.supportsPortrait {
                Button { app.togglePortrait() } label: {
                    optionLabel {
                        Image(systemName: "person.and.background.dotted")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(app.portrait ? Accent.amber : Tone.primary)
                            .rotationEffect(orientation.angle)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Portrait")
            }

            Button { cycleAspect() } label: {
                optionLabel {
                    Text(aspect)
                        .font(.mono(13, .semibold))
                        .foregroundStyle(Tone.primary)
                        .rotationEffect(orientation.angle)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Aspect ratio")
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .glass(radius: 34)
    }

    /// Everything a thumb needs, in the band below the picture: the pro barrels,
    /// the release, then the film barrel. Nothing sits over the frame — the knob
    /// this replaces occupied the lower 340pt of every shot.
    ///
    /// The app stays locked to portrait, so turning the body does not reflow the
    /// picture. What moves is the controls: they travel to whichever screen edge
    /// is now facing the ground and turn as a whole to face the user. Turning the
    /// lettering alone was not enough — a barrel you drag sideways is the wrong
    /// shape entirely once sideways has become up. The release does not move; a
    /// shutter you have to hunt for is worse than one held at an odd angle.
    /// Taken from the cluster itself, not guessed alongside it. At 118 the open
    /// cluster overflowed its band and was drawn — and touched — over the shutter
    /// row beneath, so controls there stopped responding while nothing looked
    /// wrong. A frame does not clip what overflows it.
    private static let clusterBand: CGFloat = BarrelCluster.expandedHeight + 18
    /// Exposed so the relationship above can be asserted rather than eyeballed.
    static var clusterBandHeight: CGFloat { clusterBand }
    // Film Label expands to reveal the same family and stock rails. Reserve its
    // full height even while closed so the shutter never shifts or overlaps.
    private static let filmBand: CGFloat = 128
    private static let shutterBand: CGFloat = 80
    private static let bandInset: CGFloat = 12

    /// One view tree in every orientation.
    ///
    /// The first attempt branched on orientation and built two different trees.
    /// SwiftUI cannot interpolate between two trees, so it swapped them — which
    /// is exactly the jump that was reported. Here the blocks are laid out at a
    /// constant size and only their rotation and centre change, and both of those
    /// animate. Nothing resizes, so there is nothing left to snap.
    /// Which deck is on screen. All three keep the shutter row — the release,
    /// the roll, PRO and the lens selector are how the camera is operated at
    /// all, and a control style is a choice about the settings around them, not
    /// about whether the camera still works.
    @ViewBuilder private var deck: some View {
        switch controlStyle {
        case "Bellows Drawer": bellowsDeck
        case "Crown": crownDeck
        case "Pill": pillDeck
        default: filmLabelDeck
        }
    }

    /// 06 · One value, on a pill that becomes its own scale.
    ///
    /// Built on the same three bands as the film-label deck rather than a
    /// VStack of its own. The first pass used a stack with a rotation on each
    /// child, which put the pill in the middle of the frame when the body was
    /// turned and let it drift off centre upright — `band` already lays a
    /// station along the screen's width and turns it about its own centre, and
    /// every deck that works here goes through it.
    /// Every station keeps its place when the body is turned; only the lettering
    /// follows gravity.
    ///
    /// The other decks march their bands round to whichever edge is now the
    /// ground, which is faithful to a camera but means the film selector — the
    /// one control the thumb reaches for without looking — is somewhere new
    /// every time the phone moves. Here the deck is the deck, and turning the
    /// body turns the engraving rather than the furniture. `Barrel` already had
    /// `engravingRotation` for exactly this; the rest of the deck now does the
    /// same thing.
    private var pillDeck: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .topLeading) {
                deckShade
                    .frame(height: 190)
                    .frame(maxHeight: .infinity, alignment: .bottom)

                pillCluster(across: size)
                    .frame(width: Self.deckWidth(in: size, turned: turned),
                           height: Self.pillBand)
                    .position(
                        x: thumbX(in: size),
                        y: size.height - Self.bandInset - Self.filmBand
                            - Self.shutterBand - Self.pillBand / 2
                    )

                // The film selector belongs to every deck, not to one of them.
                // Leaving it out of the first pass is what lost the filters.
                // Identical in both orientations, and deliberately not turned.
                // Two attempts at rotating it are in the history: the tiers are
                // 26 and 42pt and Barrel sets its live engraving at 15, so a
                // name on its side clips whatever the tiers grow to inside a
                // 128pt band. Left alone it stays where the thumb learned it.
                FilmTwoTier(onOpenDetail: { app.go(.filmSim) })
                    .frame(width: Self.deckWidth(in: size, turned: turned),
                           height: Self.filmBand)
                .position(
                    x: thumbX(in: size),
                    y: size.height - Self.bandInset - Self.filmBand / 2
                )

                pillShutterRow
                    .frame(width: Self.deckWidth(in: size, turned: turned),
                           height: Self.shutterBand)
                    .position(
                        x: thumbX(in: size),
                        y: size.height - Self.bandInset - Self.filmBand - Self.shutterBand / 2
                    )

            }
            .animation(.spring(response: 0.32, dampingFraction: 0.84), value: app.proMode)
            .animation(.spring(response: 0.34, dampingFraction: 0.86), value: orientation.edge)
            .contentShape(Rectangle())
            .simultaneousGesture(levelSwipe)
            // Off PRO there is no bar, so an open scale would be a ladder with
            // nothing naming it.
            .onChange(of: app.proMode) { _, pro in
                if pro {
                    wakeDials()
                } else {
                    pillOpen = false
                    dialIdle?.cancel()
                    dialsAwake = true
                }
            }
            // Also on appear, not only on change. Launching with PRO already
            // on fires no change, so the clock never started and the levels sat
            // lit forever — which is exactly the state this is meant to end.
            .onAppear { wakeDials() }
            // And again when the viewfinder actually becomes the screen. The
            // deck mounts behind the splash, so the clock was running while the
            // splash still covered it and the dials had timed out before they
            // were ever seen.
            .onChange(of: app.screen) { _, screen in
                if screen == .viewfinder { wakeDials() }
            }
            .onDisappear { dialIdle?.cancel() }
        }
    }

    /// The bar and the pill, as one block.
    private func pillCluster(across size: CGSize) -> some View {
        let w = PillMetrics.railWidth(forWidth: Self.deckWidth(in: size, turned: turned))
        return VStack(spacing: 10) {
            if app.proMode {
                // Level 1 — what you are turning.
                SettingBar(keys: Self.pillKeys, active: $stripSetting,
                           width: w, rotation: orientation.angle)
                // Level 2 — how much of it.
                ValuePill(key: stripSetting, open: $pillOpen,
                          width: w, rotation: orientation.angle)
            }
        }
        .transition(.opacity.combined(with: .offset(y: 22)))
        .opacity(dialsAwake ? 1 : 0)
        .allowsHitTesting(dialsAwake)
        .animation(.easeOut(duration: 0.35), value: dialsAwake)
        // Any touch on the levels is using them, so it wakes them and restarts
        // the clock. Simultaneous, so the bar's taps and the pill's drag still
        // land — this only listens.
        .simultaneousGesture(
            DragGesture(minimumDistance: 0).onChanged { _ in wakeDials() }
        )
        // Centred in the band rather than pushed to its foot: bottom-aligned
        // put the pill hard against the release, and the two read as one
        // crowded row instead of two stations.
        .frame(maxHeight: .infinity, alignment: .center)
    }

    /// Swipe the two upper levels away, and back.
    ///
    /// Down hides, up shows, and the drag has to be more vertical than
    /// horizontal before it counts — the film selector directly below takes
    /// horizontal drags, and without the dominance test a swipe along it closed
    /// the levels on its way past. Turned, "down" is still down to the hand,
    /// because the gesture reads the raw translation and the deck has not
    /// rotated.
    private var levelSwipe: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { drag in
                let showing = app.proMode && dialsAwake
                guard let show = LevelSwipe.decide(translation: drag.translation,
                                                   open: showing) else { return }
                Haptics.toggle()
                if show {
                    // Pulling the dials up is asking for pro controls, so the
                    // button lights with them.
                    if !app.proMode {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                            app.proMode = true
                        }
                    }
                    wakeDials()
                } else {
                    // Away, not off. PRO answers to its own button and nothing
                    // else — swiping the dials aside is the same act as letting
                    // them time out, and neither should silently drop the camera
                    // out of manual.
                    dialIdle?.cancel()
                    withAnimation(.easeOut(duration: 0.35)) { dialsAwake = false }
                    pillOpen = false
                }
            }
    }

    /// Shows the levels and restarts the clock that takes them away.
    ///
    /// Three seconds, and gone rather than dimmed. Dimmed still sits over the
    /// picture, and the whole point of the clock is to give the frame back.
    /// PRO stays on through it — the dials are away, not off, and a touch
    /// anywhere on the deck brings them straight back.
    private func wakeDials() {
        if !dialsAwake {
            withAnimation(.easeOut(duration: 0.2)) { dialsAwake = true }
        }
        dialIdle?.cancel()
        guard app.proMode else { return }
        dialIdle = Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.35)) { dialsAwake = false }
        }
    }

    /// PRO, sized to sit beside RESET rather than in the shutter row. Same
    /// action and same lit state as the shared button — only the shape differs,
    /// because here it is one of a pair of switches rather than one of a row of
    /// destinations.
    private var pillProChip: some View {
        Button {
            Haptics.toggle()
            withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                app.proMode.toggle()
            }
        } label: {
            Text("PRO")
                .font(.mono(8, .semibold))
                .kerning(1.4)
                .foregroundStyle(app.proMode ? Ink.base : Tone.secondary)
                .rotationEffect(orientation.angle)
                .frame(width: 74, height: PillMetrics.resetHeight)
                .background {
                    Capsule().fill(app.proMode
                                   ? AnyShapeStyle(Accent.amber)
                                   : AnyShapeStyle(Ink.raised.opacity(0.82)))
                        .overlay(Capsule().strokeBorder(
                            app.proMode ? .clear : Tone.hairline))
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Pro controls")
        .accessibilityAddTraits(app.proMode ? [.isButton, .isSelected] : .isButton)
    }

    /// Hands every dial back to the camera. Only offered with PRO, because off
    /// PRO there is nothing set to hand back — and dimmed when the camera is
    /// already deciding everything, so the control says whether it would do
    /// anything before it is pressed.
    private var resetChip: some View {
        let idle = app.isFullyAutomatic
        return Button {
            Haptics.toggle()
            withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) {
                app.resetControls()
            }
        } label: {
            Text("RESET")
                .font(.mono(8, .semibold))
                .kerning(1.4)
                .foregroundStyle(idle ? Tone.tertiary : Accent.amber)
                .rotationEffect(orientation.angle)
                .frame(width: 74, height: PillMetrics.resetHeight)
                .background {
                    Capsule().fill(Ink.raised.opacity(0.82))
                        .overlay(Capsule().strokeBorder(
                            idle ? Tone.hairline : Accent.amber.opacity(0.5)))
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(idle)
        .accessibilityLabel("Reset manual controls")
    }

    /// Reset row plus bar plus pill plus the air around them, with room for all
    /// three to leave with PRO without the pill moving.
    private static let pillBand: CGFloat =
        PillMetrics.barHeight + 10 + PillMetrics.railHeight + 20


    private var turned: Bool { orientation.edge != .bottom }

    /// Gallery · PRO · release · RESET · lens.
    ///
    /// PRO and RESET flank the release rather than sitting up with the bar.
    /// They are the two switches you reach for without looking away from the
    /// frame, and next to the shutter is where the hand already is — which also
    /// leaves the two upper levels free to be swiped away entirely.
    ///
    /// Round and 46pt so all five fit the screen's width: the pill-shaped pair
    /// needed 74 each, and five stations at that size came to more than the row
    /// has.
    private var pillShutterRow: some View {
        ZStack {
            ShutterButton { fire() }

            // Fixed offsets either side of the release rather than Spacers.
            // Spacers balance the pair against whatever else is on the row, and
            // the lens barrel is a different width from the gallery — so the
            // pair sat off-centre and PRO landed on the release.
            roundSwitch("PRO", lit: app.proMode, dimmed: false) {
                Haptics.toggle()
                withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                    app.proMode.toggle()
                }
            }
            .offset(x: -Self.switchOffset)

            roundSwitch("RST", lit: false, dimmed: !app.proMode || app.isFullyAutomatic) {
                Haptics.toggle()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) {
                    app.resetControls()
                }
            }
            .offset(x: Self.switchOffset)

            LensBarrel(
                camera: app.cameraManager,
                selected: app.lensID,
                onSelect: { app.selectLens($0) },
                engravingRotation: orientation.angle,
                compact: true
            )
            .offset(x: Self.switchOffset + 54)

            HStack {
                Button { app.go(.library) } label: {
                    LibraryThumbnail(gallery: app.gallery)
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
            }
            .padding(.leading, 10)
        }
    }

    /// Clear of the release's 105pt, with 6pt of air.
    private static let switchOffset: CGFloat = 80

    private func roundSwitch(_ label: String, lit: Bool, dimmed: Bool,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.mono(8, .semibold))
                .kerning(0.8)
                .foregroundStyle(lit ? Ink.base : (dimmed ? Tone.tertiary : Tone.primary))
                .rotationEffect(orientation.angle)
                .frame(width: 46, height: 46)
                .background {
                    Circle().fill(lit
                                  ? AnyShapeStyle(Accent.amber)
                                  : AnyShapeStyle(Ink.raised.opacity(0.82)))
                        .overlay(Circle().strokeBorder(lit ? .clear : Tone.hairline))
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(dimmed)
        .accessibilityLabel(label == "PRO" ? "Pro controls" : "Reset manual controls")
    }

    /// Stations keep their size in every orientation. Shrinking them turned was
    /// tried and rejected: a control that changes size when the body moves is a
    /// different control, and the reach it bought was not worth relearning the
    /// deck every time the phone turned. Reach is handled by letting the two
    /// upper levels get out of the way instead.
    /// The deck is the screen's width in both orientations, full stop.
    ///
    /// It has been narrowed twice now — once for thumb reach, once to make room
    /// beside the instruments — and both were wrong for the same reason. A bar
    /// that is one length upright and another turned is two controls to learn,
    /// and the thumb has to find the ends again every time the body moves. The
    /// instruments give way instead.
    private static func deckWidth(in size: CGSize, turned: Bool) -> CGFloat {
        size.width
    }

    /// Centred, in both orientations, for the same reason the width is fixed.
    private func thumbX(in size: CGSize) -> CGFloat { size.width / 2 }

    /// Focus is left off: it has its own peaking and its own tap-to-focus, and
    /// a sixth segment takes the bar under the 44pt floor at phone widths.
    private static let pillKeys: [ActiveDial.Key] = [.shutter, .iso, .aperture, .white, .exposure]

    /// The fifth style: an edge meter and a strip, with the switches from the
    /// plate kept at the top. Everything the deck draws is stacked upward from
    /// the bottom of the screen, so no station can land on another.
    private var stripChrome: some View {
        GeometryReader { geo in
            let turned = orientation.edge != .bottom
            ZStack {
                // The top chrome is built upright and turned as one piece, then
                // stationed on the edge that is physically the sky. Rotating
                // its children instead left every plate lying flat with its
                // lettering stood on end — the readout's capsule and the PRO
                // plate both, which is what threw the controls out of place.
                topChrome
                    .fixedSize()
                    // Bigger when the body is turned. Landscape gives the block
                    // the screen's long side to sit along, and at portrait size
                    // it reads as a thin ribbon lost against the picture.
                    .scaleEffect(turned ? 1.22 : 1, anchor: .center)
                    .rotationEffect(orientation.angle)
                    .position(topChromeCentre(in: geo.size))

                StripDeck(
                    setting: $stripSetting,
                    rotation: orientation.angle,
                    edge: orientation.edge,
                    onSettings: { app.go(.settings) },
                    onCycleGrid: cycleGrid,
                    onCycleAspect: cycleAspect,
                    aspect: aspect,
                    onFilmSim: { app.go(.filmSim) },
                    onLibrary: { app.go(.library) },
                    onFire: fire
                )
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(.spring(response: 0.32, dampingFraction: 0.84), value: turned)
        }
    }

    /// Readout above, switches below — the order they are read in.
    private var topChrome: some View {
        VStack(spacing: 8) {
            FrameReadout(aspect: aspect, format: captureFormat)

            // Which setting the barrel drives. A row of words belongs on a
            // line, not squeezed into the strip the barrel needs.
            SettingSelector(setting: $stripSetting)

            if stripMenuOpen {
                HStack(spacing: 8) {
                    if app.cameraManager.supportsPortrait {
                        switchButton(systemImage: "person.and.background.dotted",
                                     on: app.portrait, label: "Portrait") { app.togglePortrait() }
                    }
                    switchButton(systemImage: "grid", on: false, label: "Grid", action: cycleGrid)
                    switchButton(text: aspect, on: false, label: "Aspect ratio", action: cycleAspect)
                    switchButton(systemImage: "camera.filters", on: app.focusPeaking,
                                 label: "Focus peaking") { app.focusPeaking.toggle() }
                    switchButton(systemImage: "gearshape", on: false, label: "Settings") {
                        app.go(.settings)
                    }
                }
                .transition(.opacity.combined(with: .offset(y: -18)))
            }
        }
        // Swipe them away in the direction they would physically go: up when
        // the phone is upright, toward the sky when it is turned — which the
        // hand reads as left. The reverse brings them back.
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 22)
                .onEnded { drag in
                    guard abs(drag.translation.height) > 30 else { return }
                    guard abs(drag.translation.height) > abs(drag.translation.width) else { return }
                    let hide = drag.translation.height < 0
                    guard hide == stripMenuOpen else { return }
                    Haptics.toggle()
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                        stripMenuOpen = !hide
                    }
                }
        )
    }

    /// Where the top chrome sits: the sky edge, whichever way the body is held.
    /// Turned, it is a tall narrow block against one side rather than a wide
    /// one across the top, so it needs the side's centre, not the top's.
    private func topChromeCentre(in size: CGSize) -> CGPoint {
        switch orientation.edge {
        case .bottom:
            return CGPoint(x: size.width / 2, y: 96)
        // Turned, the block is tall and narrow and stands against whichever
        // edge is physically the sky, centred along it — which is the top of
        // the picture as the hand sees it. The barrel is at the far end of the
        // screen now, so nothing is in the way of using the whole side.
        case .leading:
            // Ground at the screen's leading edge, so the sky is trailing.
            return CGPoint(x: size.width - 104, y: size.height / 2)
        case .trailing:
            return CGPoint(x: 104, y: size.height / 2)
        }
    }

    /// The plate's switch, borrowed. Square so a rotated glyph never outgrows
    /// its button, and sized from the body like everything else.
    private func switchButton(
        systemImage: String? = nil, text: String? = nil,
        on: Bool, label: String, action: @escaping () -> Void
    ) -> some View {
        GeometryReader { geo in
            let side = PlateMetrics.switchSide(forWidth: geo.size.width * 5)
            Button {
                Haptics.toggle()
                action()
            } label: {
                Group {
                    if let systemImage {
                        Image(systemName: systemImage).font(.system(size: 17, weight: .medium))
                    } else if let text {
                        Text(text).font(.mono(10, .semibold)).fixedSize()
                    }
                }
                .foregroundStyle(on ? Ink.base : Color(hex: 0xA09A8D))
                .frame(width: side, height: side)
                .background {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(on ? Accent.amber : Color.black.opacity(0.34))
                        .overlay {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(on ? .clear : Color.white.opacity(0.09), lineWidth: 1)
                        }
                        .padding(3)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
        }
        .frame(width: 52, height: 52)
    }

    /// 11 · The selected stock rests as a tactile label below the shutter. The
    /// two-tier selector stays hidden until the label is tapped, so it never
    /// competes with the live photograph.
    private var filmLabelDeck: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .topLeading) {
                deckShade
                    .frame(height: 190)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .opacity(orientation.edge == .bottom ? 1 : 0)

                if app.proMode {
                    band(BarrelCluster().frame(maxHeight: .infinity, alignment: .bottom),
                         thickness: Self.clusterBand,
                         centre: clusterCentre(in: size), length: size.width)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
                }

                band(
                    FilmLabelSelector(onOpenDetail: { app.go(.filmSim) }),
                    thickness: Self.filmBand,
                    centre: filmCentre(in: size),
                    length: size.width
                )

                shutterRow
                    .frame(width: size.width, height: Self.shutterBand)
                    .position(
                        x: size.width / 2,
                        y: size.height - Self.bandInset - Self.filmBand - Self.shutterBand / 2
                    )
            }
        }
    }

    /// 04 · A leatherette drawer under the shutter row, stowed to its pleats.
    private var bellowsDeck: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)

            shutterRow
                .frame(height: Self.shutterBand)
                .padding(.bottom, 10)

            BellowsDrawer(rotation: orientation.angle, open: $bellowsOpen)
        }
        .background(alignment: .bottom) {
            deckShade.frame(height: 240)
        }
    }

    /// 10 · One crown on the right edge. Nothing else is added to the frame,
    /// which is the entire argument for it.
    private var crownDeck: some View {
        VStack(spacing: 0) {
            CrownControl(rotation: orientation.angle)
                .frame(maxHeight: .infinity, alignment: .center)

            shutterRow
                .frame(height: Self.shutterBand)
                .padding(.bottom, 18)
        }
        .background(alignment: .bottom) {
            deckShade.frame(height: 190)
        }
    }

    private var classicDeck: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .topLeading) {
                deckShade
                    .frame(height: 190)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .opacity(orientation.edge == .bottom ? 1 : 0)

                if app.proMode {
                    band(BarrelCluster().frame(maxHeight: .infinity, alignment: .bottom),
                         thickness: Self.clusterBand,
                         centre: clusterCentre(in: size), length: size.width)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
                }

                band(filmSelector, thickness: Self.filmBand,
                     centre: filmCentre(in: size), length: size.width)

                // Fixed. A shutter you have to hunt for is worse than one held at
                // an odd angle, so it keeps its place whichever way the body turns.
                shutterRow
                    .frame(width: size.width, height: Self.shutterBand)
                    .position(
                        x: size.width / 2,
                        y: size.height - Self.bandInset - Self.filmBand - Self.shutterBand / 2
                    )
            }
        }
    }

    /// Laid out along the screen's width in every orientation, then turned about
    /// its own centre. Keeping the frame constant is what makes the move
    /// animatable — a block that also resized would snap however it was eased.
    private func band<C: View>(
        _ content: C, thickness: CGFloat, centre: CGPoint, length: CGFloat
    ) -> some View {
        content
            .frame(width: length, height: thickness)
            .background {
                deckShade.opacity(orientation.edge == .bottom ? 0 : 1)
            }
            .rotationEffect(orientation.angle)
            .position(centre)
    }

    private func filmCentre(in size: CGSize) -> CGPoint {
        switch orientation.edge {
        case .bottom:
            return CGPoint(x: size.width / 2, y: size.height - Self.bandInset - Self.filmBand / 2)
        case .leading:
            return CGPoint(x: Self.bandInset + Self.filmBand / 2, y: size.height / 2)
        case .trailing:
            return CGPoint(x: size.width - Self.bandInset - Self.filmBand / 2, y: size.height / 2)
        }
    }

    private func clusterCentre(in size: CGSize) -> CGPoint {
        switch orientation.edge {
        case .bottom:
            // Above the release, with the film barrel below it — the portrait
            // arrangement, unchanged.
            return CGPoint(
                x: size.width / 2,
                y: size.height - Self.bandInset - Self.filmBand
                    - Self.shutterBand - Self.clusterBand / 2
            )
        case .leading:
            return CGPoint(x: Self.bandInset + Self.filmBand + Self.clusterBand / 2,
                           y: size.height / 2)
        case .trailing:
            return CGPoint(x: size.width - Self.bandInset - Self.filmBand - Self.clusterBand / 2,
                           y: size.height / 2)
        }
    }

    private var filmSelector: some View {
        FilmTwoTier(onOpenDetail: { app.go(.filmSim) }, rotation: orientation.angle)
    }

    /// The release is centred in its own layer so nothing beside it can shift it.
    /// A shutter that moves when a lens is added is a shutter you have to look for.
    private var shutterRow: some View {
        ZStack {
            ShutterButton { fire() }

            HStack(spacing: 9) {
                Button { app.go(.library) } label: {
                    LibraryThumbnail(gallery: app.gallery)
                }
                .buttonStyle(.plain)

                proButton

                Spacer(minLength: 0)

                LensBarrel(
                    camera: app.cameraManager,
                    selected: app.lensID,
                    onSelect: { app.selectLens($0) },
                    // The focal lengths were the one set of engravings still
                    // lying on their side when the body was turned.
                    engravingRotation: orientation.angle
                )
            }
            .padding(.horizontal, 18)
        }
    }

    private var proButton: some View {
        Button {
            Haptics.toggle()
            withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                app.proMode.toggle()
            }
        } label: {
            Text("PRO")
                .font(.mono(14, .bold))
                .kerning(0.9)
                .foregroundStyle(app.proMode ? Ink.base : Tone.secondary)
                .rotationEffect(orientation.angle)
                .frame(width: 68, height: 46)
                .background {
                    if app.proMode {
                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Accent.amber)
                    } else {
                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.ultraThinMaterial)
                            .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black.opacity(0.2)) }
                            .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Tone.hairline, lineWidth: 0.5) }
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Pro controls")
    }

    private var deckShade: some View {
        LinearGradient(
            colors: [.clear, Color.black.opacity(0.72)],
            startPoint: .top, endPoint: .bottom
        )
        .allowsHitTesting(false)
    }

    /// A heavy thump when a frame is taken, a warning when there was nothing to
    /// take. The two must not feel the same.
    private func fire() {
        if app.capture(rotationDegrees: orientation.angle.degrees) {
            Haptics.shutter()
        } else {
            Haptics.blocked()
        }
    }

    /// Normalised sensor coordinates. The preview is rotated 90° into portrait,
    /// so the screen's x is the sensor's y — swapping them here is what makes the
    /// reticle land where the thumb did.
    private func meter(at point: CGPoint) {
        guard let size = lastPreviewSize, size.width > 1, size.height > 1 else { return }
        let normalised = CGPoint(
            x: min(max(point.y / size.height, 0), 1),
            y: min(max(1 - point.x / size.width, 0), 1)
        )
        Haptics.tap()
        app.pointOfInterest = normalised
        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
            reticle = point
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.4))
            withAnimation(.easeOut(duration: 0.3)) { reticle = nil }
        }
    }

    /// Grid has no face of its own on the classic chrome — it lives in
    /// Settings. The plate's utility row gives it one, so it needs a cycler.
    private func cycleGrid() {
        Haptics.detent()
        let options = Pref.gridOptions
        let next = (options.firstIndex(of: gridStyle).map { $0 + 1 } ?? 0) % options.count
        withAnimation(.snappy(duration: 0.2)) { gridStyle = options[next] }
    }

    private func cycleAspect() {
        Haptics.detent()
        let options = Pref.aspectOptions
        let next = (options.firstIndex(of: aspect).map { $0 + 1 } ?? 0) % options.count
        withAnimation(.snappy(duration: 0.2)) { aspect = options[next] }
    }

    /// One capsule instead of three floating pills, and each segment opens the
    /// control it displays — the value you can see is the value you can change.
    private var hud: some View {
        HStack(spacing: 0) {
            hudSegment(app.shutterLabel, focus: "shutter")
            hudDivider
            hudSegment(app.isoLabel, focus: "iso")
            hudDivider
            hudSegment(app.kelvinLabel, focus: "wb")
        }
        .glass(radius: 10)
    }

    private func hudSegment(_ text: String, focus: String) -> some View {
        Button {
            Haptics.tap()
            app.proFocus = focus
            app.proSheetOpen = true
        } label: {
            Text(text)
                .font(.mono(12, .medium))
                .foregroundStyle(Tone.primary)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var hudDivider: some View {
        Rectangle().fill(Tone.hairline).frame(width: 0.5, height: 14)
    }

    /// 50pt. These are reached for while the other hand holds the phone and the
    /// eye is on the picture, which is the worst case for a small target — well
    /// past the 44 Apple asks for, because a miss here costs the shot. The strip
    /// behind them carries the glass, so each button only needs its own tint.
    private func optionLabel<C: View>(@ViewBuilder content: () -> C) -> some View {
        content()
            .frame(width: 50, height: 50)
            .background {
                Circle().fill(Color.white.opacity(0.07))
            }
            .contentShape(Circle())
    }
}

// MARK: - RAW capture progress

private struct RAWCaptureProgressOverlay: View {
    let design: String
    let progress: Double
    @State private var animated = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.28).ignoresSafeArea()

            VStack(spacing: 18) {
                animation
                    .frame(width: 174, height: 174)

                VStack(spacing: 6) {
                    Text(status)
                        .font(.mono(11, .bold))
                        .kerning(1.7)
                        .foregroundStyle(Tone.primary)
                    Text("ORIGINAL DNG · \(Int(progress * 100))%")
                        .font(.mono(9, .medium))
                        .kerning(1.1)
                        .foregroundStyle(Accent.amber)
                }

                Capsule()
                    .fill(Color.white.opacity(0.16))
                    .frame(width: 190, height: 3)
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(Accent.amber)
                            .frame(width: 190 * progress, height: 3)
                    }
            }
            .padding(.horizontal, 30)
            .padding(.vertical, 26)
            .glass(radius: 24)
        }
        .onAppear { animated = true }
    }

    @ViewBuilder
    private var animation: some View {
        switch design.prefix(2) {
        case "01": apertureBloom
        case "02": filmAdvance
        case "03": amberScanline
        case "05": darkroomBath
        case "07": sensorMosaic
        default: quietProgress
        }
    }

    private var status: String {
        switch design.prefix(2) {
        case "01": return "CAPTURING SENSOR RAW"
        case "02": return "ADVANCING ORIGINAL FRAME"
        case "03": return "READING SENSOR DATA"
        case "05": return "DEVELOPING ORIGINAL DNG"
        case "07": return "BUILDING RAW PREVIEW"
        default: return "SAVING ORIGINAL DNG"
        }
    }

    private var apertureBloom: some View {
        ZStack {
            Circle().stroke(Tone.hairline, lineWidth: 2)
            Circle().trim(from: 0, to: 0.78)
                .stroke(Accent.amber, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(animated ? 360 : 0))
                .animation(.linear(duration: 1.45).repeatForever(autoreverses: false), value: animated)
            ForEach(0..<6, id: \.self) { index in
                Capsule().fill(Accent.amber.opacity(0.7))
                    .frame(width: 22, height: 68)
                    .offset(y: -38)
                    .rotationEffect(.degrees(Double(index) * 60 + (animated ? 28 : 0)))
            }
            Circle().fill(Ink.base).frame(width: 52, height: 52)
        }
    }

    private var filmAdvance: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.64))
            HStack(spacing: 8) {
                ForEach(0..<5, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 5)
                        .fill(index == 2 ? Accent.amber.opacity(0.7) : Color.white.opacity(0.18))
                        .frame(width: 48, height: 88)
                }
            }
            .offset(x: animated ? -28 : 28)
            .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: animated)
            VStack {
                HStack(spacing: 16) { ForEach(0..<9, id: \.self) { _ in Rectangle().fill(Accent.amber).frame(width: 8, height: 9) } }
                Spacer()
                HStack(spacing: 16) { ForEach(0..<9, id: \.self) { _ in Rectangle().fill(Accent.amber).frame(width: 8, height: 9) } }
            }
            .padding(.vertical, 10)
        }
    }

    private var amberScanline: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.09))
            CompositionGrid(style: "Rule of Thirds").clipShape(RoundedRectangle(cornerRadius: 14))
            Rectangle().fill(Accent.amber)
                .frame(height: 3)
                .shadow(color: Accent.amber, radius: 12)
                .offset(y: animated ? 68 : -68)
                .animation(.easeInOut(duration: 1.05).repeatForever(autoreverses: true), value: animated)
        }
    }

    private var darkroomBath: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16)
                .fill(RadialGradient(colors: [Color.red.opacity(0.55), Ink.base], center: .center, startRadius: 2, endRadius: 115))
            RoundedRectangle(cornerRadius: 12)
                .stroke(Accent.amber.opacity(animated ? 0.8 : 0.25), lineWidth: 2)
                .padding(22)
                .scaleEffect(animated ? 0.94 : 0.76)
                .opacity(animated ? 1 : 0.35)
                .animation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true), value: animated)
        }
    }

    private var sensorMosaic: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 8)
        return LazyVGrid(columns: columns, spacing: 2) {
            ForEach(0..<64, id: \.self) { index in
                Rectangle()
                    .fill([Color.red.opacity(0.68), Color.green.opacity(0.7), Color.blue.opacity(0.72), Accent.amber.opacity(0.75)][index % 4])
                    .aspectRatio(1, contentMode: .fit)
                    .opacity(animated ? 1 : 0.22)
                    .animation(.easeOut(duration: 0.38).delay(Double(index % 8) * 0.035), value: animated)
            }
        }
        .padding(8)
        .background(Ink.base, in: RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Accent.amber.opacity(0.45), lineWidth: 1) }
    }

    private var quietProgress: some View {
        ZStack {
            Circle().stroke(Tone.hairline, lineWidth: 5)
            Circle().trim(from: 0, to: progress)
                .stroke(Accent.amber, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Circle().fill(Accent.amber.opacity(animated ? 0.95 : 0.38)).frame(width: 22, height: 22)
                .shadow(color: Accent.amber, radius: animated ? 14 : 3)
                .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: animated)
        }
    }
}

/// The most recent shot, so the corner button reflects the roll.
struct LibraryThumbnail: View {
    @ObservedObject var gallery: PhotoGallery

    var body: some View {
        Group {
            if let latest = gallery.photos.first {
                Image(uiImage: latest.image)
                    .resizable()
                    .scaledToFill()
            } else {
                StripePattern.thumbnail
            }
        }
        .frame(width: 42, height: 42)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .padding(5)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.07))
                .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Tone.hairline, lineWidth: 0.5) }
        }
    }
}

// MARK: - Manual controls sheet

struct ManualControlsSheet: View {
    @EnvironmentObject var app: AppState

    @AppStorage(Pref.captureFormat) private var captureFormat = "RAW + JPEG"
    @AppStorage(Pref.rawCaptureSource) private var rawCaptureSource = "Sensor RAW"
    @AppStorage(Pref.captureResolution) private var captureResolution = "Full"

    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    var body: some View {
        VStack(spacing: 0) {
            header

            LazyVGrid(columns: columns, spacing: 18) {
                RotaryDial(
                    label: "Shutter",
                    values: AppState.shutterLabels,
                    index: Binding(get: { app.shutterIndex }, set: { app.shutterIndex = $0 }),
                    hasAuto: true,
                    highlighted: app.proFocus == "shutter"
                )
                RotaryDial(
                    label: "ISO",
                    values: AppState.isoLabels,
                    index: Binding(get: { app.isoIndex }, set: { app.isoIndex = $0 }),
                    hasAuto: true,
                    highlighted: app.proFocus == "iso"
                )
                RotaryDial(
                    label: "White Balance",
                    values: AppState.whiteBalanceLabels,
                    index: Binding(get: { app.whiteBalanceIndex }, set: { app.whiteBalanceIndex = $0 }),
                    highlighted: app.proFocus == "wb"
                )
                RotaryDial(
                    label: "Exposure",
                    values: AppState.exposureLabels,
                    index: Binding(get: { app.exposureIndex }, set: { app.exposureIndex = $0 }),
                    neutralIndex: AppState.evDetents / 2
                )
            }
            .padding(.bottom, 20)

            ToggleRow(label: "Focus Peaking", isOn: $app.focusPeaking)

            ChipRow(
                label: "RAW Capture",
                options: Pref.captureFormatOptions,
                selection: $captureFormat,
                disabledOptions: app.usingFrontCamera ? ["RAW Only", "RAW + JPEG"] : []
            )
            if app.usingFrontCamera {
                Text("Selfie camera captures maximum-quality JPEG. Sensor RAW and Apple ProRAW require a rear camera.")
                    .font(.ui(11))
                    .foregroundStyle(Tone.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 2)
            } else if captureFormat != "JPEG Only" {
                ChipRow(label: "RAW Source", options: Pref.rawCaptureSourceOptions, selection: $rawCaptureSource)
                Text(rawCaptureSource == "Sensor RAW"
                     ? "Sensor RAW saves a standard Bayer DNG without the Apple ProRAW capture path."
                     : "Apple ProRAW uses Apple's computational RAW capture path.")
                    .font(.ui(11))
                    .foregroundStyle(Tone.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 2)
            }
            ChipRow(label: "Resolution", options: Pref.captureResolutionOptions, selection: $captureResolution)

            if captureFormat != "JPEG Only" && !supportsSelectedRAWSource {
                Text("This camera or lens cannot use \(rawCaptureSource). Select a RAW-capable camera or source; Latitude will not substitute HEIF.")
                    .font(.ui(11))
                    .foregroundStyle(Tone.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 2)
            }
        }
        // The highlight is a pointer, not a mode — it clears once the sheet has
        // done its job of showing you where the control lives.
        .onDisappear { app.proFocus = nil }
    }

    private var supportsSelectedRAWSource: Bool {
        !app.usingFrontCamera && (rawCaptureSource == "Apple ProRAW"
            ? app.cameraManager.supportsAppleProRAW
            : app.cameraManager.supportsSensorRAW)
    }

    private var header: some View {
        HStack(spacing: 14) {
            Text("Manual Controls")
                .font(.ui(15, .semibold))
                .foregroundStyle(Tone.primary)

            Spacer()

            // Reset is recoverable: the previous state goes on the undo stack, so
            // a mistaken tap costs one more tap rather than your whole setup.
            historyButton(systemName: "arrow.uturn.backward", enabled: app.canUndo) {
                app.undoControls()
            }
            historyButton(systemName: "arrow.uturn.forward", enabled: app.canRedo) {
                app.redoControls()
            }

            Button { app.resetControls() } label: {
                Text("Reset")
                    .font(.ui(12, .semibold))
                    .foregroundStyle(Tone.secondary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.07), in: Capsule())
            }
            .buttonStyle(.plain)

            Button { app.proSheetOpen = false } label: {
                Text("Done")
                    .font(.ui(13, .semibold))
                    .foregroundStyle(Accent.amber)
            }
            .buttonStyle(.plain)
        }
        .padding(.bottom, 18)
    }

    private func historyButton(
        systemName: String, enabled: Bool, action: @escaping () -> Void
    ) -> some View {
        Button {
            Haptics.toggle()
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(enabled ? Tone.primary : Tone.quaternary)
                .frame(width: 30, height: 30)
                .background(Color.white.opacity(enabled ? 0.07 : 0.03), in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}
