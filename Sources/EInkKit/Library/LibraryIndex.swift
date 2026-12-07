import Foundation

public struct BookRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: BookID
    public var url: URL
    public var format: BookFormat
    public var title: String
    public var author: String?
    public var position: ReadingPosition?
    public var lastOpened: Date?
    /// The file is in the folder but could not be read as a book. Kept in the
    /// library, so it is shown as damaged rather than silently missing.
    public var isDamaged = false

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

    private enum CodingKeys: String, CodingKey {
        case id, url, format, title, author, position, lastOpened, isDamaged
    }

    /// Libraries saved before `isDamaged` existed decode with it false.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(BookID.self, forKey: .id)
        url = try c.decode(URL.self, forKey: .url)
        format = try c.decode(BookFormat.self, forKey: .format)
        title = try c.decode(String.self, forKey: .title)
        author = try c.decodeIfPresent(String.self, forKey: .author)
        position = try c.decodeIfPresent(ReadingPosition.self, forKey: .position)
        lastOpened = try c.decodeIfPresent(Date.self, forKey: .lastOpened)
        isDamaged = try c.decodeIfPresent(Bool.self, forKey: .isDamaged) ?? false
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
