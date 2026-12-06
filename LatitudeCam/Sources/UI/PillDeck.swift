//
//  PillDeck.swift
//  LatitudeCam
//
//  The pill and the bar above it.
//
//  One control. At rest it is a pill carrying the live value; touched, it grows
//  in place into the scale rather than opening a panel somewhere else — so the
//  thumb that opened it is already on it. The bar above names what is being
//  turned and keeps the other settings visible but faded, which is what stops a
//  single rail being ambiguous about what it drives.
//
//  Two rules the drawing keeps, both from the design pass:
//
//  · **Two hairlines, never one stroke.** Warm white across the top where the
//    light is, black across the bottom where it is not. A single uniform stroke
//    reads as a sticker laid on the picture rather than an object in it.
//
//  · **Type fades before the border, never meets it.** A scale is longer than
//    its window, so the values at each end are masked out over the padding.
//    Clipping mid-glyph is what makes a control look broken.
//

import SwiftUI

// MARK: - Metrics
//
// Derived rather than chosen, so the boxes cannot drift apart. Everything here
// is in points; the design was drawn at 393pt and these are its numbers.

enum PillMetrics {
    /// Two lines of type with room around them, and over the 44pt floor.
    static let pillHeight: CGFloat = 60
    /// Taller than the pill, so growing reads as growing.
    static let railHeight: CGFloat = 71
    /// The segments are targets, not labels.
    static let barHeight: CGFloat = 44
    /// Reset is a press, and presses are 44 too.
    static let resetHeight: CGFloat = 44
    /// Never encroached, at either end.
    static let padding: CGFloat = 21

    /// The rail's width, and the pill's when closed.
    static func railWidth(forWidth width: CGFloat) -> CGFloat {
        min(340, width - 52)
    }

    /// The pill is sized from the longest string its ladder can produce — and
    /// every ladder in this camera lands under the floor, so in practice it is
    /// one fixed size and never resizes when the setting changes.
    static func pillWidth(for ladder: AppState.DialLadder) -> CGFloat {
        let longest = ladder.labels.map(\.count).max() ?? 4
        let value = CGFloat(longest) * 12 * 0.6
        let name = CGFloat(ladder.name.count) * (7 * 0.6 + 1.9)
        return max(136, max(value, name) + padding * 2)
    }

    /// Set by the type, rather than the type squeezed into the gap.
    static func stopPitch(for ladder: AppState.DialLadder) -> CGFloat {
        let longest = ladder.labels.map(\.count).max() ?? 4
        return CGFloat(longest) * 13 * 0.6 + 29
    }
}

// MARK: - Level swipe
//
// Whether a drag should hide or show levels 1 and 2, as a pure function of the
// translation and the current state. Pulled out of the gesture so the rules can
// be tested: the simulator's input tool has been unavailable for two rounds, and
// "swipe to hide" has twice gone to the device unexercised.

enum LevelSwipe {
    /// Far enough to mean it, and more vertical than horizontal.
    static let threshold: CGFloat = 32

    /// The new open-state, or nil when the drag says nothing.
    ///
    /// The dominance test matters because the film selector sits directly
    /// below and takes horizontal drags — without it a swipe along the film
    /// closes the levels on its way past.
    static func decide(translation: CGSize, open: Bool) -> Bool? {
        guard abs(translation.height) > threshold else { return nil }
        guard abs(translation.height) > abs(translation.width) else { return nil }
        let hide = translation.height > 0
        // Down when already hidden, or up when already showing, is a no-op
        // rather than a toggle — so a second swipe the same way does nothing
        // instead of undoing the first.
        guard hide == open else { return nil }
        return !hide
    }
}

// MARK: - The edge

/// A pill or rail with a real edge.
///
/// The hairline is drawn as a gradient stroke rather than a flat one so the top
/// and bottom differ, and inset half a point so it lands on the pixel grid
/// instead of straddling it — the difference between a crisp border and a soft
/// one at 3x.
private struct EdgedCapsule: View {
    var lit: Bool = false

