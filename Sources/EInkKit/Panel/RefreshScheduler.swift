/// Decides whether the next refresh is partial or full.
public struct RefreshScheduler: Sendable {
    public let interval: Int
    private var partialsSinceFull = 0
    private var needsFull = true

    public init(interval: Int) {
        self.interval = max(1, interval)
    }

    /// The first refresh after creation or `reset()` is full, so a fresh page never
    /// inherits ghosts from whatever was there before.
    public mutating func next(forceFull: Bool = false) -> RefreshKind {
        if forceFull || needsFull || partialsSinceFull >= interval {
            needsFull = false
            partialsSinceFull = 0
            return .full
        }
        partialsSinceFull += 1
        return .partial
    }

    public mutating func reset() {
        needsFull = true
    }
}
