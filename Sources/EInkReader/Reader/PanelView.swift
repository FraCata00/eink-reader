import AppKit
import EInkKit
import EInkRender
import Metal
import QuartzCore

/// The simulated panel on screen: a Metal layer that is redrawn only when a
/// refresh frame is presented, plus the view's input, forwarded to the
/// controller in panel coordinates.
@MainActor
final class PanelView: NSView {
    weak var controller: ReaderController?
    private(set) var metalLayer = CAMetalLayer()
    private var enteredFullScreen = false
    private var trackingArea: NSTrackingArea?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func makeBackingLayer() -> CALayer {
        metalLayer.pixelFormat = .bgra8Unorm
        // The shader writes sRGB-encoded values; tagging the layer avoids a
        // second, wrong conversion.
        metalLayer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metalLayer.framebufferOnly = true
        metalLayer.isOpaque = true
        metalLayer.presentsWithTransaction = false
        // Frames are drawn a handful at a time, never continuously; double
        // buffering is plenty and saves a full-screen surface.
        metalLayer.maximumDrawableCount = 2
        return metalLayer
    }

    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { false }

    var backingScale: CGFloat { window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2 }

    var drawableSize: (width: Int, height: Int) {
        (Int((bounds.width * backingScale).rounded(.down)), Int((bounds.height * backingScale).rounded(.down)))
    }

    func attach(device: MTLDevice) {
        metalLayer.device = device
        syncDrawable()
    }

    /// Draws one refresh frame and puts it on screen.
    func present(_ frame: RefreshFrame, with renderer: PanelRenderer) {
        guard let drawable = metalLayer.nextDrawable(), let buffer = renderer.makeFrameCommandBuffer() else { return }
        renderer.encode(frame, to: drawable.texture, in: buffer)
        buffer.present(drawable)
        buffer.commit()
    }

    private func syncDrawable() {
        metalLayer.contentsScale = backingScale
        let size = drawableSize
        metalLayer.drawableSize = CGSize(width: max(size.width, 1), height: max(size.height, 1))
    }

    // MARK: Geometry changes

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        syncDrawable()
        controller?.viewGeometryChanged()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        syncDrawable()
        controller?.viewGeometryChanged()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        // The panel runs under the title bar, so full screen shows paper edge to
        // edge instead of a dark strip where the title bar would be.
        window.styleMask.insert(.fullSizeContentView)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = .black
        window.makeFirstResponder(self)
        window.acceptsMouseMovedEvents = true
        syncDrawable()
        controller?.viewGeometryChanged()
        // Reading starts in full screen, once; leaving it afterwards is the
        // reader's choice.
        if !enteredFullScreen {
            enteredFullScreen = true
            DispatchQueue.main.async { [weak window] in
                guard let window, !window.styleMask.contains(.fullScreen) else { return }
                window.toggleFullScreen(nil)
            }
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    // MARK: Input

    /// A point in the view, in panel pixels from the top-left corner.
    func panelPoint(_ event: NSEvent, pixelScale: Int) -> CGPoint {
        let point = convert(event.locationInWindow, from: nil)
        let ppp = backingScale / CGFloat(max(pixelScale, 1))
        return CGPoint(x: point.x * ppp, y: (bounds.height - point.y) * ppp)
    }

    override func keyDown(with event: NSEvent) {
        if controller?.handleKey(event) != true { super.keyDown(with: event) }
    }

    override func mouseDown(with event: NSEvent) {
        controller?.handleClick(event)
    }

    override func mouseMoved(with event: NSEvent) {
        controller?.handleMouseMoved(event)
    }

    override func scrollWheel(with event: NSEvent) {
        controller?.handleScroll(event)
    }
}
