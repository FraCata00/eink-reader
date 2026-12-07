import Foundation

public struct LibraryPersistence: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// A missing file is an empty library. An undecodable one is renamed aside
    /// rather than overwritten by the next save, so a bad write or a format change
    /// never silently loses every reading position.
    public func load() -> LibraryIndex {
        guard let data = try? Data(contentsOf: fileURL) else { return LibraryIndex() }
        if let index = try? JSONDecoder().decode(LibraryIndex.self, from: data) { return index }
        let stamp = Int(Date().timeIntervalSince1970)
        let aside = fileURL.deletingLastPathComponent().appendingPathComponent("library.corrupt-\(stamp).json")
        try? FileManager.default.moveItem(at: fileURL, to: aside)
        return LibraryIndex()
    }

    public func save(_ index: LibraryIndex) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(index).write(to: fileURL, options: .atomic)
    }
}