    var body: some View {
        let r = Capsule()
        r.fill(
            LinearGradient(colors: [Ink.raised.opacity(0.80), Color(hex: 0x070605).opacity(0.88)],
                           startPoint: .top, endPoint: .bottom)
        )
        .overlay(
            r.fill(
                LinearGradient(
                    stops: [
                        .init(color: Color(hex: 0xF4F0E6).opacity(0.14), location: 0),
                        .init(color: Color(hex: 0xF4F0E6).opacity(0.06), location: 0.42),
                        .init(color: .black.opacity(0.34), location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom)
            )
        )
        .overlay(
            r.strokeBorder(
                lit
                ? AnyShapeStyle(Accent.amber.opacity(0.62))
                : AnyShapeStyle(LinearGradient(
                    stops: [
                        .init(color: .white.opacity(0.34), location: 0),
                        .init(color: .white.opacity(0.10), location: 0.5),
                        .init(color: .black.opacity(0.45), location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom)),
                lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.45), radius: 6, y: 3)
    }
}

// MARK: - Setting bar

/// What you are turning, and what else you could be.
///
/// The live one is amber on a lit ground; the rest sit at 38% — present enough
/// to say they exist, quiet enough not to compete with the value underneath.
struct SettingBar: View {
    var keys: [ActiveDial.Key]
    @Binding var active: ActiveDial.Key
    var width: CGFloat
    /// Turns the names without turning the bar. The bar is a physical thing in
    /// a fixed place — rotating the whole control moves it out from under the
    /// thumb and reverses the direction it answers to. Only the lettering needs
    /// to follow the body.
    var rotation: Angle = .zero

    /// Short enough to fit a fifth of the bar, which the long names do not.
    private func short(_ key: ActiveDial.Key) -> String {
        switch key {
        case .shutter:  return "SHUT"
        case .iso:      return "ISO"
        case .aperture: return "APER"
        case .white:    return "WB"
        case .exposure: return "EV"
        case .focus:    return "FOCUS"
        }
    }

    /// Turned, a label has the segment's height to live in rather than its
    /// width, which is half as much. Dropping a size and losing the tracking is
    /// what keeps SHUT and APER inside the pill instead of over its edge.
    private var turned: Bool { rotation != .zero }

    var body: some View {
        let seg = width / CGFloat(keys.count)
        ZStack {
            EdgedCapsule()
            HStack(spacing: 0) {
                ForEach(keys, id: \.self) { key in
                    let hot = key == active
                    Text(short(key))
                        .font(.mono(turned ? 8 : 8.5, .semibold))
                        .kerning(turned ? 0.4 : 1)
                        .foregroundStyle(hot ? Accent.amber : Tone.primary)
                        .opacity(hot ? 1 : (turned ? 0.6 : 0.38))
                        .fixedSize()
                        .rotationEffect(rotation)
                        .frame(width: seg, height: PillMetrics.barHeight - 8)
                        .background {
                            if hot {
                                Capsule().fill(Accent.amber.opacity(0.17))
                                    .overlay(Capsule().strokeBorder(Accent.amber.opacity(0.7)))
                                    .padding(.horizontal, 3)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            guard key != active else { return }
                            Haptics.tap()
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                                active = key
                            }
                        }
                        .accessibilityAddTraits(hot ? [.isButton, .isSelected] : .isButton)
                        .accessibilityLabel(short(key))
                }
            }
        }
        .frame(width: width, height: PillMetrics.barHeight)
    }
}

// MARK: - Value pill

/// The pill, and the scale it becomes.
///
/// `open` is the whole state: closed it reads the value, open it is the ladder
/// under an amber index. The two are one view rather than two, so the growth is
/// a frame change on the same identity and SwiftUI can interpolate it — which
/// is what makes it read as the pill growing rather than a panel appearing.
struct ValuePill: View {
    @EnvironmentObject var app: AppState
    var key: ActiveDial.Key
    @Binding var open: Bool
    var width: CGFloat
    /// Turns the engraving, not the pill. See `SettingBar.rotation`.
    var rotation: Angle = .zero

    /// Live offset while a drag is in flight, in stops.
    @GestureState private var drag: CGFloat = 0
    /// The stop the last drag settled on, so a detent fires once per crossing.
    @State private var lastStop: Int?

    private var turned: Bool { rotation != .zero }

    private var ladder: AppState.DialLadder { app.ladder(for: key) }

    /// Index 0 is AUTO when the ladder has one, so the scale and the ladder's
    /// own index are not the same number.
    private var items: [String] {
        ladder.hasAuto ? ["AUTO"] + ladder.labels : ladder.labels
    }

    private var index: Int {
        ladder.isAuto ? 0 : (ladder.hasAuto ? ladder.index + 1 : ladder.index)
    }

    private var pitch: CGFloat { PillMetrics.stopPitch(for: ladder) }

    var body: some View {
        let w = open ? width : PillMetrics.pillWidth(for: ladder)
        let h = open ? PillMetrics.railHeight : PillMetrics.pillHeight

        ZStack {
            EdgedCapsule(lit: open)
            if open {
                // Clipped as well as masked. `.offset` does not shrink a view's
                // bounds, so the far stops of the ladder were drawing outside
                // the capsule and running off the screen edge — the mask alone
                // did not contain them.
                scale(width: w)
                    .frame(width: w, height: h)
                    .clipShape(Capsule())
                index(marks: h)
            } else {
                resting
            }
        }
        .frame(width: w, height: h)
        .contentShape(Capsule())
        .gesture(roll)
        .animation(.spring(response: 0.32, dampingFraction: 0.84), value: open)
        .animation(.spring(response: 0.32, dampingFraction: 0.84), value: key)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ladder.name)
        .accessibilityValue(ladder.isAuto ? "Auto" : (items.indices.contains(index) ? items[index] : ""))
        .accessibilityAdjustableAction { direction in
            step(direction == .increment ? 1 : -1)
        }
    }

    private var resting: some View {
        VStack(spacing: 1) {
            Text(ladder.isAuto ? "AUTO" : (items.indices.contains(index) ? items[index] : "—"))
                .font(.mono(turned ? 13 : 16))
                .foregroundStyle(Tone.primary)
                .contentTransition(.numericText())
            Text(ladder.name)
                .font(.mono(turned ? 6 : 7, .medium))
                .kerning(turned ? 0.9 : 1.9)
                .foregroundStyle(Accent.amber)
        }
        // Turned as one block, not line by line. Rotating each line about its
        // own centre put the value and its name on top of each other.
        .fixedSize()
        .rotationEffect(rotation)
        .frame(width: 60, height: 44)
    }

    /// The ladder, clipped to the window and faded over the padding so a value
    /// never meets the border mid-glyph.
    private func scale(width w: CGFloat) -> some View {
        let fade = PillMetrics.padding / w
        return ZStack {
            ForEach(Array(items.enumerated()), id: \.offset) { i, label in
                let d = CGFloat(i - index) - drag
                let hot = abs(d) < 0.34
                Text(label)
                    .font(.mono(turned ? (hot ? 13 : 10.5) : (hot ? 15 : 11.5),
                                hot ? .semibold : .regular))
                    .foregroundStyle(hot ? Accent.amber : Tone.primary)
                    .opacity(hot ? 1 : max(turned ? 0.4 : 0.22,
                                           (turned ? 0.8 : 0.62)
                                           - abs(d * pitch) / (w / 2) * 0.42))
                    .fixedSize()
                    .rotationEffect(rotation)
                    .offset(x: d * pitch)
            }
        }
        // Height as well as width, and before the mask.
        //
        // `.rotationEffect` draws a glyph turned but reports its *unrotated*
        // bounds for layout, so this stack was only as tall as a line of type —
        // about 16pt. The mask sizes itself to what it masks, so it became a
        // 16pt band across the middle of a 71pt rail and cut the turned values
        // down to their middles: AUTO rendered as UT. Fixing the height first
        // gives the mask the whole rail to cover.
        .frame(width: w, height: PillMetrics.railHeight)
        .mask(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: fade),
                    .init(color: .black, location: 1 - fade),
                    .init(color: .clear, location: 1),
                ],
                startPoint: .leading, endPoint: .trailing)
        )
    }

