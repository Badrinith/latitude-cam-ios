import LatitudeKit
import SwiftUI

/// Where a finger on the shutter is: still resting while within the button grown by 24 pt, slid off beyond that.
enum LensTouch {
    enum Phase { case resting, slidOff }
    static let slack: CGFloat = 24
    static func phase(now: CGPoint, button: CGSize) -> Phase {
        CGRect(origin: .zero, size: button).insetBy(dx: -slack, dy: -slack).contains(now) ? .resting : .slidOff
    }
}

/// The shutter: rest to lock exposure and focus, lift to fire, slide off to let go without a photograph.
struct ShutterKey: View {
    let model: ControlsModel
    @GestureState private var isDown = false
    @State private var resting = false
    @State private var refused = 0
    @State private var showsRefusal = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var films: Bool { model.clips?.isOn == true }
    private var rolls: Bool { model.clips?.isRolling == true }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // Filming, the dish draws in to a square: press to stop.
                RoundedRectangle(cornerRadius: rolls ? 9 : geo.size.width / 2).fill(Film.button)
                    .padding(rolls ? geo.size.width * 0.27 : 0)
                    .overlay { if films, !rolls, !model.measuresWhite, model.countdown == nil { CameraMark(.video, size: 28).foregroundStyle(.white).upright().transition(.opacity) } }
                    .overlay { if model.measuresWhite { CameraMark(.greyCard, size: 32).foregroundStyle(.white).upright() } }
                    .overlay { if let n = model.countdown { Text("\(n)").font(Barrel.din(34)).foregroundStyle(.white).upright() } }
                    .scaleEffect(resting && !reduceMotion ? 0.88 : 1)
                    .brightness(resting ? -0.08 : 0)
                if model.isLocked { Circle().strokeBorder(.white, lineWidth: 2.5) }
                if showsRefusal { Circle().strokeBorder(.white.opacity(0.5), style: .init(lineWidth: 3, dash: [5, 5])) }
            }
            .animation(Motion.key, value: resting)
            .animation(Motion.of(Film.bead, reduceMotion), value: rolls)
            .animation(Motion.of(Motion.slide, reduceMotion), value: films)
            .contentShape(.circle)
            .gesture(DragGesture(minimumDistance: 0)
                .updating($isDown) { _, down, _ in down = true }
                .onChanged { _ in
                    guard !resting else { return }
                    if model.lensIsRefusing != nil { refused += 1 }
                    resting = true
                    model.lensRested()
                }
                .onEnded { g in
                    guard resting else { return }
                    resting = false
                    model.lensLifted(fired: LensTouch.phase(now: g.location, button: geo.size) == .resting)
                })
        }
        .onChange(of: isDown) { _, down in
            // The system took the touch (no onEnded): let go without a photograph, or the camera would stay locked.
            guard !down else { return }
            Task { @MainActor in if resting { resting = false; model.lensLifted(fired: false) } }
        }
        .onDisappear { if resting { resting = false; model.lensLifted(fired: false) } }
        .task(id: refused) {
            guard refused > 0 else { return }
            showsRefusal = true
            try? await Task.sleep(for: .seconds(0.6))
            showsRefusal = false
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.measuresWhite ? "Measure white" : model.countdown != nil ? "Stop the self-timer" : rolls ? "Stop filming" : films ? "Start filming" : "Take photograph")
        .accessibilityValue(model.lensIsRefusing ?? (model.countdown.map { "\($0) seconds left" } ?? ""))
        .accessibilityHint(model.measuresWhite ? "Reads a grey card held in the centre of the picture." : "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.lensRested(); model.lensLifted(fired: true) }
    }
}

/// The shutter button as the tour draws it: a red dish in the ring the roll is counted on.
struct ShutterDish: View {
    var body: some View { ZStack { Circle().strokeBorder(.white.opacity(0.35), style: .init(lineWidth: 3, dash: [1.5, 5])); Circle().fill(Film.button).padding(7) } }
}

