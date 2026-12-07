/// Static paper grain: uniform noise from a fixed seed.
///
/// The seed is fixed so the grain is part of the "paper" and never crawls between
/// frames or launches; real e-paper has a texture, not noise.
public enum GrainTexture {
    public static func make(width: Int, height: Int, seed: UInt64) -> GrayImage {
        var generator = SplitMix64(seed: seed)
        var pixels = [UInt8](repeating: 0, count: width * height)
        var index = 0
        while index < pixels.count {
            var value = generator.next()
            for _ in 0..<8 where index < pixels.count {
                pixels[index] = UInt8(truncatingIfNeeded: value)
                value >>= 8
                index += 1
            }
        }
        return GrayImage(width: width, height: height, pixels: pixels)
    }
}

/// A small, fast, reproducible generator; quality is ample for visual noise.
public struct SplitMix64: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) { state = seed }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