    /// Notches on the border rather than a bar through the type.
    private func index(marks h: CGFloat) -> some View {
        VStack {
            Triangle().fill(Accent.amber)
                .frame(width: 10, height: 6)
            Spacer()
            Triangle().fill(Accent.amber.opacity(0.5))
                .rotationEffect(.degrees(180))
                .frame(width: 10, height: 6)
        }
        .frame(height: h - 2)
    }

    private var roll: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($drag) { value, state, _ in
                guard open else { return }
                state = -value.translation.width / pitch
            }
            .onChanged { value in
                guard open else { return }
                let stop = Int((CGFloat(index) - (-value.translation.width / pitch)).rounded())
                let clamped = min(max(stop, 0), max(items.count - 1, 0))
                if clamped != lastStop {
                    lastStop = clamped
                    Haptics.detent()
                }
            }
            .onEnded { value in
                lastStop = nil
                guard open else {
                    // A tap on the closed pill is what opens it.
                    Haptics.tap()
                    open = true
                    return
                }
                commit(offsetBy: -value.translation.width / pitch)
            }
    }

    private func commit(offsetBy stops: CGFloat) {
        guard !items.isEmpty else { return }
        let next = min(max(Int((CGFloat(index) + stops).rounded()), 0), items.count - 1)
        apply(next)
    }

    private func step(_ by: Int) {
        guard !items.isEmpty else { return }
        apply(min(max(index + by, 0), items.count - 1))
    }

    private func apply(_ next: Int) {
        if ladder.hasAuto {
            if next == 0 { app.handBackToAuto(key) }
            else { app.select(key, stop: next - 1) }
        } else {
            app.select(key, stop: next)
        }
    }
}

// The index notches use `Triangle` from Components.swift, which already points
// down. Declaring a second one here shadowed it and broke the build.
