import Foundation

public enum PanelPreset: String, Codable, Sendable, CaseIterable {
    case faithful
    case pronounced
    case pronouncedOneBit
    case custom
}

public struct ReaderSettings: Codable, Sendable, Equatable {
    public var typography = Typography()
    public var preset: PanelPreset = .faithful
    /// Used when `preset` is `.custom`; kept while another preset is chosen so a
    /// tuned look is not lost by trying a preset.
    public var customPanel: PanelParameters = .faithful
    public var libraryFolder: URL?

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
    }
}
