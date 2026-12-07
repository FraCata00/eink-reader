import AppKit
import CoreGraphics
import Foundation
import Testing
import EInkKit
import EInkTestSupport
@testable import EInkRender

@Suite("EPUB page source", .serialized)
@MainActor
struct EPUBPageSourceTests {
    let geometry = PageGeometry(viewSize: CGSize(width: 600, height: 800), backingScale: 2, pixelScale: 1, margin: 48)
    let host: OffscreenWebHost
    let book: EPUBBook
    let source: EPUBPageSource
    var paginator: EPUBPaginator { source.paginator }

    init() throws {
        _ = NSApplication.shared
        host = OffscreenWebHost()
        book = try loadFixture(.minimal(chapters: 3, paragraphsPerChapter: 60))
        source = EPUBPageSource(book: book, host: host)
    }

    func laidOut(_ typography: Typography = Typography()) async throws -> EPUBPageSource {
        try await source.layout(geometry: geometry, typography: typography)
        return source
    }

    @Test("A snapshot of a page shows text")
    func snapshotHasText() async throws {
        let source = try await laidOut()
        let image = try await source.content(at: .epub(spineIndex: 0, page: 1))
        let page = GrayImage(image, width: image.width, height: image.height)
        #expect(page.pixels.contains { $0 < 100 })
        #expect(page.pixels.filter { $0 > 240 }.count > page.pixels.count / 2)
    }

    @Test("A long chapter splits into pages")
    func longChapterSplitsIntoPages() async throws {
        _ = try await laidOut()
        #expect(try await paginator.pageCount(spineIndex: 0) >= 3)
    }

    @Test("A position maps back to the page it came from")
    func positionRoundTrip() async throws {
        let source = try await laidOut()
        let location = PageLocation.epub(spineIndex: 1, page: 2)
        #expect(try await source.location(for: try await source.position(for: location)) == location)
    }

    @Test("A bigger font keeps the reader on the same text")
    func biggerFontKeepsPosition() async throws {
        let source = try await laidOut()
        let before = try await source.position(for: .epub(spineIndex: 1, page: 3))
        try await source.layout(geometry: geometry, typography: Typography(fontSize: 28))
        let location = try await source.location(for: before)
        guard case .epub(1, let page) = location, case .epub(_, let progression) = before else {
            Issue.record("unexpected \(location) for \(before)")
            return
        }
        let total = try await paginator.totalLength(spineIndex: 1)
        let offset = Int((progression * Double(total)).rounded())
        let start = try await paginator.offset(spineIndex: 1, page: page)
        let count = try await paginator.pageCount(spineIndex: 1)
        let next = page + 1 < count ? try await paginator.offset(spineIndex: 1, page: page + 1) : Int.max
        #expect(start <= offset && offset < next)
    }

    @Test("The first page keeps position zero across prefetching and a new layout")
    func firstPageStaysFirst() async throws {
        let source = try await laidOut()
        let first = try await source.location(for: ReadingPosition.epub(spineIndex: 0, progression: 0))
        #expect(first == .epub(spineIndex: 0, page: 0))
        _ = try await source.content(at: first)
        if let next = try await source.location(after: first) { _ = try await source.content(at: next) }
        #expect(try await source.position(for: first) == .epub(spineIndex: 0, progression: 0))
        let wide = PageGeometry(viewSize: CGSize(width: 1720, height: 720), backingScale: 2, pixelScale: 1, margin: 48, maxContentWidth: 684)
        try await source.layout(geometry: wide, typography: Typography())
        let again = try await source.location(for: ReadingPosition.epub(spineIndex: 0, progression: 0))
        #expect(again == .epub(spineIndex: 0, page: 0))
        _ = try await source.content(at: again)
        #expect(try await source.position(for: again) == .epub(spineIndex: 0, progression: 0))
    }

    @Test("Turning past the end of a chapter goes to the next one, and back")
    func crossesChapterBoundary() async throws {
        let source = try await laidOut()
        let last = try await paginator.pageCount(spineIndex: 0) - 1
        #expect(try await source.location(after: .epub(spineIndex: 0, page: last)) == .epub(spineIndex: 1, page: 0))
        #expect(try await source.location(before: .epub(spineIndex: 1, page: 0)) == .epub(spineIndex: 0, page: last))
        #expect(try await source.location(before: .epub(spineIndex: 0, page: 0)) == nil)
    }

    @Test("A saved position past the end clamps to the last page")
    func outOfRangePositionClamps() async throws {
        let source = try await laidOut()
        let last = try await paginator.pageCount(spineIndex: 2) - 1
        #expect(try await source.location(for: ReadingPosition.epub(spineIndex: 40, progression: 3)) == .epub(spineIndex: 2, page: last))
    }

    @Test("A table of contents fragment lands on its page")
    func fragmentTarget() async throws {
        let source = try await laidOut()
        let location = try await source.location(for: TOCTarget.epub(spineIndex: 1, fragment: "late"))
        guard case .epub(1, let page) = location else { Issue.record("wrong chapter"); return }
        #expect(page > 0)
        #expect(try await source.location(for: TOCTarget.epub(spineIndex: 1, fragment: "missing")) == .epub(spineIndex: 1, page: 0))
    }

    @Test("Status shows the chapter, the page and the book progress")
    func status() async throws {
        let source = try await laidOut()
        _ = try await source.content(at: .epub(spineIndex: 1, page: 0))
        let status = source.status(for: .epub(spineIndex: 1, page: 0))
        #expect(status.chapterTitle == "Chapter 2")
        #expect(status.page == 1)
        #expect(status.pageCount == (try await paginator.pageCount(spineIndex: 1)))
        #expect(abs((status.bookProgress ?? 0) - 1.0 / 3.0) < 0.05)
    }
}

@Suite("EPUB page source, non-linear items")
@MainActor
struct EPUBNonLinearTests {
    @Test("Reading order skips non-linear items")
    func skipsNonLinearItems() async throws {
        _ = NSApplication.shared
        var fixture = EPUBFixture.minimal(chapters: 3, paragraphsPerChapter: 2)
        fixture.markNonLinear(index: 1)
        let source = EPUBPageSource(book: try loadFixture(fixture), host: OffscreenWebHost())
        try await source.layout(
            geometry: PageGeometry(viewSize: CGSize(width: 600, height: 800), backingScale: 2, pixelScale: 1, margin: 48),
            typography: Typography())
        let last = try await source.paginator.pageCount(spineIndex: 0) - 1
        #expect(try await source.location(after: .epub(spineIndex: 0, page: last)) == .epub(spineIndex: 2, page: 0))
    }
}

@Suite("EPUB style")
struct EPUBStyleTests {
    @Test("Font families map to names WebKit resolves")
    func fontFamilies() {
        #expect(EPUBStyle.cssFontFamily("New York") == "ui-serif, serif")
        #expect(EPUBStyle.cssFontFamily("Avenir Next") == "\"Avenir Next\", sans-serif")
        #expect(EPUBStyle.cssFontFamily("Georgia") == "\"Georgia\", serif")
    }

    @Test("The stylesheet carries the page size and typography")
    func stylesheet() {
        let css = EPUBStyle.css(pageSize: CGSize(width: 500, height: 700), typography: Typography(fontSize: 21, lineHeight: 1.6))
        #expect(css.contains("column-width: 500px"))
        #expect(css.contains("height: 700px"))
        #expect(css.contains("font-size: 21px"))
        #expect(css.contains("line-height: 1.6"))
    }
}
