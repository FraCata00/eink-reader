import Foundation

public enum PanelPreset: String, Codable, Sendable, CaseIterable {
    case faithful
    case pronounced
    case pronouncedOneBit
    case custom
}

/// Whether the panel and the windows around it are light or dark.
public enum Appearance: String, Codable, Sendable, CaseIterable {
    case system
    case light
    case dark
}

public struct ReaderSettings: Codable, Sendable, Equatable {
    public var typography = Typography()
    public var preset: PanelPreset = .faithful
    /// Used when `preset` is `.custom`; kept while another preset is chosen so a
    /// tuned look is not lost by trying a preset.
    public var customPanel: PanelParameters = .faithful
    public var libraryFolder: URL?
    public var appearance: Appearance = .system

    public init() {}

    public var panel: PanelParameters {
        switch preset {
        case .faithful: .faithful
        case .pronounced: .pronounced
        case .pronouncedOneBit: .pronouncedOneBit
        case .custom: customPanel
        }
    }

    /// Settings written by an older version decode with defaults for what it
    /// did not know about.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        typography = try c.decodeIfPresent(Typography.self, forKey: .typography) ?? Typography()
        preset = try c.decodeIfPresent(PanelPreset.self, forKey: .preset) ?? .faithful
        customPanel = try c.decodeIfPresent(PanelParameters.self, forKey: .customPanel) ?? .faithful
        libraryFolder = try c.decodeIfPresent(URL.self, forKey: .libraryFolder)
        appearance = try c.decodeIfPresent(Appearance.self, forKey: .appearance) ?? .system
    }

    public func isDark(systemIsDark: Bool) -> Bool {
        switch appearance {
        case .system: systemIsDark
        case .light: false
        case .dark: true
        }
    }

    /// The panel as it is shown: the chosen look, inverted when dark.
    public func resolvedPanel(systemIsDark: Bool) -> PanelParameters {
        var parameters = panel
        parameters.isDark = isDark(systemIsDark: systemIsDark)
        return parameters
    }
}

/// What an open book must do when the settings change, cheapest first.
public enum SettingsChange: Sendable, Equatable {
    case none
    /// Paper, ink, grain, ghosting or refresh interval: the dithered pages stay.
    case panelOnly
    /// Gray levels: every page must be dithered again.
    case redither
    /// Typography or panel pixel size: the book must be laid out again.
    case relayout
}

extension ReaderSettings {
    /// `systemWasDark` and `systemIsDark` matter only when following the system.
    public func changeEffect(from old: ReaderSettings, systemWasDark: Bool = false, systemIsDark: Bool = false) -> SettingsChange {
        let newPanel = resolvedPanel(systemIsDark: systemIsDark)
        let oldPanel = old.resolvedPanel(systemIsDark: systemWasDark)
        if typography != old.typography || newPanel.pixelScale != oldPanel.pixelScale { return .relayout }
        if newPanel.grayLevels != oldPanel.grayLevels { return .redither }
        if newPanel != oldPanel { return .panelOnly }
        return .none
    }
}
