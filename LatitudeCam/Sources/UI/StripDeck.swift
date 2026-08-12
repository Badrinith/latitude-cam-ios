//
//  StripDeck.swift
//  LatitudeCam
//
//  The fifth control style: one knurled barrel, and a meter down the edge.
//
//  The first attempt at this was a line of small type that became a wheel when
//  tapped. On glass it was unreadable and felt like nothing — a row of labels,
//  not a control. This is the correction: a single machined barrel big enough
//  to find without looking, with a reading you can take at arm's length.
//
//  It is driven as one gesture, not several. Slide **across** it to move
//  between settings; slide **along** it to change the one you are on. Both at
//  once, without lifting — because a finger already on a control is the best
//  place to start the next adjustment from, and making someone lift, aim and
//  land again is how a camera app becomes a menu.
//
//  Two rules from the last pass still hold, and are still tested:
//  everything stacks upward from the bottom of the screen so no station can
//  land on another, and every size comes from the body rather than a constant.
//

import SwiftUI

// MARK: - Sizes, from the body

enum StripMetrics {

    /// Type first, then the barrel that holds it.
    ///
    /// The depth used to set the type size, which meant the only way to make a
    /// reading legible was to make the whole control bigger. Backwards: the
    /// reading has to be readable at a size that stays out of the way, and the
    /// barrel is however deep that requires. Both come from the body.
    static func readingSize(forWidth width: CGFloat) -> CGFloat {
        min(21, max(16, width * 0.044))
    }

    static func labelSize(forWidth width: CGFloat) -> CGFloat {
        min(10, max(8, width * 0.021))
    }

    /// The longest engraving the barrel ever has to carry, laid on its side.
    /// Monospace advance is about 0.6 of the point size, and "1/1000" is the
    /// longest reading on any ladder.
    private static func laidOverLength(forWidth width: CGFloat) -> CGFloat {
        CGFloat("1/1000".count) * readingSize(forWidth: width) * 0.6
    }

    /// The barrel's depth.
    ///
    /// Upright it is the type plus its air, and no more — a slim band across
    /// the body rather than a slab. Turned, it has to be deep enough for that
    /// same lettering rotated: a turned word needs its *width* in the frame's
    /// height, the rule that once clipped the plate's switches to "PORTI".
    static func barrelHeight(forWidth width: CGFloat, turned: Bool = false) -> CGFloat {
        let reading = readingSize(forWidth: width)
        // Slim. A ring is a rim, not a panel — the reference's is barely wider
        // than its own lettering, and the weight comes from the shading across
        // it rather than from its depth.
        // Type, plus the milled rim above it.
        let upright = (reading * 2.9).rounded()
        guard turned else { return upright }
        return max(upright, (laidOverLength(forWidth: width) + reading * 1.5).rounded())
    }

    /// Air between stations. One value, so the rhythm is even.
    static func gap(forWidth width: CGFloat) -> CGFloat {
        min(14, max(9, width * 0.028))
    }

    /// The release row.
    ///
    /// This style's own, not the plate's. The plate's row is sized around a
    /// 158pt film strip that this deck does not carry, and inheriting it pushed
    /// the arcs a third of the way up the screen — nowhere near the shutter
    /// they are supposed to sit against.
    static func releaseHeight(forWidth width: CGFloat) -> CGFloat {
        min(124, max(98, width * 0.25))
    }
    /// Where each station sits, measured up from the bottom of the screen.
    ///
    /// A running total. Radial geometry is gone: a ring and a rectangle share
    /// no grid, so every station placed against one was misaligned against the
    /// other. On one axis a station cannot be placed without accounting for
    /// everything beneath it, which is what makes overlap unrepresentable
    /// rather than repeatedly fixed.
    struct Stack {
        var releaseBottom: CGFloat
        var releaseTop: CGFloat
        var handleBottom: CGFloat
        var handleTop: CGFloat
        var barrelBottom: CGFloat
        var barrelTop: CGFloat
    }

    static let handleHeight: CGFloat = 50

