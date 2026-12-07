import CoreGraphics
import ImageIO
import Foundation
import Testing
import EInkKit
import EInkTestSupport
@testable import EInkRender

@Suite("PDF page source")
@MainActor
struct PDFPageSourceTests {
    let geometry = PageGeometry(viewSize: CGSize(width: 400, height: 500), backingScale: 1, pixelScale: 1, margin: 20)

    func source() async throws -> PDFPageSource {
        let url = try PDFFixture.make(pages: 3, outline: [("One", 0), ("Two", 2)])
        let source = try PDFPageSource(url: url)
        try await source.layout(geometry: geometry, typography: Typography())
        return source
    }

    @Test("Pages, outline and status")
    func pdfPageCountAndTOC() async throws {
        let source = try await source()
        #expect(source.title == "Fixture PDF")
        #expect(source.tableOfContents.map(\.target) == [.pdf(page: 0), .pdf(page: 2)])
        #expect(try await source.location(after: .pdf(page: 1)) == .pdf(page: 2))
        #expect(try await source.location(after: .pdf(page: 2)) == nil)
        #expect(try await source.location(before: .pdf(page: 0)) == nil)
        #expect(source.status(for: .pdf(page: 1)) == StatusInfo(chapterTitle: "One", page: 2, pageCount: 3, bookProgress: nil))
        #expect(source.status(for: .pdf(page: 2)).chapterTitle == "Two")
        #expect(try await source.location(for: TOCTarget.pdf(page: 2)) == .pdf(page: 2))
        #expect(try await source.position(for: .pdf(page: 1)) == .pdf(page: 1))
    }

    @Test("A saved page past the end clamps to the last page")
    func outOfRangePosition() async throws {
        let source = try await source()
        #expect(try await source.location(for: ReadingPosition.pdf(page: 99)) == .pdf(page: 2))
    }

    @Test("Rendered pages fill the content area and show the page's ink")
    func rendersContent() async throws {
        let source = try await source()
        let image = try await source.content(at: .pdf(page: 0))
        #expect(image.width == Int(geometry.contentRect.width) && image.height == Int(geometry.contentRect.height))
        let gray = GrayImage(image, width: image.width, height: image.height)
        #expect(gray.pixels.contains { $0 < 64 })
        #expect(gray.pixels.contains { $0 > 240 })
    }

    @Test("A password-protected PDF is reported as locked")
    func lockedPDF() throws {
        let url = try PDFFixture.make(pages: 1, password: "secret")
        #expect(throws: PDFSourceError.locked) { try PDFPageSource(url: url) }
    }

    @Test("A file that is not a PDF is reported as unreadable")
    func unreadablePDF() throws {
        let url = temporaryDirectory().appendingPathComponent("fake.pdf")
        try Data("not a pdf".utf8).write(to: url)
        #expect(throws: PDFSourceError.unreadable) { try PDFPageSource(url: url) }
    }
}

@Suite("Covers")
struct CoverRendererTests {
    @Test("A book with nothing to show gets a typographic cover")
    func typographicCoverHasInk() async {
        let record = BookRecord(
            id: BookID(rawValue: "x"), url: URL(fileURLWithPath: "/missing/Book.pdf"), format: .pdf,
            title: "A Missing Book", author: "Nobody")
        let cover = await CoverRenderer.cover(for: record, coverImage: nil, size: (200, 300))
        #expect(cover.width == 200 && cover.height == 300)
        #expect(cover.pixels.contains { $0 < 128 })
    }

    @Test("Cover titles wrap onto more lines instead of being cut short")
    func titlesWrap() {
        let font = Fonts.serif(22, weight: .semibold)
        let lines = GrayCanvas.wrappedLines("The Grey Valley of Long Afternoons", font: font, width: 160, maxLines: 3)
        #expect(lines.count >= 2)
        #expect(lines.joined(separator: " ") == "The Grey Valley of Long Afternoons")
        #expect(!lines.contains { $0.contains("…") })
    }

    @Test("A title too long for three lines ends the third with an ellipsis")
    func longTitleTruncates() {
        let font = Fonts.serif(22, weight: .semibold)
        let title = Array(repeating: "Interminable", count: 12).joined(separator: " ")
        let lines = GrayCanvas.wrappedLines(title, font: font, width: 160, maxLines: 3)
        #expect(lines.count == 3)
        #expect(lines.last?.hasSuffix("…") == true)
    }

    @Test("An EPUB's cover image is used when it decodes")
    func epubCoverImage() async throws {
        let black = GrayImage(width: 20, height: 30, fill: 0).makeCGImage()
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, black, nil)
        CGImageDestinationFinalize(destination)
        let record = BookRecord(id: BookID(rawValue: "e"), url: URL(fileURLWithPath: "/x.epub"), format: .epub, title: "E", author: nil)
        let cover = await CoverRenderer.cover(for: record, coverImage: data as Data, size: (100, 150))
        #expect(cover[x: 50, y: 75] < 32)
    }

    @Test("A PDF's cover is its first page")
    func pdfCover() async throws {
        let url = try PDFFixture.make(pages: 2)
        let record = BookRecord(id: BookID(rawValue: "p"), url: url, format: .pdf, title: "P", author: nil)
        let cover = await CoverRenderer.cover(for: record, coverImage: nil, size: (120, 160))
        #expect(cover.pixels.contains { $0 < 64 })
    }
}
