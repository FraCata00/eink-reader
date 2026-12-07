/// A tiny least-recently-used cache; a handful of pages, so linear scans are fine.
public struct PageCache<Key: Hashable, Value> {
    public let capacity: Int
    private var entries: [(key: Key, value: Value)] = []

    public init(capacity: Int) {
        self.capacity = max(1, capacity)
    }

    public mutating func value(for key: Key) -> Value? {
        guard let index = entries.firstIndex(where: { $0.key == key }) else { return nil }
        let entry = entries.remove(at: index)
        entries.append(entry)
        return entry.value
    }

    public mutating func insert(_ value: Value, for key: Key) {
        entries.removeAll { $0.key == key }
        entries.append((key, value))
        if entries.count > capacity { entries.removeFirst(entries.count - capacity) }
    }

    public mutating func removeAll() {
        entries.removeAll()
    }
}
