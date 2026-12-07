import AppKit
import CoreGraphics
import Foundation
import Testing
import EInkKit
import EInkTestSupport
@testable import EInkRender

@Suite("EPUB robustness", .serialized)
@MainActor
struct EPUBRobustnessTests {
    let geometry = PageGeometry(viewSize: CGSize(width: 600, height: 800), backingScale: 2, pixelScale: 1, margin: 48)

    init() { _ = NSApplication.shared }

    func source(_ fixture: EPUBFixture) async throws -> EPUBPageSource {
        let source = EPUBPageSource(book: try loadFixture(fixture), host: OffscreenWebHost())
        try await source.layout(geometry: geometry, typography: Typography())
        return source
    }

    @Test("A chapter missing from the archive is skipped in reading order", .timeLimit(.minutes(1)))
    func missingChapterIsSkipped() async throws {
        var fixture = EPUBFixture.minimal(chapters: 3, paragraphsPerChapter: 2)
        fixture.files["OEBPS/ch2.xhtml"] = nil
        let source = try await source(fixture)
        let last = try await source.paginator.pageCount(spineIndex: 0) - 1
        #expect(try await source.location(after: .epub(spineIndex: 0, page: last)) == .epub(spineIndex: 2, page: 0))
        #expect(try await source.location(before: .epub(spineIndex: 2, page: 0)) == .epub(spineIndex: 0, page: last))
    }

    @Test("A saved position inside a missing chapter moves to the next readable one", .timeLimit(.minutes(1)))
    func positionInMissingChapter() async throws {
        var fixture = EPUBFixture.minimal(chapters: 3, paragraphsPerChapter: 2)
        fixture.files["OEBPS/ch2.xhtml"] = nil
        let source = try await source(fixture)
        #expect(try await source.location(for: ReadingPosition.epub(spineIndex: 1, progression: 0.5)) == .epub(spineIndex: 2, page: 0))
        #expect(try await source.location(for: TOCTarget.epub(spineIndex: 1, fragment: nil)) == .epub(spineIndex: 2, page: 0))
    }

    @Test("Several chapters requested at once all arrive", .timeLimit(.minutes(1)))
    func concurrentChapters() async throws {
        let source = try await source(.minimal(chapters: 4, paragraphsPerChapter: 1))
        let paginator = source.paginator
        async let a = paginator.pageCount(spineIndex: 0)
        async let b = paginator.pageCount(spineIndex: 1)
        async let c = paginator.pageCount(spineIndex: 2)
        async let d = paginator.totalLength(spineIndex: 3)
        let results = try await [a, b, c, d]
        #expect(results.allSatisfy { $0 > 0 })
    }

    @Test("A chapter with a remote image lays out at once and fetches nothing", .timeLimit(.minutes(1)))
    func remoteImageDoesNotStall() async throws {
        var fixture = EPUBFixture.minimal(chapters: 1, paragraphsPerChapter: 3)
        fixture.files["OEBPS/ch1.xhtml"] = fixture.files["OEBPS/ch1.xhtml"]!
            .replacingOccurrences(of: "<h1>", with: #"<img src="http://10.255.255.1/x.png" alt=""/><h1>"#)
        let started = ContinuousClock.now
        let source = try await source(fixture)
        #expect(try await source.paginator.pageCount(spineIndex: 0) >= 1)
        #expect(ContinuousClock.now - started < .seconds(5))
    }

    @Test("The book's own scripts do not run and cannot break pagination", .timeLimit(.minutes(1)))
    func bookScriptsDoNotRun() async throws {
        var fixture = EPUBFixture.minimal(chapters: 1, paragraphsPerChapter: 3)
        fixture.files["OEBPS/ch1.xhtml"] = fixture.files["OEBPS/ch1.xhtml"]!
            .replacingOccurrences(of: "</body>", with: "<script>window.__eink = null; document.body.textContent = 'HACKED';</script></body>")
        let source = try await source(fixture)
        let total = try await source.paginator.totalLength(spineIndex: 0)
        #expect(total > 500)   // "HACKED" alone would be 6 characters
    }

    @Test("Snapshots come back at the panel's resolution", arguments: [1, 2])
    func snapshotResolution(pixelScale: Int) async throws {
        let geometry = PageGeometry(viewSize: CGSize(width: 600, height: 800), backingScale: 2, pixelScale: pixelScale, margin: 48)
        let source = EPUBPageSource(book: try loadFixture(.minimal(chapters: 1, paragraphsPerChapter: 3)), host: OffscreenWebHost())
        try await source.layout(geometry: geometry, typography: Typography())
        let image = try await source.content(at: .epub(spineIndex: 0, page: 0))
        #expect(abs(image.width - Int(geometry.contentRect.width)) <= 1)
        #expect(abs(image.height - Int(geometry.contentRect.height)) <= 1)
    }
}

@Suite("Book indexer")
struct BookIndexerTests {
    @Test("An EPUB is indexed with its title, author and cover")
    func epub() throws {
        var fixture = EPUBFixture.minimal(chapters: 1, paragraphsPerChapter: 1, version: 2)
        fixture.addEPUB2Cover()
        let url = temporaryDirectory().appendingPathComponent("b.epub")
        try fixture.write(to: url)
        let entry = try #require(BookIndexer.entry(for: url))
        #expect(entry.record.title == "Fixture Book" && entry.record.author == "Ada Fixture")
        #expect(entry.record.isDamaged == false)
        #expect(entry.cover != nil)
    }

    @Test("A file with an .epub name that is not a book is indexed as damaged")
    func damagedEPUB() throws {
        let url = temporaryDirectory().appendingPathComponent("Broken Book.epub")
        try Data("not a zip".utf8).write(to: url)
        let entry = try #require(BookIndexer.entry(for: url))
        #expect(entry.record.isDamaged)
        #expect(entry.record.title == "Broken Book")
    }

    @Test("A PDF takes its title from its metadata")
    func pdf() throws {
        let entry = try #require(BookIndexer.entry(for: try PDFFixture.make(pages: 1)))
        #expect(entry.record.title == "Fixture PDF" && entry.record.format == .pdf)
    }

    @Test("Files that are not books are not indexed")
    func notABook() throws {
        let url = temporaryDirectory().appendingPathComponent("notes.txt")
        try Data("x".utf8).write(to: url)
        #expect(BookIndexer.entry(for: url) == nil)
    }
}