    static func stack(forWidth width: CGFloat, safeBottom: CGFloat,
                      turned: Bool = false) -> Stack {
        // Turned, the barrel is deeper — a rotated word needs its width in the
        // frame's height — so the whole cluster climbs the screen unless the
        // gaps come in. Tight enough that it stays down by the hand, which is
        // the only place a control on a phone this size is any use.
        let gap = gap(forWidth: width) * (turned ? 0.3 : 1)
        // Always respect safe-area inset. On iPad and some devices, the home
        // indicator or safe area extends to the bottom even in landscape.
        let releaseBottom = max(safeBottom, gap)
        let releaseTop = releaseBottom + releaseHeight(forWidth: width)
        let handleBottom = releaseTop + gap * 0.5
        let handleTop = handleBottom + handleHeight
        let barrelBottom = handleTop + gap * 0.6
        let barrelTop = barrelBottom + barrelHeight(forWidth: width, turned: turned)
        return Stack(releaseBottom: releaseBottom, releaseTop: releaseTop,
                     handleBottom: handleBottom, handleTop: handleTop,
                     barrelBottom: barrelBottom, barrelTop: barrelTop)
    }

    /// How far the thumb moves to step one stop along the barrel.
    static func stopPitch(forWidth width: CGFloat) -> CGFloat {
        min(30, max(20, width * 0.058))
    }

    /// And to cross from one setting to the next. Deliberately much larger than
    /// the stop pitch: changing *what* you are setting is the rarer, more
    /// consequential move, and it must not happen by accident while turning.
    static func settingPitch(forWidth width: CGFloat) -> CGFloat {
        max(96, width * 0.28)
    }
}

// MARK: - The barrel

/// A straight milled barrel, edge to edge, above the release.
///
/// **Why straight.** The ring version was genuinely thumb-shaped, but a radial
/// scale and a rectangular frame share no grid, so every station placed against
/// one was misaligned against the other — and the space above the shutter was
/// claimed by three controls at once. A straight barrel has the same axis as
/// everything else on the screen, which is the whole reason the collisions stop.
///
/// **Built like the reference dial.** A milled rim along the top edge, a copper
/// hairline under it, then a smooth face carrying the engravings — grip and
/// scale as different surfaces. You hold the first and read the second.
struct MilledBarrel: View {
    var items: [String]
    var index: Int
    var rotation: Angle = .zero
    var width: CGFloat
    var height: CGFloat
    var live: Bool = true
    var onStep: (Int) -> Void

    @GestureState private var holding = false
    @GestureState private var drag: CGFloat = 0
    @State private var carried: CGFloat = 0

    /// The grip takes the top third; the rest is the reading surface.
    private var rimHeight: CGFloat { height * 0.34 }
    private var faceHeight: CGFloat { height - rimHeight }

    /// Spacing between engravings, from the type. Wide, as the reference is.
    private var pitch: CGFloat {
        min(190, max(118, StripMetrics.readingSize(forWidth: width) * 6.4))
    }

