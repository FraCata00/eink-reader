import EInkKit

infix operator ≈ : ComparisonPrecedence

/// Equality within 1e-5, for values that went through Float arithmetic.
public func ≈ (lhs: Float, rhs: Float) -> Bool { abs(lhs - rhs) < 1e-5 }

public func ≈ (lhs: [Float], rhs: [Float]) -> Bool {
    lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { $0 ≈ $1 }
}

/// A reproducible random page, for comparing implementations pixel by pixel.
public func randomImage(_ width: Int, _ height: Int, using generator: inout SplitMix64) -> GrayImage {
    GrayImage(width: width, height: height, pixels: (0..<(width * height)).map { _ in UInt8.random(in: 0...255, using: &generator) })
}
