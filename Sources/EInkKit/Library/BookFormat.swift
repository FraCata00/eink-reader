import Foundation

public enum BookFormat: String, Codable, Sendable {
    case epub
    case pdf

    public init?(url: URL) {
        self.init(rawValue: url.pathExtension.lowercased())
    }
}
