import Foundation

/// Reads the table of contents from an EPUB 3 navigation document.
enum NavParser {
    static func parse(_ data: Data, baseURL: URL) -> [TOCEntry] {
        guard let root = MarkupElement.parse(data) else { return [] }
        let navs = root.descendants("nav")
        // A navigation document may also carry landmarks and page lists; the
        // table of contents is the one typed "toc".
        let toc = navs.first { ($0.attributes["type"] ?? "").split(separator: " ").contains("toc") } ?? navs.first
        guard let list = toc?.first("ol") ?? toc?.descendants("ol").first else { return [] }
        return entries(in: list, baseURL: baseURL)
    }

    private static func entries(in list: MarkupElement, baseURL: URL) -> [TOCEntry] {
        list.all("li").compactMap { item in
            let children = item.first("ol").map { entries(in: $0, baseURL: baseURL) } ?? []
            if let anchor = item.first("a") {
                let target = resolve(href: anchor.attributes["href"] ?? "", against: baseURL)
                return TOCEntry(title: anchor.text, url: target.url, fragment: target.fragment, children: children)
            }
            if let label = item.first("span") {
                // A heading without a link: it groups its children but goes nowhere.
                return TOCEntry(title: label.text, url: baseURL, fragment: nil, children: children)
            }
            return nil
        }
    }
}
