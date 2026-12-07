import Foundation
import Testing
import EInkTestSupport
@testable import EInkKit

@Suite("Library")
struct LibraryTests {
    private func write(_ text: String, to name: String, in directory: URL) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func record(_ id: String, title: String, opened: Date? = nil, position: ReadingPosition? = nil) -> BookRecord {
        BookRecord(
            id: BookID(rawValue: id), url: URL(fileURLWithPath: "/books/\(title).epub"), format: .epub,
            title: title, author: nil, position: position, lastOpened: opened)
    }

    @Test("A book's identity follows its bytes, not its path")
    func idIgnoresPath() throws {
        let directory = temporaryDirectory()
        let a = try write("same bytes", to: "a.epub", in: directory)
        let b = try write("same bytes", to: "sub/b.epub", in: directory)
        let c = try write("same byteZ", to: "c.epub", in: directory)
        #expect(try BookID.make(for: a) == BookID.make(for: b))
        #expect(try BookID.make(for: a) != BookID.make(for: c))
        #expect(try BookID.make(for: a).rawValue.count == 64)
    }

    @Test("Identifying a missing file throws")
    func missingFileThrows() {
        #expect(throws: (any Error).self) { try BookID.make(for: URL(fileURLWithPath: "/nope/missing.epub")) }
    }

    @Test("Formats come from the file extension, case-insensitively")
    func formats() {
        #expect(BookFormat(url: URL(fileURLWithPath: "/a/B.EPUB")) == .epub)
        #expect(BookFormat(url: URL(fileURLWithPath: "/a/b.pdf")) == .pdf)
        #expect(BookFormat(url: URL(fileURLWithPath: "/a/b.txt")) == nil)
    }

    @Test("Re-indexing a book keeps its reading position")
    func upsertKeepsPosition() {
        var index = LibraryIndex()
        let opened = Date(timeIntervalSince1970: 100)
        index.upsert(record("1", title: "A", opened: opened, position: .pdf(page: 4)))
        index.upsert(record("1", title: "A renamed"))
        let stored = index.records[BookID(rawValue: "1")]
        #expect(stored?.title == "A renamed")
        #expect(stored?.position == .pdf(page: 4))
        #expect(stored?.lastOpened == opened)
    }

    @Test("Recently opened books first, then the rest by title")
    func sortedForDisplay() {
        var index = LibraryIndex()
        index.upsert(record("1", title: "Zeta"))
        index.upsert(record("2", title: "Alpha"))
        index.upsert(record("3", title: "Old", opened: Date(timeIntervalSince1970: 10)))
        index.upsert(record("4", title: "New", opened: Date(timeIntervalSince1970: 20)))
        #expect(index.sortedForDisplay().map(\.title) == ["New", "Old", "Alpha", "Zeta"])
    }

    @Test("The index survives a save and a load")
    func persistenceRoundTrip() throws {
        let file = temporaryDirectory().appendingPathComponent("library.json")
        let persistence = LibraryPersistence(fileURL: file)
        #expect(persistence.load() == LibraryIndex())
        var index = LibraryIndex()
        index.upsert(record("1", title: "A", opened: Date(timeIntervalSince1970: 5), position: .epub(spineIndex: 2, progression: 0.25)))
        try persistence.save(index)
        #expect(persistence.load() == index)
    }

    @Test("An unreadable index is set aside instead of lost")
    func corruptFileIsSetAside() throws {
        let directory = temporaryDirectory()
        let file = directory.appendingPathComponent("library.json")
        try Data("{".utf8).write(to: file)
        #expect(LibraryPersistence(fileURL: file).load() == LibraryIndex())
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(names.contains { $0.hasPrefix("library.corrupt-") && $0.hasSuffix(".json") })
    }

    @Test("The scanner finds books in subfolders and skips hidden files")
    func scannerFindsBooksRecursivelyAndSkipsHidden() throws {
        let directory = temporaryDirectory()
        _ = try write("x", to: "b.pdf", in: directory)
        _ = try write("x", to: "Series/a.epub", in: directory)
        _ = try write("x", to: ".hidden.epub", in: directory)
        _ = try write("x", to: "notes.txt", in: directory)
        let found = try LibraryScanner.bookFiles(in: directory).map(\.lastPathComponent)
        #expect(found == ["b.pdf", "a.epub"])
    }

    @Test("Records saved before the damaged flag existed still decode")
    func oldRecordsDecode() throws {
        let json = #"{"id":"1","url":"file:///b/a.epub","format":"epub","title":"A"}"#
        let record = try JSONDecoder().decode(BookRecord.self, from: Data(json.utf8))
        #expect(record.title == "A" && record.isDamaged == false)
    }

    @Test("A damaged record keeps its flag through a save")
    func damagedRoundTrip() throws {
        var record = record("9", title: "Broken")
        record.isDamaged = true
        let back = try JSONDecoder().decode(BookRecord.self, from: JSONEncoder().encode(record))
        #expect(back.isDamaged)
    }

    @Test("Positions past the end clamp to the last valid place")
    func positionsClamp() {
        #expect(ReadingPosition.epub(spineIndex: 9, progression: 1.4).clamped(spineCount: 3) == .epub(spineIndex: 2, progression: 1))
        #expect(ReadingPosition.epub(spineIndex: 1, progression: -0.2).clamped(spineCount: 3) == .epub(spineIndex: 1, progression: 0))
        #expect(ReadingPosition.pdf(page: 500).clamped(pdfPageCount: 12) == .pdf(page: 11))
        #expect(ReadingPosition.pdf(page: -1).clamped(pdfPageCount: 12) == .pdf(page: 0))
        #expect(ReadingPosition.pdf(page: 3).clamped(spineCount: 2) == .pdf(page: 3))
    }
}
