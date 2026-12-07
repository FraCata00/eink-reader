import CoreGraphics
import EInkKit
import Foundation

/// A single e-ink-looking picture, for places that show a page without
/// refreshes, like the library's covers.
public enum EInkStill {
    public static func image(from page: GrayImage, parameters: PanelParameters, seed: UInt64 = 1) -> CGImage {
        let dithered = Ditherer.dither(page, levels: parameters.grayLevels)
        let grain = GrainTexture.make(width: page.width, height: page.height, seed: seed)
        var rgb = [UInt8](repeating: 255, count: page.width * page.height * 4)
        for i in 0..<dithered.pixels.count {
            let colour = PanelMath.colour(
                value: Float(dithered.pixels[i]) / 255, noise: Float(grain.pixels[i]) / 255, parameters: parameters)
            rgb[i * 4] = UInt8((colour.r * 255).rounded())
            rgb[i * 4 + 1] = UInt8((colour.g * 255).rounded())
            rgb[i * 4 + 2] = UInt8((colour.b * 255).rounded())
        }
        let provider = CGDataProvider(data: Data(rgb) as CFData)!
        return CGImage(
            width: page.width, height: page.height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: page.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }
}
