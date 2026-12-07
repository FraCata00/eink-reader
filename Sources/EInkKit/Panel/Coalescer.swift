/// Folds requests that arrive while one is already waiting into that one.
///
/// Input other than page turns (menus, refreshes, settings) can arrive far
/// faster than the panel refreshes: a held key repeats every 30 ms, a dragged
/// slider sends dozens of values a second. Each would otherwise queue its own
/// refresh. With a coalescer, at most one drain is ever scheduled and it
/// handles the merged result.
public struct Coalescer<Value: Sendable>: Sendable {
    private let merge: @Sendable (Value, Value) -> Value
    private var pending: Value?

    public init(merge: @escaping @Sendable (Value, Value) -> Value) {
        self.merge = merge
    }

    /// Adds a request. True when nothing was pending, so the caller must
    /// schedule a drain; false when it merged into a request already waiting.
    public mutating func submit(_ value: Value) -> Bool {
        if let pending {
            self.pending = merge(pending, value)
            return false
        }
        pending = value
        return true
    }

    /// The merged request, clearing it.
    public mutating func take() -> Value? {
        defer { pending = nil }
        return pending
    }

    /// The newest value replaces the waiting one.
    public static var latest: Coalescer<Value> { Coalescer { _, newer in newer } }
}

extension Coalescer where Value == RefreshKind {
    /// A full refresh requested at any point wins.
    public static var refreshes: Coalescer<RefreshKind> {
        Coalescer { a, b in a == .full || b == .full ? .full : .partial }
    }
}
