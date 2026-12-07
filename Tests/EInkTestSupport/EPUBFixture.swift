import EInkKit
import Foundation
import ZIPFoundation

/// Builds small EPUB files in memory, so tests never depend on binary fixtures.
public struct EPUBFixture: Sendable {
    /// Archive path → file contents. Edit freely to break the book on purpose.
    public var files: [String: String]

    public init(files: [String: String]) {
        self.files = files
    }

    public static let opfPath = "OEBPS/content.opf"

    /// A book titled "Fixture Book" by "Ada Fixture". Every chapter ends with an
    /// `<h2 id="late">` before its last paragraph, for fragment lookups.
    public static func minimal(chapters: Int, paragraphsPerChapter: Int, version: Int = 3) -> EPUBFixture {
        var files: [String: String] = [
            "mimetype": "application/epub+zip",
            "META-INF/container.xml": """
            <?xml version="1.0"?>
            <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
              <rootfiles><rootfile full-path="\(opfPath)" media-type="application/oebps-package+xml"/></rootfiles>
            </container>
            """,
        ]
        var manifest: [String] = []
        var spine: [String] = []
        var navItems: [String] = []
        var navPoints: [String] = []
        for n in 1...chapters {
            files["OEBPS/ch\(n).xhtml"] = chapter(number: n, paragraphs: paragraphsPerChapter)
            manifest.append(#"<item id="ch\#(n)" href="ch\#(n).xhtml" media-type="application/xhtml+xml"/>"#)
            spine.append(#"<itemref idref="ch\#(n)"/>"#)
            navItems.append(#"<li><a href="ch\#(n).xhtml">Chapter \#(n)</a></li>"#)
            navPoints.append(#"<navPoint id="np\#(n)" playOrder="\#(n)"><navLabel><text>Chapter \#(n)</text></navLabel><content src="ch\#(n).xhtml"/></navPoint>"#)
        }
        let spineAttribute: String
        if version == 3 {
            manifest.append(#"<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>"#)
            files["OEBPS/nav.xhtml"] = """
            <?xml version="1.0" encoding="UTF-8"?>
            <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
            <head><title>Contents</title></head>
            <body><nav epub:type="toc"><h1>Contents</h1><ol>\(navItems.joined())</ol></nav></body>
            </html>
            """
            spineAttribute = ""
        } else {
            manifest.append(#"<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>"#)
            files["OEBPS/toc.ncx"] = """
            <?xml version="1.0" encoding="UTF-8"?>
            <ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
              <navMap>\(navPoints.joined())</navMap>
            </ncx>
            """
            spineAttribute = #" toc="ncx""#
        }
        files[opfPath] = """
        <?xml version="1.0" encoding="UTF-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="\(version).0" unique-identifier="uid">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
            <dc:identifier id="uid">fixture-\(chapters)</dc:identifier>
            <dc:title>Fixture Book</dc:title>
            <dc:creator>Ada Fixture</dc:creator>
            <dc:language>en</dc:language>
          </metadata>
          <manifest>
            \(manifest.joined(separator: "\n    "))
          </manifest>
          <spine\(spineAttribute)>
            \(spine.joined(separator: "\n    "))
          </spine>
        </package>
        """
        return EPUBFixture(files: files)
    }

    static func chapter(number: Int, paragraphs: Int) -> String {
        let sentence = "The train slowed before the bend, and through the window the lake appeared, grey as the sky above it. "
        var body = "<h1>Chapter \(number)</h1>\n"
        for p in 0..<paragraphs {
            if p == paragraphs - 1 { body += "<h2 id=\"late\">Late section</h2>\n" }
            body += "<p>\(number).\(p + 1) \(String(repeating: sentence, count: 3))</p>\n"
        }
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <html xmlns="http://www.w3.org/1999/xhtml"><head><title>Chapter \(number)</title></head>
        <body>\(body)</body></html>
        """
    }

    /// Removes the navigation document and the NCX, and every reference to them.
    public mutating func removeTOC() {
        files["OEBPS/nav.xhtml"] = nil
        files["OEBPS/toc.ncx"] = nil
        editPackage { opf in
            opf.replacingOccurrences(of: #"<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>"#, with: "")
                .replacingOccurrences(of: #"<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>"#, with: "")
                .replacingOccurrences(of: #" toc="ncx""#, with: "")
        }
    }

    /// Marks the spine item at `index` (0-based) as `linear="no"`.
    public mutating func markNonLinear(index: Int) {
        editPackage { $0.replacingOccurrences(of: #"<itemref idref="ch\#(index + 1)"/>"#, with: #"<itemref idref="ch\#(index + 1)" linear="no"/>"#) }
    }

    /// Adds `OEBPS/cover.png`, declared the EPUB 2 way with `<meta name="cover">`.
    public mutating func addEPUB2Cover() {
        files["OEBPS/cover.png"] = "not really a png"
        editPackage { opf in
            opf.replacingOccurrences(of: "</metadata>", with: #"<meta name="cover" content="cover-img"/></metadata>"#)
                .replacingOccurrences(of: "<manifest>", with: #"<manifest><item id="cover-img" href="cover.png" media-type="image/png"/>"#)
        }
    }

    private mutating func editPackage(_ edit: (String) -> String) {
        files[Self.opfPath] = edit(files[Self.opfPath] ?? "")
    }

    /// Writes the book; `mimetype` goes first and uncompressed, as the format requires.
    public func write(to url: URL) throws {
        try? FileManager.default.removeItem(at: url)
        let archive = try Archive(url: url, accessMode: .create)
        let ordered = files.keys.sorted { lhs, rhs in
            lhs == "mimetype" ? true : (rhs == "mimetype" ? false : lhs < rhs)
        }
        for path in ordered {
            let data = Data(files[path]!.utf8)
            try archive.addEntry(
                with: path, type: .file, uncompressedSize: Int64(data.count),
                compressionMethod: path == "mimetype" ? .none : .deflate
            ) { position, size in
                data.subdata(in: Int(position)..<Int(position) + size)
            }
        }
    }
}

/// A fresh directory under the system temporary folder.
public func temporaryDirectory() -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("eink-tests-\(UUID().uuidString)", isDirectory: true)
    try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// Writes `fixture` to a temporary file and loads it into a fresh cache.
public func loadFixture(_ fixture: EPUBFixture) throws -> EPUBBook {
    let directory = temporaryDirectory()
    let url = directory.appendingPathComponent("book.epub")
    try fixture.write(to: url)
    return try EPUBLoader.load(url, id: BookID(rawValue: "fixture"), cacheDirectory: directory.appendingPathComponent("cache"))
}
