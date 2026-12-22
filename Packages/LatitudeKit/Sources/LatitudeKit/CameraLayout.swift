import CoreGraphics

/// The hand that works the controls.
public enum Hand: String, Sendable, Codable { case right, left }

/// A foldable's hinge, where there is one: the Duo reports no fold region while it lies flat, so the layout is told.
public enum Hinge: Sendable, Equatable { case none, open, halfOpen }

public struct Insets: Sendable, Equatable {
    public var top, left, bottom, right: CGFloat
    public init(top: CGFloat = 0, left: CGFloat = 0, bottom: CGFloat = 0, right: CGFloat = 0) {
        self.top = top; self.left = left; self.bottom = bottom; self.right = right
    }
}