/// The roll round the button: a mark for each of its 36 frames, red as they are taken, turning on by one with the film.
struct RollRing: View {
    let taken: Int, wind: CGFloat, scale: CGFloat
    @Environment(\.accessibilityDifferentiateWithoutColor) private var noColour
    var body: some View {
        Canvas { c, size in
            let done = taken == 0 ? 0 : (taken - 1) % 36 + 1, mid = size.width / 2
            c.translateBy(x: mid, y: mid)
            for i in 0..<36 {
                let a = CGFloat(i * 10 + 5) * .pi / 180 - .pi, on = i < done, out = (on ? 55 : 52) * scale + (on && noColour ? 3 : 0)
                c.stroke(Path { $0.move(to: CGPoint(x: 47 * scale * sin(a), y: -47 * scale * cos(a))); $0.addLine(to: CGPoint(x: out * sin(a), y: -out * cos(a))) },
                         with: .color(on ? Film.red : .white.opacity(0.31)), lineWidth: on ? 2.2 : 1.5)
            }
        }
        .frame(width: 118 * scale, height: 118 * scale)
        .rotationEffect(.degrees(-10 * min(max(wind, 0), 1)))
        .allowsHitTesting(false)
        .accessibilityHidden(true)      // the film's edge says the frame; this would lie over the button
    }
}

/// The lenses, engraved round the button like the ring of a lens, with a bead of red glass on the zoom in use. A tap takes a lens, a slide
/// anything between two. The flower at the near end is Macro.
struct LensRing: View {
    let deck: FilmDeck, radius: CGFloat
    static let step = 30.0
    @GestureState private var isDown = false
    @State private var start: Double?

    var body: some View {
        let lenses = deck.backs, zooms = lenses.map(\.zoom), first = deck.hasMacro ? 1 : 0, count = lenses.count + first
        let at = deck.isMacro ? 0 : FilmDeck.position(deck.zoom, among: zooms) + Double(first)
        Engraving(deck: deck, lenses: lenses, first: first, radius: radius, goal: at, at: at)
        .frame(width: 2 * radius + 48, height: 2 * radius + 48)
        .contentShape(Arc(radius: radius, width: 48))
        .gesture(DragGesture(minimumDistance: 0)
            .updating($isDown) { _, down, _ in down = true }
            .onChanged { g in
                guard abs(g.translation.width) >= 6 || deck.isZooming else { return }
                if start == nil { start = max(0, at - Double(first)); deck.isZooming = true; if deck.open != nil { deck.fold() } }
                deck.zoom(to: FilmDeck.zoom(at: start! + Double(g.translation.width / 46), among: zooms), settled: false)
            }
            .onEnded { g in
                if deck.isZooming { return settle() }
                let mid = radius + 24, a = atan2(g.location.x - mid, mid - g.location.y) * 180 / .pi
                let j = Int((a / Self.step + Double(count - 1) / 2).rounded())
                if first == 1, j <= 0 { deck.toggleMacro() } else if lenses.indices.contains(min(max(j - first, 0), lenses.count - 1)) { deck.choose(lenses[min(max(j - first, 0), lenses.count - 1)]) }
            })
        .onChange(of: isDown) { _, down in if !down { Task { if deck.isZooming { settle() } } } }
    }
    private func settle() { start = nil; deck.isZooming = false; deck.zoom(to: deck.zoom, settled: true) }

    static func angle(_ i: Double, of count: Int) -> Double { (i - Double(count - 1) / 2) * step }

    /// The marks and the bead, drawn for each place the bead passes: a mark shrinks away before it and comes back behind it, the zoom counts
    /// through, and the bead draws out along the ring between two lenses.
    private struct Engraving: View, Animatable {
        let deck: FilmDeck, lenses: [Lens], first: Int, radius: CGFloat
        let goal: Double        // where the bead is going, for the zoom to stop at however the bead settles
        var at: Double
        nonisolated var animatableData: Double { get { at } set { at = newValue } }

