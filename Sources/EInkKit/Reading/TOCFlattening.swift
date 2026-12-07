public enum TOCTarget: Hashable, Sendable {
    case epub(spineIndex: Int, fragment: String?)
    case pdf(page: Int)
}

public struct FlatTOCEntry: Sendable, Hashable {
    public var title: String
    public var depth: Int
    public var target: TOCTarget

    public init(title: String, depth: Int, target: TOCTarget) {
        self.title = title
        self.depth = depth
        self.target = target
    }
}

public enum TOCFlattening {
    /// Depth-first list for the contents overlay. Entries that point outside the
    /// spine are dropped, but their children are kept at their own depth.
    public static func flatten(_ entries: [TOCEntry]) -> [FlatTOCEntry] {
        var flat: [FlatTOCEntry] = []
        func visit(_ entry: TOCEntry, depth: Int) {
            if let index = entry.spineIndex {
                flat.append(FlatTOCEntry(title: entry.title, depth: depth, target: .epub(spineIndex: index, fragment: entry.fragment)))
            }
            for child in entry.children { visit(child, depth: depth + 1) }
        }
        for entry in entries { visit(entry, depth: 0) }
        return flat
    }
}
