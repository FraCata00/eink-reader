import CoreGraphics
import EInkKit
import Foundation

/// Draws PDF pages into gray bitmaps away from the main thread.
///
/// `CGPDFDocument` is immutable once opened, but Apple does not document it as
/// safe to draw from several threads at once, so renders are serialised.
final class PDFRenderer: @unchecked Sendable {
    private let document: CGPDFDocument
    private let lock = NSLock()

    init?(url: URL) {
        guard let document = CGPDFDocument(url as CFURL) else { return nil }
        self.document = document
    }

    var pageCount: Int { document.numberOfPages }

    /// Renders page `index` (0-based) fitted and centred in a white
    /// `width` × `height` bitmap.
    func render(page index: Int, width: Int, height: Int) -> CGImage? {
        lock.lock()
        defer { lock.unlock() }
        guard let page = document.page(at: index + 1) else { return nil }
        let canvas = GrayCanvas(width: width, height: height)
        let context = canvas.context
        let box = page.getBoxRect(.cropBox)
        let angle = CGFloat(page.rotationAngle % 360) * .pi / 180
        let quarterTurned = (page.rotationAngle / 90) % 2 != 0
        let shown = quarterTurned ? CGSize(width: box.height, height: box.width) : box.size
        // CGPDFPage.getDrawingTransform never scales up, so the fit is computed
        // here: small pages must still fill a large panel.
        let scale = min(CGFloat(width) / shown.width, CGFloat(height) / shown.height)
        context.saveGState()
        context.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) / 2)
        context.scaleBy(x: scale, y: scale)
        context.rotate(by: -angle)
        context.translateBy(x: -box.midX, y: -box.midY)
        context.clip(to: box)
        context.drawPDFPage(page)
        context.restoreGState()
        return canvas.image().makeCGImage()
    }
}
