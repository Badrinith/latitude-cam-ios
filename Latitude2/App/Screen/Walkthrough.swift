import LatitudeKit
import SwiftUI

/// The walkthrough of the camera's buttons, shown once after the tour: each control in turn, lit through a cut-out in a dimmed screen,
/// with a sentence. Where each one is comes from the screen's own `CameraLayout`, so it is right on every screen and posture.
enum Walkthrough {
    static let key = "latitude2.walkthroughDone"
    /// Read fresh each time the camera appears: Settings can clear it to replay the tour and this.
    static var done: Bool {
        get { Preferences.defaults.bool(forKey: key) }
        set { Preferences.defaults.set(newValue, forKey: key) }
    }

    enum Step: CaseIterable, Equatable {
        case shutter, film, pro, keys, dial, reset, lens, gallery, settings, swap

        var title: String {
            switch self {
            case .shutter: "The lens is the shutter"
            case .film: "The film"
            case .pro: "Pro"
            case .keys: "The keys"
            case .dial: "The dial"
            case .reset: "Back to automatic"
            case .lens: "Lenses"
            case .gallery: "Your photos"
            case .settings: "Settings"
            case .swap: "Swap hands"
            }
        }
        var text: String {
            switch self {
            case .shutter: "Rest a finger on it to lock exposure and focus. Press to take the picture."
            case .film: "Swipe along the rail, or across the picture, to change film. Tap it to see every film."
            case .pro: "Turns the manual controls on and off. Off, the camera sets exposure, focus and white balance itself."
            case .keys: "Speed, ISO, aperture, focus and white balance. Tap one to put it on the dial."
            case .dial: "Turn the ring to set the lit key. It clicks each third of a stop."
            case .reset: "Sets every key back to automatic."
            case .lens: "Steps through the back lenses. Touch and hold for every lens, the front camera too."
            case .gallery: "Your rolls, every negative kept. Open a frame to edit it or develop it again with another film."
            case .settings: "RAW or JPEG, the resolution, the dial's side, and on the Duo the viewfinder on the front screen."
            case .swap: "Moves the dial and the tools to your other hand."
            }
        }
        /// Shown only with the manual controls on: the walkthrough turns Pro on for these, and back after.
        var needsPro: Bool { [.keys, .dial, .reset].contains(self) }
        /// Round controls get a round cut-out.
        var round: Bool { ![.keys, .film].contains(self) }
    }

    struct Stop: Equatable {
        let step: Step
        let spot: CGRect     // in the screen's coordinates, before the cut-out's margin
    }

    /// The steps for a layout, in order, with where each control is. The lens picker only where the camera has more than one lens;
    /// the swap only with a quarter dial (the open Duo, a phone on its side). Anything the layout did not place is left out.
    static func stops(layout: CameraLayout, lenses: Bool) -> [Stop] {
        let keys = layout.keys.dropFirst().reduce(layout.keys.first ?? .zero) { $0.union($1) }
        let r = layout.dialRadius, c = layout.dialCentre
        let spots: [(Step, CGRect?)] = [
            (.shutter, layout.lens),
            (.film, layout.film),
            (.pro, layout[.pro]),
            (.keys, keys),
            (.dial, CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
            (.reset, layout[.reset]),
            (.lens, lenses ? layout[.lens] : nil),
            (.gallery, layout[.gallery]),
            (.settings, layout[.settings]),
            (.swap, layout.swap),
        ]
        return spots.compactMap { step, rect in
            guard let rect, rect.width > 0, rect.height > 0 else { return nil }
            return Stop(step: step, spot: rect)
        }
    }

    /// Where the card goes: of the four sides of the safe area round the spot (above, below, left, right), each kept to one side of a
    /// fold, the one with the most room for a 380 x 260 card, above or below on a tie; and the edge of it the card hugs (the spot's).
    static func cardArea(spot: CGRect, size: CGSize, safe: Insets, fold: CGRect?) -> (area: CGRect, alignment: Alignment) {
        let s = CGRect(x: safe.left, y: safe.top, width: max(0, size.width - safe.left - safe.right),
                       height: max(0, size.height - safe.top - max(safe.bottom, 8)))
        func clip(_ a: CGRect) -> CGRect {   // a fold across the area: its larger side
            guard let f = fold, a.intersects(f) else { return a }
            let parts = f.height > f.width
                ? [CGRect(x: a.minX, y: a.minY, width: max(0, f.minX - 8 - a.minX), height: a.height),
                   CGRect(x: f.maxX + 8, y: a.minY, width: max(0, a.maxX - f.maxX - 8), height: a.height)]
                : [CGRect(x: a.minX, y: a.minY, width: a.width, height: max(0, f.minY - 8 - a.minY)),
                   CGRect(x: a.minX, y: f.maxY + 8, width: a.width, height: max(0, a.maxY - f.maxY - 8))]
            return parts.max { room($0) < room($1) } ?? a
        }
        func room(_ a: CGRect) -> CGFloat { min(a.width, 380) * min(a.height, 260) }
        let sides: [(CGRect, Alignment)] = ([
            (CGRect(x: s.minX, y: s.minY, width: s.width, height: max(0, spot.minY - 8 - s.minY)), .bottom),
            (CGRect(x: s.minX, y: spot.maxY + 8, width: s.width, height: max(0, s.maxY - spot.maxY - 8)), .top),
            (CGRect(x: s.minX, y: s.minY, width: max(0, spot.minX - 8 - s.minX), height: s.height), .center),
            (CGRect(x: spot.maxX + 8, y: s.minY, width: max(0, s.maxX - spot.maxX - 8), height: s.height), .center),
        ] as [(CGRect, Alignment)]).map { (clip($0.0), $0.1) }
        // The first of the roomiest: max(by:) would keep the last.
        let best = sides.reduce(sides[0]) { room($1.0) > room($0.0) ? $1 : $0 }
        return (best.0, best.1)
    }
}

/// The coach-mark layer over the camera screen: the screen dimmed but for a cut-out round the control, an amber ring on it, and a
/// glass card with the sentence and Next / Skip. Taking the whole screen, it stops the camera's own controls while it is up.
struct WalkthroughOverlay: View {
    let stops: [Walkthrough.Stop]
    let size: CGSize
    let safe: Insets
    let fold: CGRect?
    @Binding var step: Int
    let finish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var focused: Bool

