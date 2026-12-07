import CoreGraphics
import EInkKit
import Foundation
import ImageIO

public enum CoverRenderer {
    /// A gray cover for the library: the EPUB's cover image, else a PDF's first
    /// page, else a typographic cover. Never fails; a library tile always shows
    /// something.
    public static func cover(for record: BookRecord, epub: EPUBBook?, size: (width: Int, height: Int)) async -> GrayImage {
        await Task.detached(priority: .utility) {
            if let url = epub?.coverURL, let image = loadImage(url) {
                let canvas = GrayCanvas(width: size.width, height: size.height)
                canvas.draw(image, fittedIn: CGRect(x: 0, y: 0, width: size.width, height: size.height))
                return canvas.image()
            }
            if record.format == .pdf, let renderer = PDFRenderer(url: record.url),
               let page = renderer.render(page: 0, width: size.width, height: size.height) {
                return GrayImage(page, width: size.width, height: size.height)
            }
            return typographic(title: record.title, author: record.author, size: size)
        }.value
    }

    private static func loadImage(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    static func typographic(title: String, author: String?, size: (width: Int, height: Int)) -> GrayImage {
        let canvas = GrayCanvas(width: size.width, height: size.height)
        let w = CGFloat(size.width)
        let h = CGFloat(size.height)
        let unit = w / 100
        canvas.stroke(CGRect(x: 4 * unit, y: 4 * unit, width: w - 8 * unit, height: h - 8 * unit), gray: 0, width: max(1, unit))
        canvas.stroke(CGRect(x: 6 * unit, y: 6 * unit, width: w - 12 * unit, height: h - 12 * unit), gray: 0, width: max(1, unit / 2))
        canvas.text(title, font: Fonts.serif(11 * unit, weight: .semibold), gray: 0, in: CGRect(x: 10 * unit, y: h * 0.32, width: w - 20 * unit, height: 16 * unit), alignment: .center)
        if let author {
            canvas.text(author, font: Fonts.serif(7 * unit), gray: 0.25, in: CGRect(x: 10 * unit, y: h * 0.32 + 18 * unit, width: w - 20 * unit, height: 10 * unit), alignment: .center)
        }
        return canvas.image()
    }
}
