import CoreGraphics
import Foundation
import Testing
import EInkKit
import EInkTestSupport
@testable import EInkRender

private let small = PageGeometry(viewSize: CGSize(width: 400, height: 300), backingScale: 1, pixelScale: 1, margin: 20)

private func darkPixels(_ image: GrayImage, in rect: CGRect, threshold: UInt8 = 128) -> Int {
    var count = 0
    for y in Int(rect.minY)..<Int(rect.maxY) {
        for x in Int(rect.minX)..<Int(rect.maxX) where image[x: x, y: y] < threshold { count += 1 }
    }
    return count
}

@Suite("Page composer")
struct PageComposerTests {
    @Test("The status line draws only inside the status band")
    func statusLineDrawsOnlyInStatusBand() {
        let status = StatusInfo(chapterTitle: "Chapter Three", page: 12, pageCount: 30, bookProgress: 0.37)
        let page = PageComposer.compose(content: nil, geometry: small, status: status, overlay: nil)
        #expect(page.width == 400 && page.height == 300)
        #expect(darkPixels(page, in: small.statusRect) > 0)
        #expect(darkPixels(page, in: CGRect(x: 0, y: 0, width: 400, height: small.statusRect.minY)) == 0)
    }

    @Test("Content is fitted into the content area and centred")
    func contentIsCentredAndFitted() {
        let black = GrayImage(width: 100, height: 100, fill: 0).makeCGImage()
        let page = PageComposer.compose(content: black, geometry: small, status: nil, overlay: nil)
        var minX = Int.max, maxX = Int.min, minY = Int.max, maxY = Int.min
        for y in 0..<page.height {
            for x in 0..<page.width where page[x: x, y: y] < 128 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        let rect = small.contentRect
        #expect(abs(Double(minX + maxX + 1) / 2 - rect.midX) <= 1)
        #expect(abs(Double(minY + maxY + 1) / 2 - rect.midY) <= 1)
        #expect(abs(Double(maxY - minY + 1) - rect.height) <= 1)
    }

    @Test("The selected contents row is drawn inverted")
    func selectedContentsRowIsInverted() {
        let entries = (1...3).map { FlatTOCEntry(title: "Chapter \($0)", depth: 0, target: .pdf(page: $0)) }
        let page = PageComposer.compose(
            content: nil, geometry: small, status: nil,
            overlay: .contents(entries: entries, page: 0, selected: 1, current: 0))
        let layout = ContentsLayout(geometry: small, entryCount: 3)
        let selected = layout.rowRect(1)
        let other = layout.rowRect(2)
        #expect(page[x: Int(selected.minX) + 2, y: Int(selected.midY)] < 64)
        #expect(page[x: Int(other.minX) + 2, y: Int(other.midY)] > 192)
    }

    @Test("Controls draw a bar with a rule along its bottom")
    func controlsBar() {
        let page = PageComposer.compose(content: nil, geometry: small, status: nil, overlay: .controls(title: "Book"))
        let bar = ControlsLayout(geometry: small).barRect
        #expect(darkPixels(page, in: CGRect(x: 0, y: bar.maxY - 2, width: 400, height: 2)) > 300)
        #expect(darkPixels(page, in: bar.insetBy(dx: 0, dy: 4)) > 0)   // labels
    }

    @Test("A message page shows its text")
    func messagePage() {
        let page = PageComposer.compose(
            content: nil, geometry: small, status: nil,
            overlay: .message(title: "Can't open this book", detail: "The file is missing."))
        #expect(darkPixels(page, in: CGRect(x: 0, y: 0, width: 400, height: 300)) > 0)
    }
}

@Suite("Still images")
struct EInkStillTests {
    @Test("White paper comes out in the paper colour")
    func paperColour() {
        let image = EInkStill.image(from: GrayImage(width: 8, height: 8, fill: 255), parameters: .faithful)
        let paper = PanelParameters.faithful.paperColor
        let rgb = image.rgbPixel(x: 3, y: 3)
        #expect(abs(Float(rgb.0) / 255 - paper.r) < 0.03)
        #expect(abs(Float(rgb.2) / 255 - paper.b) < 0.03)
    }
}

extension CGImage {
    func rgbPixel(x: Int, y: Int) -> (UInt8, UInt8, UInt8) {
        var bytes = [UInt8](repeating: 0, count: 4)
        let context = CGContext(
            data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.draw(self, in: CGRect(x: -x, y: -(height - 1 - y), width: width, height: height))
        return (bytes[0], bytes[1], bytes[2])
    }
}