    var body: some View {
        ZStack(alignment: .top) {
            face
            rim
            ticks
            engravings
            indexMark
        }
        .frame(width: width, height: height)
        .clipped()
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.22)).frame(height: 1)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.black.opacity(0.7)).frame(height: 1)
        }
        .shadow(color: .black.opacity(0.55), radius: 11, y: 4)
        .scaleEffect(holding ? 1.008 : 1)
        .animation(.spring(response: 0.24, dampingFraction: 0.8), value: holding)
        .contentShape(Rectangle())
        .gesture(roll)
    }

    /// The smooth reading surface, dished so it is brightest just under the
    /// copper line and falls away toward the bottom edge.
    private var face: some View {
        LinearGradient(
            colors: [Color(hex: 0x2E2A24), Color(hex: 0x1E1B17), Color(hex: 0x141210)],
            startPoint: .top, endPoint: .bottom
        )
        .frame(height: height)
    }

    /// The scale band along the top edge.
    ///
    /// Cut marks only — no milling. Dense knurling behind a row of numbers is
    /// texture competing with the reading; the reference's rim looks like an
    /// instrument because every line on it *means* something. So the only lines
    /// here are the ticks in `ticks`, and this is the surface they sit on.
    private var rim: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [Color(hex: 0x4A443A), Color(hex: 0x322E28)],
                startPoint: .top, endPoint: .bottom
            )
            .frame(height: rimHeight)

            // The copper line between scale and face — the detail that makes
            // the reference read as machined rather than drawn.
            Rectangle()
                .fill(Color(hex: 0xB4784A).opacity(live ? 0.85 : 0.55))
                .frame(height: 1)
                .offset(y: rimHeight - 1)
        }
        .frame(height: height, alignment: .top)
    }

    /// A cut mark above each value, and a shorter one between — the way a
    /// distance scale is engraved. Aligned to the numbers, so the scale and the
    /// reading are the same information rather than two competing patterns.
    private var ticks: some View {
        GeometryReader { geo in
            let centre = geo.size.width / 2
            ZStack {
                ForEach(Array(items.enumerated()), id: \.offset) { i, _ in
                    let x = centre + CGFloat(i - index) * pitch + drag
                    let here = i == index

                    Rectangle()
                        .fill(here ? Accent.amber : Color.white.opacity(0.42))
                        .frame(width: here ? 1.8 : 1, height: rimHeight * (here ? 0.66 : 0.46))
                        .position(x: x, y: rimHeight * (here ? 0.67 : 0.77))

                    if i < items.count - 1 {
                        Rectangle()
                            .fill(Color.white.opacity(0.18))
                            .frame(width: 1, height: rimHeight * 0.24)
                            .position(x: x + pitch / 2, y: rimHeight * 0.88)
                    }
                }
            }
        }
        .frame(height: height)
        .allowsHitTesting(false)
    }

    /// The values, on the face. All one size — the reference's live value
    /// differs by colour, not by scale.
    private var engravings: some View {
        GeometryReader { geo in
            let centre = geo.size.width / 2
            ForEach(Array(items.enumerated()), id: \.offset) { i, label in
                let x = centre + CGFloat(i - index) * pitch + drag
                let here = i == index
                let near = 1 - min(1, abs(x - centre) / max(centre, 1))

                Text(label)
                    .font(.system(size: StripMetrics.readingSize(forWidth: width) * 0.86,
                                  weight: here ? .semibold : .regular))
                    .kerning(0.7)
                    .foregroundStyle(here ? (live ? Accent.amber : Tone.primary)
                                          : Color(hex: 0xB6AFA2))
                    .lineLimit(1)
                    .fixedSize()
                    .shadow(color: .black.opacity(0.9), radius: 0.5, y: -0.6)
                    .shadow(color: .white.opacity(0.12), radius: 0.5, y: 0.7)
                    .rotationEffect(rotation)
                    .position(x: x, y: rimHeight + faceHeight / 2)
                    .opacity(0.12 + 0.88 * Double(near))
            }
        }
        .frame(height: height)
        .allowsHitTesting(false)
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: index)
    }

    /// One amber mark cut through the face at the centre.
    private var indexMark: some View {
        Rectangle()
            .fill(live ? Accent.amber : Color.white.opacity(0.5))
            .frame(width: 1.5, height: faceHeight * 0.86)
            .shadow(color: Accent.amber.opacity(live ? 0.7 : 0), radius: 4)
            .frame(width: width, height: height, alignment: .center)
            .offset(y: rimHeight / 2)
            .allowsHitTesting(false)
    }

    private var roll: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($holding) { _, state, _ in state = true }
            .updating($drag) { value, state, _ in
                state = value.translation.width - self.carried
            }
            .onChanged { value in
                let moved = value.translation.width - carried
                guard abs(moved) >= pitch else { return }
                let steps = Int(moved / pitch)
                carried += CGFloat(steps) * pitch
                onStep(-steps)
            }
            .onEnded { _ in carried = 0 }
    }
}

// The exposure meter that used to run down the edge of the frame is gone.
// Exposure compensation is a stop on the barrel like every other setting, and a
// second permanent control for one of them was a strip of glass spent on
// something the barrel already does.

// MARK: - The deck

