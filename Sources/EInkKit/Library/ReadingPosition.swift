/// Where the reader is in a book, independent of layout.
///
/// For EPUB the place is a spine item plus a fraction of its text, not a page
/// number, so it survives a change of font size or window size.
public enum ReadingPosition: Codable, Sendable, Equatable, Hashable {
    case pdf(page: Int)
    case epub(spineIndex: Int, progression: Double)

    public func clamped(pdfPageCount: Int) -> ReadingPosition {
        guard case .pdf(let page) = self else { return self }
        return .pdf(page: min(max(page, 0), max(pdfPageCount - 1, 0)))
    }

    public func clamped(spineCount: Int) -> ReadingPosition {
        guard case .epub(let index, let progression) = self else { return self }
        return .epub(
            spineIndex: min(max(index, 0), max(spineCount - 1, 0)),
            progression: min(max(progression, 0), 1))
    }
}
