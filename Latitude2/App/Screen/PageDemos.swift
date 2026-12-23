import LatitudeKit
import SwiftUI

// The guide's examples for video and for finding your way about, drawn as the others are.

/// The switch by the shutter: its red bead slides between the two cameras.
struct ModeDemo: View {
    let u: CGFloat
    @State private var films = false
    @State private var taken = false
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 10 * u) {
            Shot(film: "harvest-200", radius: 3).frame(width: films ? 256 * u : 208 * u, height: films ? 144 * u : 156 * u)
                .overlay(alignment: .top) { if films { Text("0:00").font(Barrel.din(14 * u)).foregroundStyle(Film.print).padding(7 * u).transition(.opacity) } }
                .padding(8 * u).background(Film.base).frame(height: 172 * u)
            HStack(spacing: 28 * u) {
                Button { taken = true; feel(.fullStop); flip() } label: {
                    ZStack(alignment: .topLeading) {
                        Circle().fill(Film.red).frame(width: 40 * u, height: 40 * u).padding(2 * u).offset(y: films ? 44 * u : 0)
                        VStack(spacing: 0) { ForEach([Mark.camera, .video], id: \.self) { CameraMark($0, size: 21 * u).foregroundStyle(.white).frame(width: 44 * u, height: 44 * u) } }
                    }
                    .background(Film.hole, in: .capsule).overlay { Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 1) }.contentShape(.capsule)
                }
                .buttonStyle(.plain).accessibilityLabel(films ? "Take photos" : "Film video")
                Circle().fill(Film.button).overlay { CameraMark(films ? .video : .camera, size: 24 * u).foregroundStyle(.white).id(films).transition(.scale(scale: 0.6).combined(with: .opacity)) }
                    .frame(width: 64 * u, height: 64 * u).padding(5 * u).overlay { Circle().strokeBorder(.white.opacity(0.35), lineWidth: 2) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .plays(!taken, every: 2) { flip() }
    }
    private func flip() { withAnimation(Motion.of(Film.bead, reduceMotion)) { films.toggle() } }
}

/// A clip wound along its film by the white line.
struct WatchDemo: View {
    let u: CGFloat
    @State private var at = 0.1
    @State private var beat = 0
    @State private var taken = false
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let films = ["ember-400", "harvest-200", "canyon-50", "petal-160", "slate-400", "glacier-100"]

    var body: some View {
        let wide = 272 * u, now = min(5, Int(at * 6))
        VStack(spacing: 18 * u) {
            Shot(film: Self.films[now], radius: 6).frame(width: 256 * u, height: 144 * u)
                .overlay(alignment: .bottom) { Text(ClipModel.time(Int(at * 12))).font(.system(size: 14 * u, weight: .semibold)).monospacedDigit().foregroundStyle(.white).padding(8 * u) }
            HStack(spacing: 1) { ForEach(Self.films, id: \.self) { Shot(film: $0, radius: 0).frame(height: 48 * u).clipped() } }
                .frame(width: wide).clipShape(.rect(cornerRadius: 5 * u))
                .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: 3 * u, height: 58 * u).offset(x: wide * at) }
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                    let to = min(0.99, max(0, g.location.x / wide))
                    if Int(to * 6) != now { feel(.tick) }
                    taken = true; at = to
                })
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .plays(!taken, every: 1.4) { beat += 1; withAnimation(Motion.of(Film.wind, reduceMotion)) { at = [0.1, 0.45, 0.8, 0.3][beat % 4] } }
    }
}

/// The i, and the card it brings up over the photo.
struct InfoDemo: View {
    let u: CGFloat
    @State private var out = false
    @State private var taken = false
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Shot(film: "glacier-100", radius: 8).frame(width: 280 * u, height: 236 * u)
            .overlay(alignment: .bottom) {
                if out {
                    HStack(spacing: 0) {
                        ForEach([(Mark.speed, "1/250"), (.iris, "ƒ1.8"), (.grains, "100"), (.size, "24 MB")], id: \.1) { m, v in
                            VStack(spacing: 6 * u) { CameraMark(m, size: 17 * u).foregroundStyle(Film.red); Text(v).font(.system(size: 13 * u, weight: .semibold)).foregroundStyle(.white) }.frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.vertical, 14 * u).background(Film.base, in: .rect(cornerRadius: 14 * u)).padding(8 * u)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .clipShape(.rect(cornerRadius: 8))
            .overlay(alignment: .topTrailing) {
                Button { taken = true; feel(.keyClick); turn() } label: {
                    CameraMark(.caption, size: 20 * u).foregroundStyle(.white).frame(width: 40 * u, height: 40 * u).background(out ? Film.red : Film.base, in: .circle).contentShape(.circle)
                }
                .buttonStyle(.plain).padding(8 * u).accessibilityLabel(out ? "Hide the info" : "Show the info")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .plays(!taken, every: 2.2) { turn() }
    }
    private func turn() { withAnimation(Motion.of(Motion.slide, reduceMotion)) { out.toggle() } }
}

/// A picture grows out of its place on the sheet, and goes back into it.
struct PagesDemo: View {
    let u: CGFloat
    @State private var open: Int?
    @State private var beat = 0
    @State private var taken = false
    @Environment(\.feel) private var feel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let films = ["harvest-200", "petal-160", "slate-400", "ember-400", "glacier-100", "canyon-50"]

    var body: some View {
        let w = 92 * u, h = 92 * u, gap = 6 * u
        ZStack {
            ForEach(0..<6, id: \.self) { i in
                let up = open == i, x = CGFloat(i % 3 - 1) * (w + gap), y = (CGFloat(i / 3) - 0.5) * (h + gap)
                Shot(film: Self.films[i], radius: up ? 10 : 5)
                    .frame(width: up ? 300 * u : w, height: up ? 225 * u : h)
                    .opacity(open == nil || up ? 1 : 0.25)
                    .offset(x: up ? 0 : x, y: up ? 0 : y).zIndex(up ? 1 : 0)
                    .onTapGesture { taken = true; feel(up ? .lockBump : .tick); show(up ? nil : i) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .plays(!taken, every: 1.7) { beat += 1; show(beat % 2 == 1 ? [4, 0, 2][beat / 2 % 3] : nil) }
    }
    private func show(_ i: Int?) { withAnimation(Motion.of(.spring(response: 0.46, dampingFraction: 0.82), reduceMotion)) { open = i } }
}
