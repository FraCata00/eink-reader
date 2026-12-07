import Testing
@testable import EInkKit

@Suite("Gray image")
struct GrayImageTests {
    @Test("Filling and writing through the subscript")
    func fillAndSubscript() {
        var image = GrayImage(width: 3, height: 2, fill: 255)
        image[x: 2, y: 1] = 0
        #expect(image.pixels == [255, 255, 255, 255, 255, 0])
        #expect(image[x: 2, y: 1] == 0)
    }

    @Test("Mean tone of the pixels")
    func mean() {
        #expect(GrayImage(width: 2, height: 1, pixels: [0, 255]).mean == 127.5)
    }
}
