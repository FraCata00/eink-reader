import CoreGraphics
import Foundation

/// Builds small PDFs for tests: pages of drawn shapes, an optional outline, an
/// optional password.
public enum PDFFixture {
    /// `pages` letter-size pages, each with a black bar whose width grows with the
    /// page index, and an outline whose entries point at `outline` pages.
    public static func make(pages: Int, outline: [(title: String, page: Int)] = [], password: String? = nil) throws -> URL {
        let url = temporaryDirectory().appendingPathComponent("fixture.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        var info: [CFString: Any] = [kCGPDFContextTitle: "Fixture PDF"]
        if let password {
            info[kCGPDFContextUserPassword] = password
            info[kCGPDFContextOwnerPassword] = password
        }
        guard let context = CGContext(url as CFURL, mediaBox: &box, info as CFDictionary) else {
            throw CocoaError(.fileWriteUnknown)
        }
        for index in 0..<pages {
            context.beginPDFPage(nil)
            context.setFillColor(gray: 0, alpha: 1)
            context.fill(CGRect(x: 72, y: 600, width: 100 + CGFloat(index) * 50, height: 40))
            context.endPDFPage()
        }
        // PDFKit keeps an outline set on a PDFDocument in memory but does not
        // write it out, so the outline goes in through CoreGraphics.
        if !outline.isEmpty {
            let children: [[String: Any]] = outline.map {
                [kCGPDFOutlineTitle as String: $0.title, kCGPDFOutlineDestination as String: $0.page + 1]
            }
            CGPDFContextSetOutline(context, [kCGPDFOutlineChildren as String: children] as CFDictionary)
        }
        context.closePDF()
        return url
    }
}