        var body: some View {
            let count = lenses.count + first
            ZStack {
                if first == 1 {
                    mark(0, of: count) { CameraMark(.flower, size: 21) }
                        .accessibilityElement().accessibilityLabel("Macro").accessibilityAddTraits(deck.isMacro ? [.isButton, .isSelected] : .isButton).accessibilityAction { deck.toggleMacro() }
                }
                ForEach(Array(lenses.enumerated()), id: \.element.id) { i, l in
                    mark(i + first, of: count) { Text(FilmDeck.written(l.zoom)).font(Barrel.din(16)).fixedSize() }
                        .accessibilityElement().accessibilityLabel(l.spoken)
                        .accessibilityAddTraits(!deck.isMacro && l.zoom == deck.zoom ? [.isButton, .isSelected] : .isButton).accessibilityAction { deck.choose(l) }
                }
                bead.modifier(On(angle: LensRing.angle(at, of: count), radius: radius)).accessibilityHidden(true)
            }
        }

        private func mark(_ i: Int, of count: Int, @ViewBuilder _ what: () -> some View) -> some View {
            let clear = min(max((abs(at - Double(i)) - 0.7) / 0.3, 0), 1)       // 0 under the bead, 1 a whole step from it
            return what().foregroundStyle(.white.opacity(0.7)).upright().frame(width: 44, height: 44).scaleEffect(0.6 + 0.4 * clear).opacity(clear)
                .modifier(On(angle: LensRing.angle(Double(i), of: count), radius: radius))
        }

        private var bead: some View {
            let drawn = abs(sin(at * .pi)), flower = first == 1 && at < 0.5
            return ZStack {
                Color.clear.glassEffect(.regular.tint(Film.red.opacity(0.85)).interactive(), in: Drop(drawn: drawn, angle: LensRing.angle(at, of: lenses.count + first)))
                if flower { CameraMark(.flower, size: 21).foregroundStyle(.white).upright() }
                else { Text(FilmDeck.written(abs(at - goal) < 0.15 ? deck.zoom : FilmDeck.zoom(at: at - Double(first), among: lenses.map(\.zoom)))).font(Barrel.din(16)).monospacedDigit().foregroundStyle(.white).fixedSize().upright() }
            }
            .frame(width: 42, height: 42)
        }
    }

    /// The bead: round on a lens, drawn out along the ring between two. The angle is the shape's own, as glass that is turned swells.
    private struct Drop: Shape {
        let drawn: Double, angle: Double
        func path(in r: CGRect) -> Path {
            let size = CGSize(width: r.width + 9 * drawn, height: r.height - 4 * drawn)
            return Path(roundedRect: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height), cornerRadius: size.height / 2)
                .applying(CGAffineTransform(translationX: r.midX, y: r.midY).rotated(by: angle * .pi / 180))
        }
    }
    /// Stands on the ring at an angle and travels along it, never across.
    private struct On: ViewModifier, Animatable {
        var angle: Double
        let radius: CGFloat
        nonisolated var animatableData: Double { get { angle } set { angle = newValue } }
        func body(content: Content) -> some View {
            content.offset(x: radius * sin(angle * .pi / 180), y: -radius * cos(angle * .pi / 180))
        }
    }
    private struct Arc: Shape {
        let radius: CGFloat, width: CGFloat
        func path(in r: CGRect) -> Path {
            Path { $0.addArc(center: CGPoint(x: r.midX, y: r.midY), radius: radius, startAngle: .degrees(-187), endAngle: .degrees(7), clockwise: false) }.strokedPath(.init(lineWidth: width))
        }
    }
}

