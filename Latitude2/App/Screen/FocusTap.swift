import SwiftUI

/// Laid over the picture: a tap focuses and meters there, and a mark shows where. Tapping again, the mark too, focuses again there:
/// returning to the centre on a second tap undid the focus for anyone tapping their subject twice. A change of lens returns to the centre.
/// A focus set by hand goes back to automatic; a set exposure stays as set.
struct FocusTap: View {
    let feed: CameraFeed?
    var lensTurns = 0                          // a change of lens returns the point to the centre
    var willFocus: () -> Void = {}             // the click, and a focus set by hand handed back
    @State private var mark: CGPoint?          // in this view's points; nil when focusing on the centre
    @State private var settled = false         // the mark dims once it has had a moment
    @State private var taps = 0                // each tap restarts the dimming
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let side: CGFloat = 76

    var body: some View {
        GeometryReader { geo in
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .local) { at in tap(at, in: geo.size) }
                .overlay(alignment: .topLeading) {
                    if let mark {
                        Corners().stroke(Color.accent, style: .init(lineWidth: 2, lineCap: .round))
                            .frame(width: Self.side, height: Self.side)
                            .shadow(color: .black.opacity(0.7), radius: 2)
                            .scaleEffect(settled ? 1 : 1.25)
                            .opacity(settled ? 0.75 : 1)
                            .position(mark)
                            .allowsHitTesting(false)
                            .transition(reduceMotion ? .opacity : .scale(scale: 1.5).combined(with: .opacity))
                    }
                }
                .accessibilityElement()
                .accessibilityLabel("Picture")
                .accessibilityHint("Double-tap to focus and meter on the centre.")
                .accessibilityAction { reset() }
                .onChange(of: lensTurns) { if mark != nil { reset() } }
        }
    }

    private func tap(_ at: CGPoint, in size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        willFocus()
        feed?.setPoint(CGPoint(x: at.x / size.width, y: at.y / size.height))
        // It closes in on the first point and travels to the next, large and bright, then settles.
        withAnimation(reduceMotion ? nil : Motion.key) { settled = false; mark = at }
        taps += 1
        let this = taps
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            guard this == taps else { return }
            withAnimation(reduceMotion ? nil : Motion.slide) { settled = true }
        }
    }

    private func reset() {
        feed?.setPoint(nil)
        withAnimation(reduceMotion ? nil : Motion.slide) { mark = nil }
    }
}

/// Four corner marks, as a viewfinder shows where it focuses and what it holds.
struct Corners: Shape {
    func path(in r: CGRect) -> Path {
        let l = min(r.width, r.height) * 0.18
        var p = Path()
        for (x, y, dx, dy) in [(r.minX, r.minY, l, l), (r.maxX, r.minY, -l, l), (r.minX, r.maxY, l, -l), (r.maxX, r.maxY, -l, -l)] {
            p.move(to: CGPoint(x: x + dx, y: y)); p.addLine(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x, y: y + dy))
        }
        return p
    }
}
