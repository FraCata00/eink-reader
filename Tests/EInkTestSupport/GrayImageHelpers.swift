import EInkKit

/// A horizontal ramp from black on the left to white on the right.
public func gradient(width: Int, height: Int) -> GrayImage {
    var pixels = [UInt8](repeating: 0, count: width * height)
    for y in 0..<height {
        for x in 0..<width {
            pixels[y * width + x] = UInt8((x * 255) / max(width - 1, 1))
        }
    }
    return GrayImage(width: width, height: height, pixels: pixels)
}

public func uniform(_ value: UInt8, width: Int, height: Int) -> GrayImage {
    GrayImage(width: width, height: height, fill: value)
}
