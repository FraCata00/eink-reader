import EInkKit
import Foundation

/// Reader settings in the user defaults, as one JSON value so the whole set is
/// read and written atomically and old versions decode with defaults.
struct SettingsStore {
    static let key = "readerSettings"
    var defaults: UserDefaults = .standard

    func load() -> ReaderSettings {
        guard let data = defaults.data(forKey: Self.key),
              let settings = try? JSONDecoder().decode(ReaderSettings.self, from: data)
        else { return ReaderSettings() }
        return settings
    }

    func save(_ settings: ReaderSettings) {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
