import Accelerate

/// How many tones the simulated panel can show.
public enum GrayLevels: Int, Codable, Sendable, CaseIterable {
    case two = 2
    case four = 4
    case sixteen = 16

    /// The distance between two adjacent levels on the 0…255 scale.
    public var step: Int { 255 / (rawValue - 1) }

    fileprivate var bitsPerPixel: Int {
        switch self {
        case .two: 1
        case .four: 2
        case .sixteen: 4
        }
    }
}

/// Reduces a page to the panel's gray levels with Floyd–Steinberg error diffusion.
public enum Ditherer {
    /// vImage packs the reduced image into 1, 2 or 4 bits per pixel and expands it
    /// back by bit replication (0xF → 0xFF), which lands exactly on multiples of
    /// `levels.step`, so the result is ready for the panel with no remapping.
    public static func dither(_ image: GrayImage, levels: GrayLevels) -> GrayImage {
        let width = image.width
        let height = image.height
        let packedRowBytes = (width * levels.bitsPerPixel + 7) / 8
        var packed = [UInt8](repeating: 0, count: packedRowBytes * height)
        var source = image.pixels
        var output = [UInt8](repeating: 0, count: width * height)

        source.withUnsafeMutableBytes { sourceBytes in
            packed.withUnsafeMutableBytes { packedBytes in
                output.withUnsafeMutableBytes { outputBytes in
                    var src = vImage_Buffer(
                        data: sourceBytes.baseAddress, height: vImagePixelCount(height),
                        width: vImagePixelCount(width), rowBytes: width)
                    var mid = vImage_Buffer(
                        data: packedBytes.baseAddress, height: vImagePixelCount(height),
                        width: vImagePixelCount(width), rowBytes: packedRowBytes)
                    var dst = vImage_Buffer(
                        data: outputBytes.baseAddress, height: vImagePixelCount(height),
                        width: vImagePixelCount(width), rowBytes: width)
                    reduce(&src, into: &mid, levels: levels)
                    expand(&mid, into: &dst, levels: levels)
                }
            }
        }
        return GrayImage(width: width, height: height, pixels: output)
    }

    private static func reduce(_ src: inout vImage_Buffer, into dst: inout vImage_Buffer, levels: GrayLevels) {
        let dither = Int32(kvImageConvert_DitherFloydSteinberg)
        let convert: (UnsafePointer<vImage_Buffer>, UnsafePointer<vImage_Buffer>, UnsafeMutableRawPointer?, Int32, vImage_Flags) -> vImage_Error
        switch levels {
        case .two: convert = vImageConvert_Planar8toPlanar1
        case .four: convert = vImageConvert_Planar8toPlanar2
        case .sixteen: convert = vImageConvert_Planar8toPlanar4
        }
        let size = convert(&src, &dst, nil, dither, vImage_Flags(kvImageGetTempBufferSize))
        let temp = size > 0 ? UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16) : nil
        defer { temp?.deallocate() }
        let error = convert(&src, &dst, temp, dither, vImage_Flags(kvImageNoFlags))
        precondition(error == kvImageNoError, "vImage reduction failed: \(error)")
    }

    private static func expand(_ src: inout vImage_Buffer, into dst: inout vImage_Buffer, levels: GrayLevels) {
        let error: vImage_Error
        switch levels {
        case .two: error = vImageConvert_Planar1toPlanar8(&src, &dst, vImage_Flags(kvImageNoFlags))
        case .four: error = vImageConvert_Planar2toPlanar8(&src, &dst, vImage_Flags(kvImageNoFlags))
        case .sixteen: error = vImageConvert_Planar4toPlanar8(&src, &dst, vImage_Flags(kvImageNoFlags))
        }
        precondition(error == kvImageNoError, "vImage expansion failed: \(error)")
    }
}