/// A round key of glass; lit it is red.
struct GlassKey<Label: View>: View {
    let name: String
    var lit = false
    let action: () -> Void
    @ViewBuilder let label: Label
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        Button(action: action) {
            label.foregroundStyle(.white).upright().frame(width: 44, height: 44).contentShape(.circle)
                .overlay { if contrast == .increased { Circle().strokeBorder(.white, lineWidth: 2) } }
        }
        .buttonStyle(.plain)
        .glassEffect(lit ? .regular.tint(Film.red.opacity(0.85)).interactive() : .regular.interactive(), in: .circle)
        .accessibilityLabel(name).accessibilityShowsLargeContentViewer { Text(name) }
    }
}

/// Selfies kept as the viewfinder shows them (red), or as others see you. The same switch as in Settings.
struct MirrorKey: View {
    let deck: FilmDeck
    @AppStorage("latitude2.mirrorSelfies", store: Preferences.defaults) private var mirrors = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        GlassKey(name: "Mirror selfies", lit: mirrors, action: { deck.feel(mirrors ? .tick : .fullStop); withAnimation(Motion.of(Film.bead, reduceMotion)) { mirrors.toggle() } }) {
            CameraMark(.flip).rotation3DEffect(.degrees(mirrors ? 180 : 0), axis: (0, 1, 0))
        }
        .accessibilityValue(mirrors ? "on" : "off").accessibilityHint("On keeps selfies as you see them here. Off keeps them as others see you.")
    }
}

/// Photographs or video: a bead of red glass between the two cameras. A tap sends it across, a slide takes it there.
struct ModeSwitch: View {
    let deck: FilmDeck
    var lies = false
    @State private var held: CGFloat?
    @GestureState private var touching = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    /// The side a finger leaves the bead on: across at a tap, else the nearer to where the slide was going.
    static func lands(from at: CGFloat, moved: CGFloat, heading: CGFloat, travel: CGFloat) -> Bool {
        abs(moved) < 6 && abs(heading) < 12 ? at < 0.5 : at + heading / travel > 0.5
    }

