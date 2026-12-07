import Foundation
import Testing
import EInkTestSupport
@testable import EInkKit

@Suite("EPUB loader")
struct EPUBLoaderTests {
    @Test("An EPUB 3 book with a navigation document")
    func loadsEPUB3() throws {
        let book = try loadFixture(.minimal(chapters: 3, paragraphsPerChapter: 5))
        #expect(book.title == "Fixture Book")
        #expect(book.authors == ["Ada Fixture"])
        #expect(book.language == "en")
        #expect(book.spine.count == 3 && book.spine.allSatisfy(\.linear))
        #expect(book.spine.allSatisfy { $0.byteSize > 0 })
        #expect(book.toc.map(\.title) == ["Chapter 1", "Chapter 2", "Chapter 3"])
        #expect(book.toc[1].spineIndex == 1)
        #expect(FileManager.default.fileExists(atPath: book.spine[0].url.path))
    }

    @Test("An EPUB 2 book falls back to the NCX")
    func fallsBackToNCXForEPUB2() throws {
        let book = try loadFixture(.minimal(chapters: 2, paragraphsPerChapter: 1, version: 2))
        #expect(book.toc.map(\.title) == ["Chapter 1", "Chapter 2"])
        #expect(book.toc.map(\.spineIndex) == [0, 1])
    }

    @Test("A book without any table of contents still opens")
    func bookWithoutAnyTOCStillOpens() throws {
        var fixture = EPUBFixture.minimal(chapters: 2, paragraphsPerChapter: 1)
        fixture.removeTOC()
        let book = try loadFixture(fixture)
        #expect(book.toc.isEmpty)
        #expect(book.spine.count == 2)
    }

    @Test("Non-linear items are kept but marked")
    func nonLinearItemsAreKeptButMarked() throws {
        var fixture = EPUBFixture.minimal(chapters: 3, paragraphsPerChapter: 1)
        fixture.markNonLinear(index: 2)
        #expect(try loadFixture(fixture).spine.map(\.linear) == [true, true, false])
    }

    @Test("A manifest item missing from the archive has zero size")
    func missingManifestFileHasZeroSize() throws {
        var fixture = EPUBFixture.minimal(chapters: 2, paragraphsPerChapter: 1)
        fixture.files["OEBPS/ch2.xhtml"] = nil
        #expect(try loadFixture(fixture).spine[1].byteSize == 0)
    }

    @Test("An entry that would escape the extraction folder is rejected")
    func zipSlipEntryIsRejected() throws {
        var fixture = EPUBFixture.minimal(chapters: 1, paragraphsPerChapter: 1)
        fixture.files["../../evil.txt"] = "x"
        #expect(throws: EPUBError.unsafeEntry("../../evil.txt")) { try loadFixture(fixture) }
    }

    @Test("A file that is not a zip")
    func notAZip() throws {
        let directory = temporaryDirectory()
        let url = directory.appendingPathComponent("fake.epub")
        try Data("hello".utf8).write(to: url)
        #expect(throws: EPUBError.notAZip) {
            try EPUBLoader.load(url, id: BookID(rawValue: "x"), cacheDirectory: directory)
        }
    }

    @Test("A zip without container.xml")
    func missingContainer() throws {
        var fixture = EPUBFixture.minimal(chapters: 1, paragraphsPerChapter: 1)
        fixture.files["META-INF/container.xml"] = nil
        #expect(throws: EPUBError.missingContainer) { try loadFixture(fixture) }
    }

    @Test("A spine whose items are all missing from the manifest")
    func emptySpine() throws {
        var fixture = EPUBFixture.minimal(chapters: 1, paragraphsPerChapter: 1)
        fixture.files[EPUBFixture.opfPath] = fixture.files[EPUBFixture.opfPath]!
            .replacingOccurrences(of: #"<itemref idref="ch1"/>"#, with: #"<itemref idref="nope"/>"#)
        #expect(throws: EPUBError.emptySpine) { try loadFixture(fixture) }
    }

    @Test("The cover declared with EPUB 2 metadata")
    func coverFromEPUB2Meta() throws {
        var fixture = EPUBFixture.minimal(chapters: 1, paragraphsPerChapter: 1, version: 2)
        fixture.addEPUB2Cover()
        #expect(try loadFixture(fixture).coverURL?.lastPathComponent == "cover.png")
    }

    @Test("A second load reuses the extracted copy")
    func reusesExtraction() throws {
        let directory = temporaryDirectory()
        let url = directory.appendingPathComponent("book.epub")
        try EPUBFixture.minimal(chapters: 1, paragraphsPerChapter: 1).write(to: url)
        let cache = directory.appendingPathComponent("cache")
        let first = try EPUBLoader.load(url, id: BookID(rawValue: "b"), cacheDirectory: cache)
        try FileManager.default.removeItem(at: url)
        let second = try EPUBLoader.load(url, id: BookID(rawValue: "b"), cacheDirectory: cache)
        #expect(first == second)
    }
}

