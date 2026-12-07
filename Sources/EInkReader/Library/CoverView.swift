import AppKit
import EInkKit
import EInkRender
import SwiftUI

/// A book cover rendered as e-ink: dithered, on paper, with grain. Rendered once
/// per size and preset and kept on disk.
struct CoverView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.displayScale) private var displayScale
    let record: BookRecord
    let size: CGSize
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Rectangle().fill(PaperStyle.paper)
            if let image {
                Image(nsImage: image).resizable().interpolation(.none)
            }
        }
        .frame(width: size.width, height: size.height)
        .overlay(Rectangle().stroke(PaperStyle.ink.opacity(0.35), lineWidth: 1))
        .task(id: cacheKey) { image = await render() }
    }

    private var pixelSize: (width: Int, height: Int) {
        (Int(size.width * displayScale), Int(size.height * displayScale))
    }

    private var cacheKey: String {
        "\(record.id.rawValue)-\(pixelSize.width)x\(pixelSize.height)-\(model.settings.preset.rawValue)"
    }

    private func render() async -> NSImage? {
        let file = model.coverCacheDirectory.appendingPathComponent(cacheKey + ".png")
        if let cached = NSImage(contentsOf: file) { return cached }
        let parameters = model.settings.panel
        let gray = await CoverRenderer.cover(for: record, coverImage: model.coverImage(for: record.id), size: pixelSize)
        let still = await Task.detached(priority: .utility) { EInkStill.image(from: gray, parameters: parameters) }.value
        let bitmap = NSBitmapImageRep(cgImage: still)
        if let png = bitmap.representation(using: .png, properties: [:]) { try? png.write(to: file) }
        return NSImage(cgImage: still, size: size)
    }
}
