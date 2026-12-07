import EInkKit
import EInkRender
import Foundation
import Observation
import PDFKit

/// The app's shared state: settings, the library and the caches behind it.
@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    static let bundleIdentifier = Bundle.main.bundleIdentifier ?? "dev.fracata00.einkreader"

    var settings: ReaderSettings {
        didSet { if settings != oldValue { settingsStore.save(settings) } }
    }
    private(set) var library: LibraryIndex
    private(set) var isScanning = false
    /// Opens a reader window; set by the library window, which owns the
    /// `openWindow` action.
    var openReader: ((BookID) -> Void)? {
        didSet { flushPendingOpens() }
    }

    let bookCacheDirectory: URL
    let coverCacheDirectory: URL
    @ObservationIgnored private let persistence: LibraryPersistence
    @ObservationIgnored private let settingsStore = SettingsStore()
    @ObservationIgnored private var coverImages: [BookID: Data] = [:]
    @ObservationIgnored private var pendingOpens: [BookID] = []

    private init() {
        let fileManager = FileManager.default
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("E-Ink Reader", isDirectory: true)
        let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Self.bundleIdentifier, isDirectory: true)
        bookCacheDirectory = caches.appendingPathComponent("books", isDirectory: true)
        coverCacheDirectory = caches.appendingPathComponent("covers", isDirectory: true)
        try? fileManager.createDirectory(at: coverCacheDirectory, withIntermediateDirectories: true)
        persistence = LibraryPersistence(fileURL: support.appendingPathComponent("library.json"))
        library = persistence.load()
        settings = settingsStore.load()
    }

    var books: [BookRecord] { library.sortedForDisplay() }

    func record(_ id: BookID) -> BookRecord? { library.records[id] }

    func isAvailable(_ id: BookID) -> Bool {
        guard let record = library.records[id] else { return false }
        return FileManager.default.fileExists(atPath: record.url.path)
    }

    /// The EPUB cover bytes read while indexing, if any.
    func coverImage(for id: BookID) -> Data? { coverImages[id] }

    /// Indexes every book in the library folder. Metadata is read off the main
    /// actor; the index is saved once at the end.
    func rescan() async {
        guard let folder = settings.libraryFolder, !isScanning else { return }
        isScanning = true
        defer { isScanning = false }
        let entries = await Task.detached(priority: .utility) {
            ((try? LibraryScanner.bookFiles(in: folder)) ?? []).compactMap(Self.indexEntry)
        }.value
        for entry in entries {
            library.upsert(entry.record)
            if let cover = entry.cover { coverImages[entry.record.id] = cover }
        }
        save()
    }

    /// Adds a file to the library (if needed) and returns its identity.
    func open(_ url: URL) async -> BookID? {
        guard let entry = await Task.detached(priority: .userInitiated, operation: { Self.indexEntry(url) }).value else { return nil }
        library.upsert(entry.record)
        if let cover = entry.cover { coverImages[entry.record.id] = cover }
        save()
        return entry.record.id
    }

    /// Opens `id` in a reader window now, or as soon as a window can be opened.
    func show(_ id: BookID) {
        if let openReader { openReader(id) } else { pendingOpens.append(id) }
    }

    private func flushPendingOpens() {
        guard let openReader else { return }
        let ids = pendingOpens
        pendingOpens.removeAll()
        ids.forEach(openReader)
    }

    func savePosition(_ position: ReadingPosition, for id: BookID) {
        guard var record = library.records[id] else { return }
        record.position = position
        record.lastOpened = Date()
        library.records[id] = record
        save()
    }

    func remove(_ id: BookID) {
        library.records[id] = nil
        coverImages[id] = nil
        save()
    }

    private func save() {
        try? persistence.save(library)
    }

    private nonisolated static func indexEntry(_ url: URL) -> (record: BookRecord, cover: Data?)? {
        guard let format = BookFormat(url: url), let id = try? BookID.make(for: url) else { return nil }
        switch format {
        case .epub:
            guard let summary = try? EPUBLoader.peek(url) else { return nil }
            let record = BookRecord(id: id, url: url, format: .epub, title: summary.title, author: summary.authors.first)
            return (record, summary.coverImage)
        case .pdf:
            let document = PDFDocument(url: url)
            let attributes = document?.documentAttributes
            let title = (attributes?[PDFDocumentAttribute.titleAttribute] as? String).flatMap { $0.isEmpty ? nil : $0 }
            let author = (attributes?[PDFDocumentAttribute.authorAttribute] as? String).flatMap { $0.isEmpty ? nil : $0 }
            let record = BookRecord(
                id: id, url: url, format: .pdf,
                title: title ?? url.deletingPathExtension().lastPathComponent, author: author)
            return (record, nil)
        }
    }
}
