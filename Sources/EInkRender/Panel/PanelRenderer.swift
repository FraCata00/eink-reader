import EInkKit
import Metal

public enum PanelRendererError: Error {
    case shaderCompilation(String)
    case noCommandQueue
}

/// The panel on the GPU: keeps what the panel shows (the current and previous
/// page and their ghosts) and draws refresh frames from it.
///
/// Pages arrive already dithered, so the GPU does no image processing beyond a
/// handful of arithmetic per pixel; drawing a frame costs well under a
/// millisecond even at 2880×1800.
@MainActor
public final class PanelRenderer {
    public let device: MTLDevice
    public let commandQueue: MTLCommandQueue
    private let residuePipeline: MTLComputePipelineState
    private let presentPipeline: MTLRenderPipelineState
    private let valuesPipeline: MTLRenderPipelineState

    private var targets: [MTLTexture] = []
    private var residues: [MTLTexture] = []
    private var grain: MTLTexture?
    /// Index of the current page in `targets` and of its ghost in `residues`.
    private var current = 0
    private var parameters = PanelParameters.faithful
    private var partial = false
    private var panelSize = (width: 0, height: 0)
    private var drawableSize = (width: 0, height: 0)
    /// The last command buffer handed out or committed, frames and ghost passes
    /// alike. The queue runs them in order, so waiting on it waits on all.
    private var lastCommitted: MTLCommandBuffer?
    static let grainTile = 256

