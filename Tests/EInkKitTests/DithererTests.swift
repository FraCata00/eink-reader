import Testing
import EInkTestSupport
@testable import EInkKit

@Suite("Ditherer")
struct DithererTests {
    @Test("Output only uses the panel's gray levels", arguments: GrayLevels.allCases)
    func outputOnlyUsesPanelLevels(levels: GrayLevels) {
        let out = Ditherer.dither(gradient(width: 256, height: 32), levels: levels)
        #expect(out.pixels.allSatisfy { Int($0) % levels.step == 0 })
    }

    @Test("Dithering preserves the mean tone within 1 %", arguments: GrayLevels.allCases)
    func preservesMeanTone(levels: GrayLevels) {
        let source = gradient(width: 256, height: 64)
        #expect(abs(Ditherer.dither(source, levels: levels).mean - source.mean) < 2.6)
    }

    @Test("Mid gray at one bit is half white pixels")
    func midGrayAtOneBitIsHalfWhite() {
        let out = Ditherer.dither(uniform(128, width: 64, height: 64), levels: .two)
        let white = out.pixels.filter { $0 == 255 }.count
        #expect(abs(Double(white) / 4096 - 0.5) < 0.03)
    }

    @Test("A tone that already is a panel level is left alone")
    func exactLevelsAreUntouched() {
        let source = uniform(170, width: 16, height: 16)
        #expect(Ditherer.dither(source, levels: .sixteen) == source)
    }
}
