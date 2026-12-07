import Testing
import EInkKit
import EInkTestSupport
@testable import EInkRender

@Suite("Gray conversion")
struct GrayConversionTests {
    @Test("A CGImage round trip keeps every pixel")
    func roundTripPreservesPixels() {
        let source = gradient(width: 64, height: 8)
        let back = GrayImage(source.makeCGImage(), width: 64, height: 8)
        #expect(back == source)
    }

    @Test("Conversion scales to the requested size")
    func scalesToRequestedSize() {
        let back = GrayImage(uniform(40, width: 10, height: 10).makeCGImage(), width: 20, height: 5)
        #expect(back.width == 20 && back.height == 5)
        #expect(back.pixels.allSatisfy { abs(Int($0) - 40) <= 1 })
    }
}
