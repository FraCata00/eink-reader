import Foundation

public struct BookRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: BookID
    public var url: URL
    public var format: BookFormat
    public var title: String
    public var author: String?
    public var position: ReadingPosition?
    public var lastOpened: Date?

    public init(
        id: BookID, url: URL, format: BookFormat, title: String, author: String?,
        position: ReadingPosition? = nil, lastOpened: Date? = nil
    ) {
        self.id = id
        self.url = url
        self.format = format
        self.title = title
        self.author = author
        self.position = position
        self.lastOpened = lastOpened
    }
}

public struct LibraryIndex: Codable, Sendable, Equatable {
    public var records: [BookID: BookRecord] = [:]

    public init() {}

    /// Adds or refreshes a record. Re-scanning a folder produces records without
    /// reading state, which must not wipe the place the reader had reached.
    public mutating func upsert(_ record: BookRecord) {
        var merged = record
        if let existing = records[record.id] {
            merged.position = record.position ?? existing.position
            merged.lastOpened = record.lastOpened ?? existing.lastOpened
        }
        records[record.id] = merged
    }

    public func sortedForDisplay() -> [BookRecord] {
        records.values.sorted { lhs, rhs in
            switch (lhs.lastOpened, rhs.lastOpened) {
            case let (l?, r?): return l > r
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
        }
    }
}
