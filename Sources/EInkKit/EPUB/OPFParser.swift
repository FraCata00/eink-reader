import Foundation

struct PackageDocument {
    struct ManifestItem: Equatable {
        var href: String
        var mediaType: String
        var properties: Set<String>
    }

    var title: String?
    var authors: [String]
    var language: String?
    var manifest: [String: ManifestItem]
    var spine: [(idref: String, linear: Bool)]
    /// The NCX item id from the spine's `toc` attribute.
    var tocID: String?
    var coverHref: String?

    var navHref: String? {
        manifest.values.first { $0.properties.contains("nav") }?.href
    }

    var ncxHref: String? {
        if let id = tocID, let item = manifest[id] { return item.href }
        return manifest.values.first { $0.mediaType == "application/x-dtbncx+xml" }?.href
    }

}

enum OPFParser {
    static func parse(_ data: Data) throws -> PackageDocument {
        guard let root = MarkupElement.parse(data), root.name == "package" else {
            throw EPUBError.malformedPackage("the package document is not valid XML")
        }
        let metadata = root.first("metadata")
        var manifest: [String: PackageDocument.ManifestItem] = [:]
        for item in root.first("manifest")?.all("item") ?? [] {
            guard let id = item.attributes["id"], let href = item.attributes["href"] else { continue }
            manifest[id] = .init(
                href: href,
                mediaType: item.attributes["media-type"] ?? "",
                properties: Set((item.attributes["properties"] ?? "").split(separator: " ").map(String.init)))
        }
        let spineElement = root.first("spine")
        let spine = (spineElement?.all("itemref") ?? []).compactMap { ref -> (String, Bool)? in
            guard let idref = ref.attributes["idref"] else { return nil }
            return (idref, ref.attributes["linear"] != "no")
        }

        // EPUB 3 marks the cover image in the manifest; EPUB 2 points at it from
        // a <meta name="cover"> in the metadata.
        var coverHref = manifest.values.first { $0.properties.contains("cover-image") }?.href
        if coverHref == nil,
           let id = metadata?.all("meta").first(where: { $0.attributes["name"] == "cover" })?.attributes["content"] {
            coverHref = manifest[id]?.href
        }

        let title = metadata?.all("title").first?.text
        return PackageDocument(
            title: title?.isEmpty == false ? title : nil,
            authors: (metadata?.all("creator") ?? []).map(\.text).filter { !$0.isEmpty },
            language: metadata?.all("language").first?.text,
            manifest: manifest,
            spine: spine,
            tocID: spineElement?.attributes["toc"],
            coverHref: coverHref)
    }
}
