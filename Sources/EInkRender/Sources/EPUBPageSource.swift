import CoreGraphics
import EInkKit
import Foundation

public final class EPUBPageSource: PageSource {
    public let title: String
    public let tableOfContents: [FlatTOCEntry]
    let paginator: EPUBPaginator
    private let book: EPUBBook
    /// Spine indexes in reading order: linear items only, unless a book marks
    /// everything non-linear, in which case all of them.
    private let readingOrder: [Int]
    private let byteSizes: [Int]

    public init(book: EPUBBook, host: OffscreenWebHost) {
        self.book = book
        title = book.title
        tableOfContents = TOCFlattening.flatten(book.toc)
        paginator = EPUBPaginator(host: host, book: book)
        let linear = book.spine.indices.filter { book.spine[$0].linear }
        readingOrder = linear.isEmpty ? Array(book.spine.indices) : linear
        byteSizes = book.spine.map(\.byteSize)
    }

    public func layout(geometry: PageGeometry, typography: Typography) async throws {
        let ppp = geometry.panelPixelsPerPoint
        paginator.configure(
            pageSizePoints: CGSize(width: geometry.contentRect.width / ppp, height: geometry.contentRect.height / ppp),
            typography: typography)
    }

    public func content(at location: PageLocation) async throws -> CGImage {
        let (spine, page) = try components(location)
        return try await paginator.snapshot(spineIndex: spine, page: page)
    }

    public func location(after location: PageLocation) async throws -> PageLocation? {
        let (spine, page) = try components(location)
        if page + 1 < (try await paginator.pageCount(spineIndex: spine)) { return .epub(spineIndex: spine, page: page + 1) }
        guard let next = readingOrder.first(where: { $0 > spine }) else { return nil }
        return .epub(spineIndex: next, page: 0)
    }

    public func location(before location: PageLocation) async throws -> PageLocation? {
        let (spine, page) = try components(location)
        if page > 0 { return .epub(spineIndex: spine, page: page - 1) }
        guard let previous = readingOrder.last(where: { $0 < spine }) else { return nil }
        return .epub(spineIndex: previous, page: try await paginator.pageCount(spineIndex: previous) - 1)
    }

    public func location(for position: ReadingPosition) async throws -> PageLocation {
        guard case .epub(let spine, let progression) = position.clamped(spineCount: book.spine.count) else {
            return .epub(spineIndex: readingOrder.first ?? 0, page: 0)
        }
        let total = try await paginator.totalLength(spineIndex: spine)
        let offset = Int((progression * Double(total)).rounded())
        return .epub(spineIndex: spine, page: try await paginator.page(spineIndex: spine, offset: offset))
    }

    public func position(for location: PageLocation) async throws -> ReadingPosition {
        let (spine, page) = try components(location)
        let total = try await paginator.totalLength(spineIndex: spine)
        guard total > 0 else { return .epub(spineIndex: spine, progression: 0) }
        let offset = try await paginator.offset(spineIndex: spine, page: page)
        return .epub(spineIndex: spine, progression: Double(offset) / Double(total))
    }

    public func location(for target: TOCTarget) async throws -> PageLocation {
        guard case .epub(let spine, let fragment) = target, book.spine.indices.contains(spine) else {
            return .epub(spineIndex: readingOrder.first ?? 0, page: 0)
        }
        if let fragment, let page = try await paginator.page(spineIndex: spine, fragment: fragment) {
            return .epub(spineIndex: spine, page: page)
        }
        return .epub(spineIndex: spine, page: 0)
    }

    public func status(for location: PageLocation) -> StatusInfo {
        guard case .epub(let spine, let page) = location else {
            return StatusInfo(chapterTitle: nil, page: 1, pageCount: 1, bookProgress: nil)
        }
        let count = paginator.cachedPageCount(spineIndex: spine) ?? max(page + 1, 1)
        let chapter = tableOfContents.last { entry in
            if case .epub(let index, _) = entry.target { return index <= spine }
            return false
        }
        // Within the chapter, progress by page; across the book, by size.
        let progression = count > 0 ? Double(page) / Double(count) : 0
        return StatusInfo(
            chapterTitle: chapter?.title, page: page + 1, pageCount: count,
            bookProgress: BookProgress.fraction(spineByteSizes: byteSizes, spineIndex: spine, progression: progression))
    }

    private func components(_ location: PageLocation) throws -> (Int, Int) {
        guard case .epub(let spine, let page) = location, book.spine.indices.contains(spine) else {
            throw EPUBPaginatorError.loadFailed("not a location in this book")
        }
        return (spine, page)
    }
}
