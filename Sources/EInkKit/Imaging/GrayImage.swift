/// An 8-bit grayscale bitmap: `0` is ink black, `255` is paper white.
///
/// Rows are stored top to bottom with no padding, so the row stride always equals
/// `width`. Every stage of the pipeline (composition, dithering, upload to the
/// GPU) agrees on this layout, which keeps conversions to plain memory copies.
public struct GrayImage: Sendable, Equatable {
    public let width: Int
    public let height: Int
    public var pixels: [UInt8]

    public init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(width > 0 && height > 0, "a gray image needs a positive size")
        precondition(pixels.count == width * height, "pixel count must equal width × height")
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    public init(width: Int, height: Int, fill: UInt8) {
        self.init(width: width, height: height, pixels: [UInt8](repeating: fill, count: width * height))
    }

    public subscript(x x: Int, y y: Int) -> UInt8 {
        get { pixels[y * width + x] }
        set { pixels[y * width + x] = newValue }
    }

    /// The average tone, 0…255.
    public var mean: Double {
        let total = pixels.reduce(into: 0) { $0 += Int($1) }
        return Double(total) / Double(pixels.count)
    }
}
