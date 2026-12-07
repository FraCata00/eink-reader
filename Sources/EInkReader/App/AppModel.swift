import AppKit
import EInkKit
import EInkRender
import Foundation
import Observation

/// The app's shared state: settings, the library and the caches behind it.
@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    static let bundleIdentifier = Bundle.main.bundleIdentifier ?? "dev.fracata00.einkreader"

    var settings: ReaderSettings {
        didSet {
            guard settings != oldValue else { return }
            if settings.appearance != oldValue.appearance { applyAppearance() }
            scheduleSettingsSave()
        }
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
    @ObservationIgnored private var librarySave: Task<Void, Never>?
    @ObservationIgnored private var settingsSave: Task<Void, Never>?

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

    /// Sets the appearance of every window. With Light or Dark forced here,
    /// `NSApp.effectiveAppearance` already says which panel to draw; with
    /// System it follows the Mac, so readers resolve their panel from it alone.
    func applyAppearance() {
        NSApp.appearance = switch settings.appearance {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    func record(_ id: BookID) -> BookRecord? { library.records[id] }

    func isAvailable(_ id: BookID) -> Bool {
        guard let record = library.records[id], !record.isDamaged else { return false }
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
            ((try? LibraryScanner.bookFiles(in: folder)) ?? []).compactMap(BookIndexer.entry)
        }.value
        for entry in entries {
            library.upsert(entry.record)
            if let cover = entry.cover { coverImages[entry.record.id] = cover }
        }
        saveNow()
    }

    /// Adds a file to the library (if needed) and returns its identity.
    func open(_ url: URL) async -> BookID? {
        guard let entry = await Task.detached(priority: .userInitiated, operation: { BookIndexer.entry(for: url) }).value else { return nil }
        library.upsert(entry.record)
        if let cover = entry.cover { coverImages[entry.record.id] = cover }
        saveNow()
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
        // Called on every page turn: write once the reader pauses, not per turn.
        scheduleLibrarySave()
    }

    func remove(_ id: BookID) {
        library.records[id] = nil
        coverImages[id] = nil
        saveNow()
    }

    /// Writes anything still waiting; called when the app quits.
    func flush() {
        if librarySave != nil { saveNow() }
        if settingsSave != nil {
            settingsSave?.cancel()
            settingsSave = nil
            settingsStore.save(settings)
        }
    }

    private func saveNow() {
        librarySave?.cancel()
        librarySave = nil
        try? persistence.save(library)
    }

    private func scheduleLibrarySave() {
        librarySave?.cancel()
        librarySave = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    /// Sliders in the Settings window change the settings many times a second.
    private func scheduleSettingsSave() {
        settingsSave?.cancel()
        settingsSave = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let self else { return }
            self.settingsSave = nil
            self.settingsStore.save(self.settings)
        }
    }
}
