/// A page under a particular layout. Unlike `ReadingPosition`, it changes when
/// the book is repaginated.
public enum PageLocation: Hashable, Sendable {
    case pdf(page: Int)
    case epub(spineIndex: Int, page: Int)
}

public struct StatusInfo: Sendable, Equatable, Hashable {
    public var chapterTitle: String?
    /// 1-based, for display.
    public var page: Int
    public var pageCount: Int
    /// Whole-book progress, 0…1, when it is known.
    public var bookProgress: Double?

    public init(chapterTitle: String?, page: Int, pageCount: Int, bookProgress: Double?) {
        self.chapterTitle = chapterTitle
        self.page = page
        self.pageCount = pageCount
        self.bookProgress = bookProgress
    }
}

public enum BookProgress {
    /// Progress through the book estimated from the size of each spine item:
    /// paginating every chapter just to count pages would cost seconds.
    public static func fraction(spineByteSizes: [Int], spineIndex: Int, progression: Double) -> Double {
        let total = spineByteSizes.reduce(0, +)
        guard total > 0, !spineByteSizes.isEmpty else { return 0 }
        let index = min(max(spineIndex, 0), spineByteSizes.count - 1)
        let before = spineByteSizes[..<index].reduce(0, +)
        let within = Double(spineByteSizes[index]) * min(max(progression, 0), 1)
        return (Double(before) + within) / Double(total)
    }
}
