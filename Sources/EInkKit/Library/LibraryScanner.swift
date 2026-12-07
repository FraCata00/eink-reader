import Foundation

public enum LibraryScanner {
    /// Every EPUB and PDF under `folder`, hidden files and package contents skipped.
    public static func bookFiles(in folder: URL) throws -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        var books: [URL] = []
        for case let url as URL in enumerator where BookFormat(url: url) != nil {
            if (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                books.append(url)
            }
        }
        let base = folder.standardizedFileURL.path
        func relative(_ url: URL) -> String { String(url.standardizedFileURL.path.dropFirst(base.count)) }
        return books.sorted { relative($0).localizedStandardCompare(relative($1)) == .orderedAscending }
    }
}
