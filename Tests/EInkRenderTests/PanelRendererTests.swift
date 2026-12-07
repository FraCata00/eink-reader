import CoreGraphics
import Metal
import Testing
import EInkKit
import EInkTestSupport
@testable import EInkRender

@Suite("Panel renderer")
@MainActor
struct PanelRendererTests {
    func makeRenderer(size: Int, parameters: PanelParameters = .faithful) throws -> PanelRenderer {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let renderer = try PanelRenderer(device: device)
        let geometry = PageGeometry(viewSize: CGSize(width: size, height: size), backingScale: 1, pixelScale: 1, margin: 0)
        renderer.configure(geometry: geometry, drawableSize: (size, size), parameters: parameters)
        return renderer
    }

    @Test("Every frame matches the CPU model", arguments: [PanelParameters.faithful, .pronounced])
    func matchesCPUModel(parameters: PanelParameters) async throws {
        let renderer = try makeRenderer(size: 16, parameters: parameters)
        var model = PanelModel(width: 16, height: 16, parameters: parameters)
        var generator = SplitMix64(seed: 3)
        for kind in [RefreshKind.full, .partial, .partial, .partial, .full, .partial] {
            let page = Ditherer.dither(randomImage(16, 16, using: &generator), levels: parameters.grayLevels)
            let expected = model.refresh(to: page, kind: kind)
            renderer.beginRefresh(to: page, kind: kind)
            for (index, step) in kind.frames.enumerated() {
                let gpu = await renderer.frameValues(step.frame)
                #expect(gpu.count == 256)
                #expect(zip(gpu, expected[index]).allSatisfy { abs($0 - $1) < 0.002 }, "frame \(index) of \(kind)")
            }
        }
    }

    @Test("Resizing resets the panel to blank paper")
    func resizeResetsToWhite() async throws {
        let renderer = try makeRenderer(size: 16)
        renderer.beginRefresh(to: GrayImage(width: 16, height: 16, fill: 0), kind: .full)
        #expect(await renderer.frameValues(.settled).allSatisfy { $0 == 0 })
        let bigger = PageGeometry(viewSize: CGSize(width: 32, height: 32), backingScale: 1, pixelScale: 1, margin: 0)
        renderer.configure(geometry: bigger, drawableSize: (32, 32), parameters: .faithful)
        let values = await renderer.frameValues(.settled)
        #expect(values.count == 1024 && values.allSatisfy { $0 == 1 })
    }

    @Test("Changing only parameters keeps what the panel shows")
    func parameterChangeKeepsState() async throws {
        let renderer = try makeRenderer(size: 8)
        renderer.beginRefresh(to: GrayImage(width: 8, height: 8, fill: 0), kind: .full)
        let geometry = PageGeometry(viewSize: CGSize(width: 8, height: 8), backingScale: 1, pixelScale: 1, margin: 0)
        var warmer = PanelParameters.faithful
        warmer.paperTone = 1
        renderer.configure(geometry: geometry, drawableSize: (8, 8), parameters: warmer)
        #expect(await renderer.frameValues(.settled).allSatisfy { $0 == 0 })
    }

    @Test("Presented colours are ink and paper")
    func presentedColours() async throws {
        let renderer = try makeRenderer(size: 8)
        var page = GrayImage(width: 8, height: 8, fill: 255)
        page[x: 0, y: 0] = 0
        renderer.beginRefresh(to: page, kind: .full)
        let pixels = await renderer.presentedPixels(.settled)   // BGRA
        let paper = PanelParameters.faithful.paperColor
        let ink = PanelParameters.faithful.inkColor
        let grain = PanelParameters.faithful.grain
        #expect(abs(Float(pixels[2]) / 255 - ink.r) <= grain / 2 + 0.01)
        #expect(abs(Float(pixels[4 * 9 + 2]) / 255 - paper.r) <= grain / 2 + 0.01)
    }

    @Test("In dark mode the GPU shows light ink on dark paper")
    func presentedDarkColours() async throws {
        var parameters = PanelParameters.faithful
        parameters.isDark = true
        let renderer = try makeRenderer(size: 8, parameters: parameters)
        var page = GrayImage(width: 8, height: 8, fill: 255)
        page[x: 0, y: 0] = 0
        renderer.beginRefresh(to: page, kind: .full)
        let pixels = await renderer.presentedPixels(.settled)   // BGRA
        #expect(abs(Float(pixels[2]) / 255 - parameters.inkColor.r) <= parameters.grain / 2 + 0.01)
        #expect(abs(Float(pixels[4 * 9 + 2]) / 255 - parameters.paperColor.r) <= parameters.grain / 2 + 0.01)
        #expect(pixels[2] > pixels[4 * 9 + 2])
    }
}
