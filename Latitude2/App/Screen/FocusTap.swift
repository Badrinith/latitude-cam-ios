import SwiftUI

/// Laid over the picture: a tap focuses and meters there, and a mark shows where. Tapping again, the mark too, focuses again there:
/// returning to the centre on a second tap undid the focus for anyone tapping their subject twice. A change of lens returns to the centre.
/// The point steers only what is automatic; a set focus or exposure stays as set. A sideways swipe goes to `swipe` (its width so far,
/// then nil when the finger lifts): on the same view as the tap, so the two settle between themselves. Without `swipe` there is no drag.
struct FocusTap: View {
    let feed: CameraFeed?
    var lensTurns = 0                          // a change of lens returns the point to the centre
    var swipe: ((CGFloat?) -> Void)? = nil
    @State private var mark: CGPoint?          // in this view's points; nil when focusing on the centre
    @State private var settled = false         // the mark dims once it has had a moment
    @State private var taps = 0                // each tap restarts the dimming
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let side: CGFloat = 64

    var body: some View {
        GeometryReader { geo in
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .local) { at in tap(at, in: geo.size) }
                .gesture(DragGesture(minimumDistance: 24)
                    .onChanged { swipe?($0.translation.width) }
                    .onEnded { _ in swipe?(nil) }, including: swipe == nil ? .subviews : .all)
                .overlay(alignment: .topLeading) {
                    if let mark {
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(.white, lineWidth: 1.5)
                            .frame(width: Self.side, height: Self.side)
                            .shadow(color: .black.opacity(0.5), radius: 2)
                            .scaleEffect(settled ? 1 : 1.25)
                            .opacity(settled ? 0.45 : 1)
                            .position(mark)
                            .allowsHitTesting(false)
                            .transition(.opacity)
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
        feed?.setPoint(CGPoint(x: at.x / size.width, y: at.y / size.height))
        settled = false                         // the new mark starts large and bright, then settles
        mark = at
        taps += 1
        let this = taps
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            guard this == taps else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.4)) { settled = true }
        }
    }

    private func reset() {
        feed?.setPoint(nil)
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { mark = nil }
    }
}