@Suite("TOC parsers")
struct TOCParserTests {
    static let nestedNCX = """
    <?xml version="1.0"?>
    <ncx xmlns="http://www.daisy.org/z3986/2005/ncx/"><navMap>
      <navPoint id="a"><navLabel><text>One</text></navLabel><content src="ch%201.xhtml"/>
        <navPoint id="b"><navLabel><text>1.1</text></navLabel><content src="ch%201.xhtml#sec1"/></navPoint>
        <navPoint id="c"><navLabel><text>1.2</text></navLabel><content src="ch%201.xhtml#sec2"/></navPoint>
      </navPoint>
      <navPoint id="d"><navLabel><text>Two</text></navLabel><content src="../Text/ch2.xhtml"/></navPoint>
    </navMap></ncx>
    """

    @Test("Nested NCX points, fragments and encoded paths")
    func nestedNCXAndFragments() {
        let entries = NCXParser.parse(Data(Self.nestedNCX.utf8), baseURL: URL(fileURLWithPath: "/b/OEBPS/", isDirectory: true))
        #expect(entries.map(\.title) == ["One", "Two"])
        #expect(entries[0].children.map(\.title) == ["1.1", "1.2"])
        #expect(entries[0].children[1].fragment == "sec2")
        #expect(entries[0].fragment == nil)
        #expect(entries[0].children[1].url.lastPathComponent == "ch 1.xhtml")
        #expect(entries[1].url.path == "/b/Text/ch2.xhtml")
    }

    @Test("Fragments are percent-decoded like paths")
    func encodedFragment() {
        let ncx = #"<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/"><navMap><navPoint id="a"><navLabel><text>A</text></navLabel><content src="a.xhtml#sec%201"/></navPoint></navMap></ncx>"#
        let entries = NCXParser.parse(Data(ncx.utf8), baseURL: URL(fileURLWithPath: "/b/", isDirectory: true))
        #expect(entries.first?.fragment == "sec 1")
    }

    @Test("Nested navigation document, ignoring other nav elements")
    func nestedNav() {
        let nav = """
        <?xml version="1.0"?>
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body>
          <nav epub:type="landmarks"><ol><li><a href="cover.xhtml">Cover</a></li></ol></nav>
          <nav epub:type="toc"><ol>
            <li><a href="a.xhtml">Part <em>One</em></a><ol><li><a href="a.xhtml#x">Inner</a></li></ol></li>
            <li><span>Unlinked</span><ol><li><a href="b.xhtml">Child</a></li></ol></li>
          </ol></nav>
        </body></html>
        """
        let entries = NavParser.parse(Data(nav.utf8), baseURL: URL(fileURLWithPath: "/b/", isDirectory: true))
        #expect(entries.map(\.title) == ["Part One", "Unlinked"])
        #expect(entries[0].children.first?.fragment == "x")
        #expect(entries[1].children.map(\.title) == ["Child"])
    }
}
