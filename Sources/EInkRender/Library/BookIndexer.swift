import EInkKit
import Foundation
import PDFKit

/// Builds library records from files.
public enum BookIndexer {
    /// The record for `url` plus, for EPUB, its cover image bytes. Nil for files
    /// that are not books by extension; a file named like a book that cannot be
    /// read is still indexed, flagged as damaged, so the library can say so.
    public static func entry(for url: URL) -> (record: BookRecord, cover: Data?)? {
        guard let format = BookFormat(url: url), let id = try? BookID.make(for: url) else { return nil }
        let fileTitle = url.deletingPathExtension().lastPathComponent
        switch format {
        case .epub:
            guard let summary = try? EPUBLoader.peek(url) else {
                var record = BookRecord(id: id, url: url, format: .epub, title: fileTitle, author: nil)
                record.isDamaged = true
                return (record, nil)
            }
            return (BookRecord(id: id, url: url, format: .epub, title: summary.title, author: summary.authors.first), summary.coverImage)
        case .pdf:
            guard let document = PDFDocument(url: url) else {
                var record = BookRecord(id: id, url: url, format: .pdf, title: fileTitle, author: nil)
                record.isDamaged = true
                return (record, nil)
            }
            let attributes = document.documentAttributes
            let title = (attributes?[PDFDocumentAttribute.titleAttribute] as? String).flatMap { $0.isEmpty ? nil : $0 }
            let author = (attributes?[PDFDocumentAttribute.authorAttribute] as? String).flatMap { $0.isEmpty ? nil : $0 }
            return (BookRecord(id: id, url: url, format: .pdf, title: title ?? fileTitle, author: author), nil)
        }
    }
}
