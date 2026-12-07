import CryptoKit
import Foundation

/// A book's identity, stable across moves and renames of its file.
public struct BookID: Hashable, Codable, Sendable, RawRepresentable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}

extension BookID {
    /// Bytes hashed from the start of the file: enough to tell books apart while
    /// keeping a scan of a large PDF library fast.
    static let prefixLength = 65_536

    /// Hex SHA-256 of the file size (8 bytes, little-endian) followed by the first
    /// 64 KiB, so moving or renaming a book keeps its reading position.
    public static func make(for url: URL) throws -> BookID {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let size = try handle.seekToEnd()
        try handle.seek(toOffset: 0)
        let prefix = try handle.read(upToCount: prefixLength) ?? Data()
        var hasher = SHA256()
        withUnsafeBytes(of: size.littleEndian) { hasher.update(bufferPointer: $0) }
        hasher.update(data: prefix)
        return BookID(rawValue: hasher.finalize().map { String(format: "%02x", $0) }.joined())
    }
}
