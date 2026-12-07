import CoreGraphics
import EInkKit
import Foundation
import PDFKit

public enum PDFSourceError: Error, Equatable {
    case unreadable
    case locked
}

public final class PDFPageSource: PageSource {
    public let title: String
    public let tableOfContents: [FlatTOCEntry]
    private let renderer: PDFRenderer
    private let pageCount: Int
    private var contentSize = (width: 1, height: 1)

    public init(url: URL) throws {
        guard let document = PDFDocument(url: url) else { throw PDFSourceError.unreadable }
        if document.isLocked { throw PDFSourceError.locked }
        guard document.pageCount > 0, let renderer = PDFRenderer(url: url) else { throw PDFSourceError.unreadable }
        self.renderer = renderer
        pageCount = document.pageCount
        let documentTitle = document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String
        title = documentTitle.flatMap { $0.isEmpty ? nil : $0 } ?? url.deletingPathExtension().lastPathComponent
        tableOfContents = Self.flatten(document.outlineRoot, in: document)
    }

    private static func flatten(_ root: PDFOutline?, in document: PDFDocument) -> [FlatTOCEntry] {
        var flat: [FlatTOCEntry] = []
        func visit(_ node: PDFOutline, depth: Int) {
            for index in 0..<node.numberOfChildren {
                guard let child = node.child(at: index) else { continue }
                if let page = child.destination?.page ?? child.action.flatMap({ ($0 as? PDFActionGoTo)?.destination.page }) {
                    flat.append(FlatTOCEntry(title: child.label ?? "", depth: depth, target: .pdf(page: document.index(for: page))))
                }
                visit(child, depth: depth + 1)
            }
        }
        if let root { visit(root, depth: 0) }
        return flat
    }

    public func layout(geometry: PageGeometry, typography: Typography) async throws {
        contentSize = (Int(geometry.contentRect.width), Int(geometry.contentRect.height))
    }

    public func content(at location: PageLocation) async throws -> CGImage {
        guard case .pdf(let page) = location else { throw PDFSourceError.unreadable }
        let renderer = renderer
        let size = contentSize
        let image = await Task.detached(priority: .userInitiated) {
            renderer.render(page: page, width: size.width, height: size.height)
        }.value
        guard let image else { throw PDFSourceError.unreadable }
        return image
    }

    public func location(after location: PageLocation) async throws -> PageLocation? {
        guard case .pdf(let page) = location, page + 1 < pageCount else { return nil }
        return .pdf(page: page + 1)
    }

    public func location(before location: PageLocation) async throws -> PageLocation? {
        guard case .pdf(let page) = location, page > 0 else { return nil }
        return .pdf(page: page - 1)
    }

    public func location(for position: ReadingPosition) async throws -> PageLocation {
        guard case .pdf(let page) = position.clamped(pdfPageCount: pageCount) else { return .pdf(page: 0) }
        return .pdf(page: page)
    }

    public func position(for location: PageLocation) async throws -> ReadingPosition {
        guard case .pdf(let page) = location else { return .pdf(page: 0) }
        return .pdf(page: page)
    }

    public func location(for target: TOCTarget) async throws -> PageLocation {
        guard case .pdf(let page) = target else { return .pdf(page: 0) }
        return try await location(for: ReadingPosition.pdf(page: page))
    }

    public func status(for location: PageLocation) -> StatusInfo {
        guard case .pdf(let page) = location else { return StatusInfo(chapterTitle: nil, page: 1, pageCount: pageCount, bookProgress: nil) }
        // Depth-first order means the last entry starting at or before the page
        // is the deepest section the page belongs to.
        let chapter = tableOfContents.last { entry in
            if case .pdf(let start) = entry.target { return start <= page }
            return false
        }
        return StatusInfo(chapterTitle: chapter?.title, page: page + 1, pageCount: pageCount, bookProgress: nil)
    }
}