    /// The step shown: turning the Duo can drop a step (the swap), so it is held to the last.
    private var index: Int { min(step, stops.count - 1) }

    var body: some View {
        if !stops.isEmpty {
            let stop = stops[index], hole = stop.spot.insetBy(dx: -8, dy: -8)
            let corner = stop.step.round ? min(hole.width, hole.height) / 2 : 22
            ZStack(alignment: .topLeading) {
                Cutout(hole: hole, corner: corner)
                    .fill(.black.opacity(0.62), style: FillStyle(eoFill: true))
                    .contentShape(.rect)
                    .onTapGesture(perform: next)
                    .accessibilityHidden(true)
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(Color.amber, lineWidth: 2)
                    .shadow(color: Color.amber.opacity(0.6), radius: 8)
                    .place(hole)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                let (area, edge) = Walkthrough.cardArea(spot: hole, size: size, safe: safe, fold: fold)
                card(stop)
                    .frame(maxWidth: 380)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge)
                    .place(area)
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: index)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape, finish)
            .onChange(of: index, initial: true) { focused = true }
        }
    }

    private func card(_ stop: Walkthrough.Stop) -> some View {
        let last = index == stops.count - 1
        return VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(index + 1) OF \(stops.count)").font(LaunchScreen.label).tracking(0.9).foregroundStyle(ControlStyle.muted)
                Text(stop.step.title).font(.title3.bold()).foregroundStyle(ControlStyle.text)
                Text(stop.step.text).font(.callout).foregroundStyle(ControlStyle.muted).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(stop.step.title). \(stop.step.text)")
            .accessibilityValue("Step \(index + 1) of \(stops.count)")
            .accessibilityFocused($focused)
            HStack(spacing: 8) {
                if !last {
                    Button(action: finish) {
                        Text(FirstRunScreen.skip).font(.body.weight(.semibold)).foregroundStyle(ControlStyle.text)
                            .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Ends the walkthrough")
                }
                Button(action: next) {
                    Text(last ? "Done" : FirstRunScreen.next).font(.body.weight(.semibold)).foregroundStyle(Color.onAmber)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(SettingsStyle.lit(.rect(cornerRadius: 22)))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 4)
        }
        .padding(18)
        .instrumentGlass(in: .rect(cornerRadius: 26))
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .transition(.opacity)
        .id(index)
    }

    private func next() {
        if index + 1 < stops.count { step = index + 1 } else { finish() }
    }
}

/// The whole screen with a rounded hole, filled even-odd.
private struct Cutout: Shape {
    var hole: CGRect
    var corner: CGFloat

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat>> {
        get { .init(.init(hole.minX, hole.minY), .init(.init(hole.width, hole.height), corner)) }
        set {
            hole = CGRect(x: newValue.first.first, y: newValue.first.second, width: newValue.second.first.first, height: newValue.second.first.second)
            corner = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path(rect)
        p.addRoundedRect(in: hole, cornerSize: CGSize(width: corner, height: corner), style: .continuous)
        return p
    }
}