    var body: some View {
        GeometryReader { g in
            let long = lies ? g.size.width : g.size.height, travel = long - 44, rest: CGFloat = deck.films ? 1 : 0
            let at = min(max(held ?? rest, 0), 1), inset = lies ? g.size.width / 4 - 22 : 0       // lying, each camera in the middle of its half
            let place = { (p: CGFloat) -> CGSize in let d = inset + p * (travel - 2 * inset); return CGSize(width: lies ? d : 0, height: lies ? 0 : d) }
            ZStack(alignment: .topLeading) {
                Circle().fill(.clear).frame(width: 40, height: 40).glassEffect(.regular.tint(Film.red.opacity(0.85)), in: .circle).padding(2).offset(place(at))
                ForEach([Mark.camera, .video], id: \.self) { m in
                    CameraMark(m, size: 21).foregroundStyle(.white.opacity(0.62 + 0.38 * (m == .video ? at : 1 - at))).upright().frame(width: 44, height: 44).offset(place(m == .video ? 1 : 0))
                }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
            .contentShape(.capsule)
            .gesture(DragGesture(minimumDistance: 0)
                .updating($touching) { _, t, _ in t = true }
                .onChanged { v in let d = lies ? v.translation.width : v.translation.height; if abs(d) >= 6 { held = rest + d / travel } }
                .onEnded { v in
                    let to = Self.lands(from: rest, moved: lies ? v.translation.width : v.translation.height, heading: lies ? v.predictedEndTranslation.width : v.predictedEndTranslation.height, travel: travel)
                    if to != deck.films { deck.flip(.video) }
                    settle()
                })
        }
        .glassEffect(.regular, in: .capsule)
        .overlay { if contrast == .increased { Capsule().strokeBorder(.white, lineWidth: 2) } }
        .onChange(of: touching) { _, on in if !on { settle() } }         // a touch taken away
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Mode").accessibilityValue(deck.films ? "Video" : "Photo").accessibilityHint(deck.films ? "Changes to photo." : "Changes to video.")
        .accessibilityAddTraits(.isButton).accessibilityAction { deck.flip(.video) }
        .accessibilityShowsLargeContentViewer { Text(deck.films ? "Video" : "Photo") }
    }
    private func settle() { withAnimation(Motion.of(Film.bead, reduceMotion)) { held = nil } }
}

/// The button and what stands round it. Wound back, the lenses give way to Edit and Roll, and the button returns to the camera.
struct FilmButton: View {
    let deck: FilmDeck, layout: FilmLayout
    let taken: Int
    let bin: BinRun
    let edit: (ReelFrame) -> Void, remove: (ReelFrame) -> Void, openRoll: (ReelFrame?) -> Void, openSettings: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let wound = deck.isWound, s = layout.scale, controls = deck.controls
        let saving = (deck.capture?.developing ?? 0) > 0 || deck.clips?.isSaving == true
        ZStack(alignment: .topLeading) {
            // Filming, the ring counts the clip's minute.
            RollRing(taken: deck.films ? (deck.clips.map { $0.isRolling ? ($0.seconds % 60) * 36 / 60 + 1 : 0 } ?? 0) : taken, wind: max(deck.wind, deck.advance), scale: s).position(layout.shutter)
            if !wound, deck.lens?.front != true, deck.backs.count > 1 { LensRing(deck: deck, radius: layout.lensRadius).position(layout.shutter).transition(.opacity) }
            // The front camera has no lenses to choose from: its Mirror stands in their place. Clips are never kept mirrored.
            if !wound, !deck.films, deck.lens?.front == true { MirrorKey(deck: deck).position(layout.mirror).transition(reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity)) }
            ZStack {
                ShutterKey(model: controls).accessibilityHidden(wound)
                if wound {
                    Button { deck.settle(wind: 0) } label: { Circle().fill(Film.button).overlay { CameraMark(.camera, size: 26).foregroundStyle(.white).upright() } }
                        .buttonStyle(PressStyle(click: .keyClick)).accessibilityLabel("Back to the camera").transition(.opacity)
                }
            }
            .frame(width: 82 * s, height: 82 * s).position(layout.shutter)
            if !wound {
                GlassKey(name: "Auto", lit: !controls.isPro, action: deck.toggleAuto) { Text("A").font(Barrel.din(20)) }
                    .accessibilityValue(controls.isPro ? "off" : "on").accessibilityHint("Leaves everything to the camera. Again, your settings come back.")
                    .position(layout.place(.auto)).transition(.opacity)
                GlassKey(name: "All controls", lit: deck.lift > 0.5, action: { deck.feel(.keyClick); deck.layOut(deck.lift < 0.5) }) { CameraMark(.sheet) }
                    .position(layout.place(.all)).transition(.opacity)
                GlassKey(name: deck.lift > 0.5 ? "Settings" : "Switch camera", action: { deck.feel(.keyClick); if deck.lift > 0.5 { openSettings() } else { deck.turnAround() } }) {
                    ZStack { if deck.lift > 0.5 { CameraMark(.settings).transition(.opacity) } else { CameraMark(.flipCamera).transition(.opacity) } }
                }
                .opens("settings").position(layout.place(.flip)).transition(.opacity)
                // The films, straight from here; held, the favourites. A clip keeps its film.
                if !deck.rolls {
                    GlassKey(name: "Films", lit: deck.open == .film, action: deck.nameTapped) {
                        CameraMark(.film).background { RoundedRectangle(cornerRadius: 1.5).fill(Barrel.film(deck.seen.id)).frame(width: 8.2, height: 12).offset(x: -3.6, y: 1.6) }
                    }
                    .accessibilityValue(deck.seen.name).accessibilityHint(deck.open == .film ? "Closes the films." : "Opens the films. Hold for your favourites.")
                    .contextMenu { ForEach(deck.favouriteStocks) { s in Button(s.name) { deck.go(to: s) } } }
                    .position(layout.place(.films)).transition(reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
                }
                // Not while a clip is being filmed.
                if deck.clips != nil, !deck.rolls {
                    ModeSwitch(deck: deck, lies: layout.isColumn).place(layout.mode).transition(reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
                }
            } else {
                GlassKey(name: "Back", action: { deck.feel(.keyClick); deck.settle(wind: 0) }) { CameraMark(.back) }.accessibilityHint("Goes back to the camera.")
                    .position(layout.place(.back)).offset(y: deck.sunk(layout)).transition(.opacity)
                GlassKey(name: "Delete", action: { deck.feel(.keyClick); if let f = deck.shown { remove(f) } }) { BinFace(run: bin) }
                    .position(layout.place(.bin)).transition(.opacity)
                word("Edit") { if let f = deck.shown { edit(f) } }.opens("edit").position(layout.place(.edit)).transition(.opacity)
                word("Roll") { openRoll(deck.shown) }.position(layout.place(.roll)).transition(.opacity)
                GlassKey(name: "Info", lit: deck.tells, action: { deck.feel(.keyClick); deck.tells.toggle() }) { CameraMark(.caption) }
                    .accessibilityHint(deck.tells ? "Hides how the photo was taken." : "Shows how the photo was taken.")
                    .position(layout.place(.flip)).transition(.opacity)
            }
            Button { deck.feel(.keyClick); if deck.films || deck.frames.isEmpty { openRoll(nil) } else { deck.settle(wind: wound ? 0 : 1) } } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 10).fill(Film.base)
                    if let lastShot = deck.pocket { Image(decorative: lastShot, scale: 1).resizable().scaledToFill().frame(width: 38, height: 38).clipShape(.rect(cornerRadius: 7)).upright() }
                    else { CameraMark(.photo, size: CameraMark.cell).foregroundStyle(.white.opacity(0.7)).upright() }
                }
                .frame(width: 44, height: 44)
            }
            .buttonStyle(PressStyle())
            .overlay { SaveThread(saving: saving && deck.flights.isEmpty, kept: (deck.capture?.delivered ?? 0) + (deck.clips?.delivered ?? 0), isFlying: { !deck.flights.isEmpty }) }
            .modifier(Catch(landings: deck.landings, way: layout.turn == 0 ? CGVector(dx: 0, dy: 1) : CGVector(dx: layout.flips ? 1 : -1, dy: 0)))
            .accessibilityValue(saving ? "Saving" : "")
            .accessibilityLabel(wound ? "Back to the camera" : deck.films ? "Clips" : "Photos").accessibilityHint(deck.films ? "Opens your clips." : wound || deck.frames.isEmpty ? "" : "Winds the film back to the last photo.")
            .accessibilityAction(named: "Open the gallery") { openRoll(nil) }
            .opens("gallery")
            .contextMenu { Button(deck.films ? "All clips" : "All photos") { openRoll(nil) } }
            .position(layout.place(.last))
        }
        .animation(Motion.of(Motion.slide, reduceMotion), value: wound)
        .animation(Motion.of(Motion.key, reduceMotion), value: deck.lift > 0.5)
        .animation(Motion.of(Film.sheet, reduceMotion), value: deck.rolls)
    }

    private func word(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button { deck.feel(.keyClick); action() } label: {
            Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).fixedSize().upright().frame(width: 64, height: 44).contentShape(.capsule)
        }
        .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .capsule)
    }
}

/// A key drawn by its own label: it only sinks, with the click on the way down.
struct PressStyle: ButtonStyle {
    var click: ControlFeel?
    var onPress: () -> Void = {}
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.rect)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
            .brightness(configuration.isPressed ? -0.08 : 0)
            .animation(Motion.key, value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, down in if down { if let click { feel(click) }; onPress() } }
    }
}
