import Foundation
import ZIPFoundation

/// What the library needs to show a book, read without extracting it.
public struct EPUBSummary: Sendable, Equatable {
    public var title: String
    public var authors: [String]
    public var coverImage: Data?
}

extension EPUBLoader {
    /// Reads the title, authors and cover image straight from the archive.
    /// Scanning a library this way keeps the cache down to the books actually
    /// opened.
    public static func peek(_ fileURL: URL) throws -> EPUBSummary {
        let archive: Archive
        do {
            archive = try Archive(url: fileURL, accessMode: .read)
        } catch {
            throw EPUBError.notAZip
        }
        func read(_ path: String) -> Data? {
            guard let entry = archive[path] else { return nil }
            var data = Data()
            _ = try? archive.extract(entry) { data.append($0) }
            return data
        }
        guard let container = read("META-INF/container.xml") else { throw EPUBError.missingContainer }
        let packagePath = try ContainerParser.packagePath(container)
        guard let packageData = read(packagePath) else { throw EPUBError.missingPackage(packagePath) }
        let package = try OPFParser.parse(packageData)

        // Resolve the cover against the package's folder inside the archive, using
        // a throwaway root so ".." segments normalise without touching the disk.
        let root = URL(fileURLWithPath: "/epub", isDirectory: true)
        let base = root.appendingPathComponent(packagePath).deletingLastPathComponent()
        let cover = package.coverHref.flatMap { href -> Data? in
            let path = resolve(href: href, against: base).url.path
            guard path.hasPrefix(root.path + "/") else { return nil }
            return read(String(path.dropFirst(root.path.count + 1)))
        }
        return EPUBSummary(
            title: package.title ?? fileURL.deletingPathExtension().lastPathComponent,
            authors: package.authors,
            coverImage: cover)
    }
}
