import Foundation

/// Reads the table of contents from an EPUB 2 NCX file.
enum NCXParser {
    static func parse(_ data: Data, baseURL: URL) -> [TOCEntry] {
        guard let map = MarkupElement.parse(data)?.first("navMap") else { return [] }
        return points(in: map, baseURL: baseURL)
    }

    private static func points(in parent: MarkupElement, baseURL: URL) -> [TOCEntry] {
        parent.all("navPoint").map { point in
            let title = point.first("navLabel")?.first("text")?.text ?? ""
            let target = resolve(href: point.first("content")?.attributes["src"] ?? "", against: baseURL)
            return TOCEntry(
                title: title, url: target.url, fragment: target.fragment,
                children: points(in: point, baseURL: baseURL))
        }
    }
}
