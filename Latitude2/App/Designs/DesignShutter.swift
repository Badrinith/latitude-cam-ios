import SwiftUI

/// One press on a design's shutter, mapped onto the lens path: down rests the lens, a lift inside fires, a drag off, a
/// cancel or the view going away lets go without a shot.
@MainActor final class ShutterPress {
    private let controls: ControlsModel
    private var held = false
    private var spent = false      // dragged off: the same touch does not press again
    init(_ controls: ControlsModel) { self.controls = controls }

    func down() {
        guard !held, !spent else { return }
        held = true
        controls.lensRested()
    }
    func lift(inside: Bool) {
        spent = false
        guard held else { return }
        held = false
        controls.lensLifted(fired: inside)
    }
    func dragOff() {
        guard held else { return }
        held = false; spent = true
        controls.lensLifted(fired: false)
    }
    func cancel() { if held { dragOff() }; spent = false }
}

private struct DesignShutter: ViewModifier {
    @State private var press: ShutterPress
    @State private var size = CGSize.zero
    @GestureState private var touching = false
    init(_ controls: ControlsModel) { _press = State(initialValue: ShutterPress(controls)) }

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGSize.self, of: \.size) { size = $0 }
            .gesture(DragGesture(minimumDistance: 0)
                .updating($touching) { _, state, _ in state = true }
                .onChanged { drag in
                    if CGRect(origin: .zero, size: size).contains(drag.location) { press.down() } else { press.dragOff() }
                }
                .onEnded { drag in press.lift(inside: CGRect(origin: .zero, size: size).contains(drag.location)) })
            .onChange(of: touching) { _, now in if !now { press.cancel() } }   // the system took the touch
            .onDisappear { press.cancel() }
    }
}

extension View {
    /// Makes this view a shutter: a press maps onto the lens path, and drag-off, cancel and disappearing let go without a shot.
    func designShutter(_ controls: ControlsModel) -> some View { modifier(DesignShutter(controls)) }
}
