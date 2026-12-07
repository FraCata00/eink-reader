import Foundation

public enum EPUBLoader {
    /// Opens an EPUB, extracting it into `cacheDirectory/<id>/` the first time.
    public static func load(_ fileURL: URL, id: BookID, cacheDirectory: URL) throws -> EPUBBook {
        let root = cacheDirectory.appendingPathComponent(id.rawValue, isDirectory: true).standardizedFileURL
        try EPUBArchive.extract(fileURL, to: root)

        guard let containerData = try? Data(contentsOf: root.appendingPathComponent("META-INF/container.xml")) else {
            throw EPUBError.missingContainer
        }
        let packagePath = try ContainerParser.packagePath(containerData)
        let packageURL = root.appendingPathComponent(packagePath).standardizedFileURL
        guard let packageData = try? Data(contentsOf: packageURL) else {
            throw EPUBError.missingPackage(packagePath)
        }
        let package = try OPFParser.parse(packageData)
        let base = packageURL.deletingLastPathComponent()

        let spine: [SpineItem] = package.spine.compactMap { ref in
            guard let item = package.manifest[ref.idref] else { return nil }
            let url = resolve(href: item.href, against: base).url
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
            return SpineItem(id: ref.idref, url: url, mediaType: item.mediaType, linear: ref.linear, byteSize: size)
        }
        guard !spine.isEmpty else { throw EPUBError.emptySpine }

        var toc: [TOCEntry] = []
        if let href = package.navHref, let data = try? Data(contentsOf: resolve(href: href, against: base).url) {
            let navURL = resolve(href: href, against: base).url
            toc = NavParser.parse(data, baseURL: navURL.deletingLastPathComponent())
        }
        if toc.isEmpty, let href = package.ncxHref {
            let ncxURL = resolve(href: href, against: base).url
            if let data = try? Data(contentsOf: ncxURL) {
                toc = NCXParser.parse(data, baseURL: ncxURL.deletingLastPathComponent())
            }
        }
        let indexByPath = Dictionary(spine.enumerated().map { ($1.url.path, $0) }, uniquingKeysWith: { first, _ in first })
        toc = toc.map { attachSpineIndexes($0, indexByPath) }

        return EPUBBook(
            title: package.title ?? fileURL.deletingPathExtension().lastPathComponent,
            authors: package.authors,
            language: package.language,
            rootURL: root,
            spine: spine,
            toc: toc,
            coverURL: package.coverHref.map { resolve(href: $0, against: base).url })
    }

    private static func attachSpineIndexes(_ entry: TOCEntry, _ indexByPath: [String: Int]) -> TOCEntry {
        var entry = entry
        entry.spineIndex = indexByPath[entry.url.path]
        entry.children = entry.children.map { attachSpineIndexes($0, indexByPath) }
        return entry
    }
}
