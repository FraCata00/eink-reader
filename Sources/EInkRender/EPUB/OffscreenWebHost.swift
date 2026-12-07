import AppKit
import WebKit

/// A window that is never seen, to host the web views that lay out chapters.
///
/// Web views outside a window produce blank snapshots, and WebKit stops painting
/// windows it considers hidden, so the window is real, ordered in, fully
/// transparent, ignores the mouse, and sits behind everything.
@MainActor
public final class OffscreenWebHost {
    let window: NSWindow

    public init() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 1000),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 1)
        window.collectionBehavior = [.transient, .ignoresCycle, .stationary]
        window.hasShadow = false
        window.contentView = NSView(frame: window.contentLayoutRect)
        window.orderBack(nil)
    }

    func add(_ view: NSView) {
        window.contentView?.addSubview(view)
    }

    /// Grows the window so a web view of `size` fits inside it.
    func ensureFits(_ size: CGSize) {
        let frame = window.frame
        if frame.width < size.width || frame.height < size.height {
            window.setContentSize(NSSize(width: max(frame.width, size.width), height: max(frame.height, size.height)))
        }
    }

    deinit {
        MainActor.assumeIsolated { window.close() }
    }
}