struct StripDeck: View {
    @EnvironmentObject var app: AppState
    /// Which setting the barrel drives. Chosen at the top of the screen and
    /// held there, so the selector and the barrel are one choice.
    @Binding var setting: ActiveDial.Key
    var rotation: Angle = .zero
    var edge: DeviceOrientation.Edge = .bottom
    var onSettings: () -> Void
    var onCycleGrid: () -> Void
    var onCycleAspect: () -> Void
    var aspect: String
    var onFilmSim: () -> Void
    var onLibrary: () -> Void
    var onFire: () -> Void

    /// The settings the first barrel walks, in reading order.
    static let order: [ActiveDial.Key] = [.shutter, .aperture, .iso, .white, .focus, .exposure]

    /// Short enough to read engraved on metal. "WHITE BALANCE" is a caption.
    static func engraved(_ key: ActiveDial.Key) -> String {
        switch key {
        case .shutter:  return "SHUTTER"
        case .aperture: return "APERTURE"
        case .iso:      return "ISO"
        case .white:    return "WHITE"
        case .focus:    return "FOCUS"
        case .exposure: return "EV"
        }
    }

    /// The arcs are behind PRO now. At rest this style is a picture, a shutter
    /// and a roll of film — which was always its argument.
    @State private var proOpen = false
    @State private var idle: Task<Void, Never>?


    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let width = size.width
            let turned = edge != .bottom
            let stack = StripMetrics.stack(forWidth: width,
                                           safeBottom: geo.safeAreaInsets.bottom,
                                           turned: turned)

            ZStack(alignment: .bottom) {
                if proOpen {
                    valueBarrel(width: width,
                                height: StripMetrics.barrelHeight(forWidth: width, turned: turned))
                        .padding(.bottom, stack.barrelBottom)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .transition(.opacity.combined(with: .offset(y: 24)))
                }

                proHandle
                    .padding(.bottom, stack.handleBottom)
                    .frame(maxHeight: .infinity, alignment: .bottom)

                releaseRow(width: width)
                    .padding(.bottom, stack.releaseBottom)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .frame(width: size.width, height: size.height)
            .animation(.spring(response: 0.34, dampingFraction: 0.85), value: proOpen)
        }
    }

    /// The values of whatever setting is live. Which setting that is gets
    /// chosen at the top of the screen, on a line with the readout — a row of
    /// words belongs on a line, and keeping it out of here is what stops the
    /// two competing for the same strip.
    private func valueBarrel(width: CGFloat, height: CGFloat) -> some View {
        let ladder = app.ladder(for: setting)
        let items = ladder.hasAuto ? ["AUTO"] + ladder.labels : ladder.labels
        let index = ladder.isAuto ? 0 : (ladder.hasAuto ? ladder.index + 1 : ladder.index)

        return MilledBarrel(
            items: items, index: index, rotation: rotation,
            width: width, height: height, live: true,
            onStep: { steps in
                guard !items.isEmpty else { return }
                let next = min(max(index + steps, 0), items.count - 1)
                guard next != index else { return }
                Haptics.detent()
                if ladder.hasAuto {
                    if next == 0 { app.handBackToAuto(setting) }
                    else { app.select(setting, stop: next - 1) }
                } else {
                    app.select(setting, stop: next)
                }
                restartIdle()
            }
        )
    }

    /// Left alone, the bands fade and the value arc goes away entirely. A
    /// camera that keeps its controls up after you have stopped using them is
    /// covering the thing you are trying to look at.
    private func restartIdle() {
        idle?.cancel()
        guard proOpen else { return }
        idle = Task { @MainActor in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.4)) { proOpen = false }
        }
    }

    private func togglePro() {
        Haptics.toggle()
        withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
            proOpen.toggle()
        }
        restartIdle()
    }

    private func releaseRow(width: CGFloat) -> some View {
        ZStack {
            LeafShutterButton(action: onFire)

            HStack(spacing: 10) {
                Button(action: onLibrary) {
                    LibraryThumbnail(gallery: app.gallery)
                        .frame(width: PlateMetrics.rollSide(forWidth: width),
                               height: PlateMetrics.rollSide(forWidth: width))
                }
                .buttonStyle(.plain)

                Spacer(minLength: 0)

                // The roll of film, back as a strip you thumb through rather
                // than a label that opens a screen. Sized to clear the shutter:
                // the release owns the middle of this row and nothing may reach
                // into it.
                FilmCardStack(invertNames: false, onOpen: onFilmSim)
                    .frame(width: filmSide(forWidth: width),
                           height: filmSide(forWidth: width))
                    // Turned as one piece, so the cards, the names and the
                    // swipe hint all stay together and legible — and the
                    // gesture inside it keeps meaning "along the strip".
                    .rotationEffect(rotation)
            }
            .padding(.horizontal, 14)
        }
        .frame(height: StripMetrics.releaseHeight(forWidth: width))
    }

    /// The film strip's footprint: what is left of the row once the shutter and
    /// the roll thumbnail have taken theirs, so it cannot grow into either.
    private func filmSide(forWidth width: CGFloat) -> CGFloat {
        let shutter: CGFloat = 78
        let roll = PlateMetrics.rollSide(forWidth: width)
        let free = (width - shutter - roll - 28 - 20) / 2
        return min(StripMetrics.releaseHeight(forWidth: width) - 10, max(52, free))
    }

    /// PRO, and the reset that belongs with it.
    ///
    /// Reset sits here rather than on a barrel because it is not a setting —
    /// it is the way out of all of them, and putting it on a scale would mean
    /// rolling past it by accident.
    private var proHandle: some View {
        HStack(spacing: 12) {
            KeyButton(width: 52, height: StripMetrics.handleHeight, lit: false,
                      rotation: rotation) {
                Haptics.toggle()
                app.resetControls()
                restartIdle()
            } content: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 15, weight: .semibold))
            }
            .accessibilityLabel("Reset controls")

            KeyButton(width: 104, height: StripMetrics.handleHeight, lit: proOpen,
                      rotation: rotation) {
                togglePro()
            } content: {
                Text("PRO")
                    .font(.system(size: 14, weight: .semibold))
                    .kerning(2)
            }
            .accessibilityLabel(proOpen ? "Hide pro controls" : "Show pro controls")

            // The lens keeps its own barrel: it is a scale, not a key.
            LensBarrel(camera: app.cameraManager,
                       selected: app.lensID,
                       onSelect: { app.selectLens($0) },
                       engravingRotation: rotation)
                .fixedSize()
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 18).onEnded { drag in
                guard abs(drag.translation.height) > 24 else { return }
                let opening = drag.translation.height < 0
                guard opening != proOpen else { return }
                togglePro()
            }
        )
        .animation(.spring(response: 0.3, dampingFraction: 0.84), value: proOpen)
    }

}


