import CoreGraphics

/// When "Allow" can be clicked: after a short pause, and once all of the text has been on screen.
public struct ConfirmationGate: Sendable, Equatable {
    /// A double-click on one request must not accept the next one, which appears in the same place.
    public static let pause = Duration.seconds(0.7)

    public private(set) var isRead = false
    private var isPauseOver = false

    public init() {}

    public var canAllow: Bool { isPauseOver && isRead }

    public mutating func pauseIsOver() { isPauseOver = true }

    /// `text` is the text's place, seen from the visible part, which is `visible` high. Once read, scrolling back changes nothing.
    public mutating func saw(_ text: CGRect, visible: CGFloat) {
        if text.height > 0 && visible > 0 && text.maxY <= visible + 1 { isRead = true }
    }
}
