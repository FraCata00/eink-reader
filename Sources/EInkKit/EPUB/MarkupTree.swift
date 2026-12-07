import Foundation

/// A minimal element tree over `XMLParser`, enough for the small, well-formed XML
/// documents that describe an EPUB. Names and attribute keys are local names
/// (prefixes dropped), because publishers are inconsistent about prefixes.
final class MarkupElement {
    let name: String
    let attributes: [String: String]
    private(set) var children: [MarkupElement] = []
    /// Text and child elements in document order, for collecting labels.
    fileprivate var content: [Content] = []

    fileprivate enum Content {
        case text(String)
        case element(MarkupElement)
    }

    fileprivate init(name: String, attributes: [String: String]) {
        self.name = name
        self.attributes = attributes
    }

    fileprivate func append(_ child: MarkupElement) {
        children.append(child)
        content.append(.element(child))
    }

    /// All text inside the element, whitespace collapsed.
    var text: String {
        var parts: [String] = []
        func collect(_ element: MarkupElement) {
            for item in element.content {
                switch item {
                case .text(let string): parts.append(string)
                case .element(let child): collect(child)
                }
            }
        }
        collect(self)
        return parts.joined().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    func first(_ name: String) -> MarkupElement? {
        children.first { $0.name == name }
    }

    func all(_ name: String) -> [MarkupElement] {
        children.filter { $0.name == name }
    }

    /// Depth-first search through all descendants.
    func descendants(_ name: String) -> [MarkupElement] {
        var found: [MarkupElement] = []
        for child in children {
            if child.name == name { found.append(child) }
            found.append(contentsOf: child.descendants(name))
        }
        return found
    }

    static func parse(_ data: Data) -> MarkupElement? {
        let builder = Builder()
        let parser = XMLParser(data: data)
        parser.delegate = builder
        parser.shouldResolveExternalEntities = false
        guard parser.parse() else { return nil }
        return builder.root
    }

    private final class Builder: NSObject, XMLParserDelegate {
        var root: MarkupElement?
        private var stack: [MarkupElement] = []

        private static func local(_ name: String) -> String {
            name.split(separator: ":").last.map(String.init) ?? name
        }

        func parser(
            _ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
            qualifiedName: String?, attributes: [String: String]
        ) {
            var local: [String: String] = [:]
            for (key, value) in attributes { local[Self.local(key)] = value }
            let element = MarkupElement(name: Self.local(elementName), attributes: local)
            if let parent = stack.last { parent.append(element) } else { root = element }
            stack.append(element)
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
            stack.removeLast()
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            stack.last?.content.append(.text(string))
        }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
            stack.last?.content.append(.text(String(decoding: CDATABlock, as: UTF8.self)))
        }
    }
}

/// Splits `href` into a file URL resolved against `base` and an optional fragment.
func resolve(href: String, against base: URL) -> (url: URL, fragment: String?) {
    let parts = href.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
    let path = String(parts[0])
    let rawFragment = parts.count > 1 && !parts[1].isEmpty ? String(parts[1]) : nil
    // Element ids are compared decoded, so "#sec%201" must find id="sec 1".
    let fragment = rawFragment.map { $0.removingPercentEncoding ?? $0 }
    let decoded = path.removingPercentEncoding ?? path
    let url = decoded.isEmpty ? base : base.appendingPathComponent(decoded)
    return (url.standardizedFileURL, fragment)
}