/// A ring about an explicit centre, swept wide enough to leave the screen on
/// both sides.
///
/// Centred on the shutter, which is what makes "edge to edge" a property of the
/// geometry rather than a number to tune. A ring of radius `width / 2` centred
/// on the release passes through both screen edges by construction — three
/// earlier versions tried to reach the edges by widening an arc that was
/// centred somewhere else, and each fell short differently.
struct ArcBand: Shape {
    var centre: CGPoint
    var radius: CGFloat
    var thickness: CGFloat
    var edge: Edge = .fill

    enum Edge { case fill, top, bottom, centre }

    /// Past the horizontal on both sides, so the band exits the frame rather
    /// than ending inside it.
    private static let halfSweep = Double.pi / 2 * 1.12

    func path(in rect: CGRect) -> Path {
        let start = Angle.radians(-.pi / 2 - Self.halfSweep)
        let end = Angle.radians(-.pi / 2 + Self.halfSweep)

        var path = Path()
        switch edge {
        case .fill:
            path.addArc(center: centre, radius: radius + thickness / 2,
                        startAngle: start, endAngle: end, clockwise: false)
            path.addArc(center: centre, radius: radius - thickness / 2,
                        startAngle: end, endAngle: start, clockwise: true)
            path.closeSubpath()
        case .top:
            path.addArc(center: centre, radius: radius + thickness / 2,
                        startAngle: start, endAngle: end, clockwise: false)
        case .bottom:
            path.addArc(center: centre, radius: radius - thickness / 2,
                        startAngle: start, endAngle: end, clockwise: false)
        case .centre:
            path.addArc(center: centre, radius: radius,
                        startAngle: start, endAngle: end, clockwise: false)
        }
        return path
    }
}
