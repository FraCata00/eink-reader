import Foundation
import ZIPFoundation

/// Unpacks an EPUB into a folder the web view can read from.
enum EPUBArchive {
    static let completeMarker = ".complete"

    /// Extracts `fileURL` into `destination` unless a finished extraction is
    /// already there. Work happens in a sibling folder that is renamed into place
    /// at the end, so an interrupted extraction is never mistaken for a book.
    static func extract(_ fileURL: URL, to destination: URL) throws {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: destination.appendingPathComponent(completeMarker).path) { return }

        let archive: Archive
        do {
            archive = try Archive(url: fileURL, accessMode: .read)
        } catch {
            throw EPUBError.notAZip
        }

        let parent = destination.deletingLastPathComponent()
        try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
        let staging = parent.appendingPathComponent(".\(destination.lastPathComponent)-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: staging) }

        // Every entry is checked before anything is written, so a hostile archive
        // leaves nothing behind.
        let root = staging.standardizedFileURL.path + "/"
        var targets: [(Entry, URL)] = []
        for entry in archive {
            let target = staging.appendingPathComponent(entry.path).standardizedFileURL
            guard target.path.hasPrefix(root) else { throw EPUBError.unsafeEntry(entry.path) }
            targets.append((entry, target))
        }
        for (entry, target) in targets where entry.type != .symlink {
            if entry.type == .directory {
                try fileManager.createDirectory(at: target, withIntermediateDirectories: true)
                continue
            }
            try fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            _ = try archive.extract(entry, to: target)
        }
        fileManager.createFile(atPath: staging.appendingPathComponent(completeMarker).path, contents: Data())

        try? fileManager.removeItem(at: destination)
        try fileManager.moveItem(at: staging, to: destination)
    }
}
