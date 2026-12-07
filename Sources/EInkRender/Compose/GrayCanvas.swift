import AppKit
import CoreGraphics
import CoreText
import EInkKit

/// An 8-bit gray drawing surface addressed in top-left coordinates.
///
/// The bitmap context keeps CoreGraphics' bottom-left origin so images and
/// CoreText draw the right way up; every rectangle is converted at the boundary.
final class GrayCanvas {
    let width: Int
    let height: Int
    private(set) var pixels: [UInt8]
    let context: CGContext

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
        pixels = [UInt8](repeating: 255, count: width * height)
        context = pixels.withUnsafeMutableBytes { buffer in
            CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        }
        context.interpolationQuality = .high
    }

    func image() -> GrayImage {
        // Read back through the context's own buffer: the array was only borrowed
        // while the context was created.
        let data = context.data!.assumingMemoryBound(to: UInt8.self)
        return GrayImage(width: width, height: height, pixels: Array(UnsafeBufferPointer(start: data, count: width * height)))
    }

    func flipped(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: CGFloat(height) - rect.maxY, width: rect.width, height: rect.height)
    }

    func fill(_ rect: CGRect, gray: CGFloat) {
        context.setFillColor(gray: gray, alpha: 1)
        context.fill(flipped(rect))
    }

    func stroke(_ rect: CGRect, gray: CGFloat, width lineWidth: CGFloat) {
        context.setStrokeColor(gray: gray, alpha: 1)
        context.setLineWidth(lineWidth)
        context.stroke(flipped(rect).insetBy(dx: lineWidth / 2, dy: lineWidth / 2))
    }

    /// Draws `image` fitted into `rect`, preserving its aspect ratio, centred.
    func draw(_ image: CGImage, fittedIn rect: CGRect) {
        let scale = min(rect.width / CGFloat(image.width), rect.height / CGFloat(image.height))
        let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        let target = CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
        context.draw(image, in: flipped(target))
    }

    enum Alignment { case left, center, right }

    /// Splits `string` into at most `maxLines` lines no wider than `width`,
    /// breaking between words. Text left over ends the last line with "…".
    static func wrappedLines(_ string: String, font: CTFont, width: CGFloat, maxLines: Int) -> [String] {
        let attributes: [NSAttributedString.Key: Any] = [NSAttributedString.Key(kCTFontAttributeName as String): font]
        func fits(_ text: String) -> Bool {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
            return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) <= width
        }
        var lines: [String] = []
        var words = string.split(separator: " ").map(String.init)
        while !words.isEmpty, lines.count < maxLines {
            var line = words.removeFirst()
            while let next = words.first, fits(line + " " + next) {
                line += " " + words.removeFirst()
            }
            lines.append(line)
        }
        if !words.isEmpty, var last = lines.popLast() {
            // Drop words until the ellipsis fits; a single overlong word is
            // left for `text` to truncate by characters.
            while last.contains(" "), !fits(last + "…") {
                last = String(last[..<last.lastIndex(of: " ")!])
            }
            lines.append(last + "…")
        }
        return lines
    }

    /// One line of text, vertically centred in `rect`, truncated with "…".
    func text(
        _ string: String, font: CTFont, gray: CGFloat, in rect: CGRect,
        alignment: Alignment = .left, maxWidth: CGFloat? = nil
    ) {
        guard !string.isEmpty else { return }
        let colour = CGColor(gray: gray, alpha: 1)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): colour,
        ]
        var line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
        let limit = Double(min(maxWidth ?? rect.width, rect.width))
        if CTLineGetTypographicBounds(line, nil, nil, nil) > limit {
            let ellipsis = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attributes))
            line = CTLineCreateTruncatedLine(line, limit, .end, ellipsis) ?? line
        }
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
        let x: CGFloat
        switch alignment {
        case .left: x = rect.minX
        case .center: x = rect.midX - width / 2
        case .right: x = rect.maxX - width
        }
        let baselineFromTop = rect.midY + (ascent - descent) / 2
        context.textPosition = CGPoint(x: x, y: CGFloat(height) - baselineFromTop)
        CTLineDraw(line, context)
    }
}

enum Fonts {
    static func serif(_ size: CGFloat, weight: NSFont.Weight = .regular) -> CTFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        let descriptor = base.fontDescriptor.withDesign(.serif) ?? base.fontDescriptor
        return (NSFont(descriptor: descriptor, size: size) ?? base) as CTFont
    }
}
