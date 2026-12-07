import Foundation
import Testing
import EInkTestSupport
@testable import EInkKit

@Suite("EPUB peek")
struct EPUBPeekTests {
    private func write(_ fixture: EPUBFixture) throws -> URL {
        let url = temporaryDirectory().appendingPathComponent("book.epub")
        try fixture.write(to: url)
        return url
    }

    @Test("Title, authors and cover come straight from the zip")
    func peeksMetadataAndCover() throws {
        var fixture = EPUBFixture.minimal(chapters: 2, paragraphsPerChapter: 1, version: 2)
        fixture.addEPUB2Cover()
        let summary = try EPUBLoader.peek(try write(fixture))
        #expect(summary.title == "Fixture Book")
        #expect(summary.authors == ["Ada Fixture"])
        #expect(summary.coverImage == Data("not really a png".utf8))
    }

    @Test("A book without a cover has no cover data")
    func noCover() throws {
        #expect(try EPUBLoader.peek(try write(.minimal(chapters: 1, paragraphsPerChapter: 1))).coverImage == nil)
    }

    @Test("Peeking does not extract anything")
    func peekLeavesNoFiles() throws {
        let url = try write(.minimal(chapters: 1, paragraphsPerChapter: 1))
        let before = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
        _ = try EPUBLoader.peek(url)
        #expect(try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path) == before)
    }

    @Test("Peeking at a file that is not a zip fails")
    func notAZip() throws {
        let url = temporaryDirectory().appendingPathComponent("x.epub")
        try Data("nope".utf8).write(to: url)
        #expect(throws: EPUBError.notAZip) { try EPUBLoader.peek(url) }
    }
}
