/// Page turns requested while a refresh is playing.
///
/// Like a real e-reader, the panel never starts a refresh over another one; at
/// most one turn waits, and a newer request replaces it, so holding a key moves
/// one page per finished refresh instead of piling up a backlog.
public struct TurnQueue: Sendable {
    public enum Turn: Sendable, Equatable {
        case forward
        case backward
    }

    public private(set) var isAnimating = false
    private var pending: Turn?

    public init() {}

    /// Returns the turn to perform now, or nil if it was queued.
    public mutating func request(_ turn: Turn) -> Turn? {
        if isAnimating {
            pending = turn
            return nil
        }
        isAnimating = true
        return turn
    }

    /// Returns the queued turn to perform next (still animating), or nil when idle.
    public mutating func animationFinished() -> Turn? {
        if let next = pending {
            pending = nil
            return next
        }
        isAnimating = false
        return nil
    }
}
