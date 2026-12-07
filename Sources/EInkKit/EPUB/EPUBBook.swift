import Foundation

public struct EPUBBook: Sendable, Equatable {
    public var title: String
    public var authors: [String]
    public var language: String?
    /// The folder the book was extracted into.
    public var rootURL: URL
    public var spine: [SpineItem]
    public var toc: [TOCEntry]
    public var coverURL: URL?
}

public struct SpineItem: Sendable, Equatable {
    public var id: String
    /// Absolute file URL of the content document.
    public var url: URL
    public var mediaType: String
    /// False for items outside the reading order (`linear="no"`).
    public var linear: Bool
    /// Size on disk, 0 if the file is missing; used to estimate progress.
    public var byteSize: Int
}

public struct TOCEntry: Sendable, Equatable {
    public var title: String
    /// File URL without fragment.
    public var url: URL
    public var fragment: String?
    /// The spine item `url` points to, if any.
    public var spineIndex: Int?
    public var children: [TOCEntry]

    public init(title: String, url: URL, fragment: String?, spineIndex: Int? = nil, children: [TOCEntry] = []) {
        self.title = title
        self.url = url
        self.fragment = fragment
        self.spineIndex = spineIndex
        self.children = children
    }
}

public enum EPUBError: Error, Equatable {
    case notAZip
    case missingContainer
    case missingPackage(String)
    case malformedPackage(String)
    case emptySpine
    case unsafeEntry(String)
}