    public init(device: MTLDevice) throws {
        self.device = device
        guard let queue = device.makeCommandQueue() else { throw PanelRendererError.noCommandQueue }
        commandQueue = queue
        let library: MTLLibrary
        do {
            library = try device.makeLibrary(source: PanelShaderSource.source, options: nil)
        } catch {
            throw PanelRendererError.shaderCompilation(String(describing: error))
        }
        func function(_ name: String) throws -> MTLFunction {
            guard let function = library.makeFunction(name: name) else { throw PanelRendererError.shaderCompilation("missing \(name)") }
            return function
        }
        residuePipeline = try device.makeComputePipelineState(function: try function("updateResidue"))
        func renderPipeline(_ fragment: String, _ format: MTLPixelFormat) throws -> MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = try function("fullScreen")
            descriptor.fragmentFunction = try function(fragment)
            descriptor.colorAttachments[0].pixelFormat = format
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }
        presentPipeline = try renderPipeline("present", .bgra8Unorm)
        valuesPipeline = try renderPipeline("values", .r32Float)
    }

    /// Prepares the panel for a window. A change of panel or drawable size
    /// reallocates everything and resets the panel to blank paper; a change of
    /// parameters alone keeps what is on screen.
    public func configure(geometry: PageGeometry, drawableSize: (width: Int, height: Int), parameters: PanelParameters) {
        self.parameters = parameters
        if geometry.panelWidth != panelSize.width || geometry.panelHeight != panelSize.height || targets.isEmpty {
            panelSize = (geometry.panelWidth, geometry.panelHeight)
            targets = (0..<2).map { _ in makeTexture(.r8Unorm, panelSize, fill: 255, bytesPerPixel: 1) }
            residues = (0..<2).map { _ in makeTexture(.r16Float, panelSize, fill: 0, bytesPerPixel: 2) }
            current = 0
            partial = false
        }
        self.drawableSize = drawableSize
        if grain == nil {
            // A small tile repeated across the screen: random noise does not
            // visibly repeat, and a full-screen texture would cost megabytes.
            let noise = GrainTexture.make(width: Self.grainTile, height: Self.grainTile, seed: 1)
            let texture = makeTexture(.r8Unorm, (noise.width, noise.height), fill: 0, bytesPerPixel: 1)
            upload(noise.pixels, to: texture, bytesPerRow: noise.width)
            grain = texture
        }
    }

    /// Makes `page` the panel's new target and works out the ghost it leaves.
    public func beginRefresh(to page: GrayImage, kind: RefreshKind) {
        precondition(page.width == panelSize.width && page.height == panelSize.height, "page size must match the panel")
        // Pages upload with a CPU copy into a texture the last GPU work (a frame,
        // or the previous ghost pass when no frame was drawn, as in an occluded
        // window) may still be reading; that work takes well under a
        // millisecond, so waiting is free.
        lastCommitted?.waitUntilCompleted()
        current ^= 1
        partial = kind == .partial
        upload(page.pixels, to: targets[current], bytesPerRow: page.width)

        guard let buffer = commandQueue.makeCommandBuffer(), let encoder = buffer.makeComputeCommandEncoder() else { return }
        encoder.setComputePipelineState(residuePipeline)
        bindPanel(encoder.setTexture)
        var params = uniforms(frame: .settled)
        encoder.setBytes(&params, length: MemoryLayout<Uniforms>.stride, index: 0)
        let width = residuePipeline.threadExecutionWidth
        let threads = MTLSize(width: width, height: max(1, residuePipeline.maxTotalThreadsPerThreadgroup / width), depth: 1)
        encoder.dispatchThreads(MTLSize(width: panelSize.width, height: panelSize.height, depth: 1), threadsPerThreadgroup: threads)
        encoder.endEncoding()
        // Same queue as the frames, so the ghost is ready before any frame reads it.
        buffer.commit()
        lastCommitted = buffer
    }

    /// A command buffer for drawing frames. Use this rather than the queue
    /// directly, so the next refresh can wait for the frame to finish.
    public func makeFrameCommandBuffer() -> MTLCommandBuffer? {
        let buffer = commandQueue.makeCommandBuffer()
        lastCommitted = buffer
        return buffer
    }

    /// Draws one frame into a `bgra8Unorm` drawable texture.
    public func encode(_ frame: RefreshFrame, to texture: MTLTexture, in commandBuffer: MTLCommandBuffer) {
        guard let grain else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(presentPipeline)
        bindPanel(encoder.setFragmentTexture)
        encoder.setFragmentTexture(grain, index: 4)
        var params = uniforms(frame: frame)
        encoder.setFragmentBytes(&params, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    // MARK: Test hooks

    /// The panel tones of `frame`, before colouring, row by row.
    func frameValues(_ frame: RefreshFrame) async -> [Float] {
        let texture = makeTexture(.r32Float, panelSize, fill: nil, bytesPerPixel: 4, renderTarget: true)
        guard let buffer = commandQueue.makeCommandBuffer() else { return [] }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return [] }
        encoder.setRenderPipelineState(valuesPipeline)
        bindPanel(encoder.setFragmentTexture)
        var params = uniforms(frame: frame)
        encoder.setFragmentBytes(&params, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        await commit(buffer)
        var values = [Float](repeating: 0, count: panelSize.width * panelSize.height)
        texture.getBytes(&values, bytesPerRow: panelSize.width * 4, from: MTLRegionMake2D(0, 0, panelSize.width, panelSize.height), mipmapLevel: 0)
        return values
    }

    /// The presented BGRA bytes of `frame` at the drawable size.
    func presentedPixels(_ frame: RefreshFrame) async -> [UInt8] {
        let texture = makeTexture(.bgra8Unorm, drawableSize, fill: nil, bytesPerPixel: 4, renderTarget: true)
        guard let buffer = makeFrameCommandBuffer() else { return [] }
        encode(frame, to: texture, in: buffer)
        await commit(buffer)
        var pixels = [UInt8](repeating: 0, count: drawableSize.width * drawableSize.height * 4)
        texture.getBytes(&pixels, bytesPerRow: drawableSize.width * 4, from: MTLRegionMake2D(0, 0, drawableSize.width, drawableSize.height), mipmapLevel: 0)
        return pixels
    }

    // MARK: Plumbing

    private struct Uniforms {
        var ghostStrength: Float
        var ghostDecay: Float
        var ghostCap: Float
        var grain: Float
        var ink: SIMD4<Float>
        var paper: SIMD4<Float>
        var pixelScale: UInt32
        var frame: UInt32
        var partial: UInt32
        var padding: UInt32 = 0
    }

    private func uniforms(frame: RefreshFrame) -> Uniforms {
        let ink = parameters.inkColor
        let paper = parameters.paperColor
        let code: UInt32 = switch frame {
        case .flickerInverse: 0
        case .approach: 1
        case .settled: 2
        case .solidBlack: 3
        case .solidWhite: 4
        }
        return Uniforms(
            ghostStrength: parameters.ghostStrength, ghostDecay: parameters.ghostDecay,
            ghostCap: parameters.ghostCap, grain: parameters.grain,
            ink: SIMD4(ink.r, ink.g, ink.b, 1), paper: SIMD4(paper.r, paper.g, paper.b, 1),
            pixelScale: UInt32(max(parameters.pixelScale, 1)), frame: code, partial: partial ? 1 : 0)
    }

    private func bindPanel(_ bind: (MTLTexture?, Int) -> Void) {
        bind(targets[current ^ 1], 0)
        bind(targets[current], 1)
        bind(residues[current ^ 1], 2)
        bind(residues[current], 3)
    }

    private func makeTexture(
        _ format: MTLPixelFormat, _ size: (width: Int, height: Int), fill: UInt8?, bytesPerPixel: Int, renderTarget: Bool = false
    ) -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: max(size.width, 1), height: max(size.height, 1), mipmapped: false)
        descriptor.usage = renderTarget ? [.renderTarget, .shaderRead] : [.shaderRead, .shaderWrite]
        // Unified memory: shared storage lets pages upload with a plain copy.
        descriptor.storageMode = .shared
        let texture = device.makeTexture(descriptor: descriptor)!
        if let fill {
            let bytes = [UInt8](repeating: fill, count: texture.width * texture.height * bytesPerPixel)
            upload(bytes, to: texture, bytesPerRow: texture.width * bytesPerPixel)
        }
        return texture
    }

    private func upload(_ bytes: [UInt8], to texture: MTLTexture, bytesPerRow: Int) {
        bytes.withUnsafeBytes { buffer in
            texture.replace(
                region: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0,
                withBytes: buffer.baseAddress!, bytesPerRow: bytesPerRow)
        }
    }

    private func commit(_ buffer: MTLCommandBuffer) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            buffer.addCompletedHandler { _ in continuation.resume() }
            buffer.commit()
        }
    }
}
