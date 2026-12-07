import AppKit
import EInkKit
import WebKit

public enum EPUBPaginatorError: Error, Equatable {
    case loadFailed(String)
    case script(String)
    case snapshotFailed
}

/// Lays out EPUB chapters in a small pool of offscreen web views.
///
/// Two views: the chapter being read and its neighbour, so crossing a chapter
/// boundary never waits for a load. Each loaded chapter keeps its layout until
/// the page size or typography changes.
@MainActor
public final class EPUBPaginator {
    private final class Slot {
        let webView: WKWebView
        var spineIndex: Int?
        var generation = -1
        var pageCount = 1
        var totalLength = 0
        var lastUsed = 0
        init(webView: WKWebView) { self.webView = webView }
    }

    private let host: OffscreenWebHost
    private let book: EPUBBook
    private let slots: [Slot]
    private let navigation = NavigationWaiter()
    private var pageSize = CGSize(width: 600, height: 800)
    private var typography = Typography()
    private var generation = 0
    private var clock = 0
    private var cachedCounts: [Int: Int] = [:]
    private var cachedLengths: [Int: Int] = [:]

    static let script: String = {
        // SwiftPM's `Bundle.module` looks for the resource bundle at the root of
        // the .app, where code signing does not allow files, and otherwise at a
        // path on the build machine. The app ships it in Contents/Resources, so
        // look there first; `Bundle.module` remains for tests.
        let shipped = Bundle.main.resourceURL?
            .appendingPathComponent("EInkReader_EInkRender.bundle")
            .appendingPathComponent("pagination.js")
        let url = shipped.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
            ?? Bundle.module.url(forResource: "pagination", withExtension: "js")
        guard let url, let source = try? String(contentsOf: url, encoding: .utf8) else {
            fatalError("pagination.js is missing from the EInkRender bundle")
        }
        return source
    }()

    init(host: OffscreenWebHost, book: EPUBBook) {
        self.host = host
        self.book = book
        slots = (0..<2).map { _ in
            let configuration = WKWebViewConfiguration()
            configuration.suppressesIncrementalRendering = true
            configuration.userContentController.addUserScript(
                WKUserScript(source: Self.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
            let webView = WKWebView(frame: .zero, configuration: configuration)
            webView.setValue(false, forKey: "drawsBackground")
            host.add(webView)
            return Slot(webView: webView)
        }
        for slot in slots { slot.webView.navigationDelegate = navigation }
    }

    /// Page size in points: one CSS pixel per point, so font sizes are physical.
    func configure(pageSizePoints: CGSize, typography: Typography) {
        guard pageSizePoints != pageSize || typography != self.typography || generation == 0 else { return }
        pageSize = CGSize(width: pageSizePoints.width.rounded(.down), height: pageSizePoints.height.rounded(.down))
        self.typography = typography
        generation += 1
        cachedCounts = [:]
        cachedLengths = [:]
        host.ensureFits(pageSize)
        for slot in slots { slot.webView.frame = CGRect(origin: .zero, size: pageSize) }
    }

    func cachedPageCount(spineIndex: Int) -> Int? { cachedCounts[spineIndex] }

    func pageCount(spineIndex: Int) async throws -> Int {
        try await slot(for: spineIndex).pageCount
    }

    func totalLength(spineIndex: Int) async throws -> Int {
        try await slot(for: spineIndex).totalLength
    }

    func snapshot(spineIndex: Int, page: Int) async throws -> CGImage {
        let slot = try await slot(for: spineIndex)
        _ = try await call(slot, "return window.__eink.goTo(page)", ["page": min(max(page, 0), slot.pageCount - 1)])
        let configuration = WKSnapshotConfiguration()
        configuration.rect = CGRect(origin: .zero, size: pageSize)
        configuration.afterScreenUpdates = true
        let image = try await slot.webView.takeSnapshot(configuration: configuration)
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw EPUBPaginatorError.snapshotFailed
        }
        return cgImage
    }

    func offset(spineIndex: Int, page: Int) async throws -> Int {
        let slot = try await slot(for: spineIndex)
        return try await int(call(slot, "return window.__eink.offsetAtPage(page)", ["page": page]))
    }

    func page(spineIndex: Int, offset: Int) async throws -> Int {
        let slot = try await slot(for: spineIndex)
        let page = try await int(call(slot, "return window.__eink.pageForOffset(offset)", ["offset": offset]))
        return min(max(page, 0), slot.pageCount - 1)
    }

    /// The page of the element with `fragment` as its id, or nil if there is none.
    func page(spineIndex: Int, fragment: String) async throws -> Int? {
        let slot = try await slot(for: spineIndex)
        let page = try await int(call(slot, "return window.__eink.pageForFragment(id)", ["id": fragment]))
        return page < 0 ? nil : min(page, slot.pageCount - 1)
    }

    // MARK: Loading

    private func slot(for spineIndex: Int) async throws -> Slot {
        clock += 1
        if let slot = slots.first(where: { $0.spineIndex == spineIndex && $0.generation == generation }) {
            slot.lastUsed = clock
            return slot
        }
        let slot = slots.min { $0.lastUsed < $1.lastUsed }!
        slot.lastUsed = clock
        slot.spineIndex = nil
        let url = book.spine[spineIndex].url
        if slot.webView.url?.standardizedFileURL != url.standardizedFileURL || slot.generation == -1 {
            let navigationObject = slot.webView.loadFileURL(url, allowingReadAccessTo: book.rootURL)
            try await navigation.wait(for: slot.webView, navigation: navigationObject)
        }
        let css = EPUBStyle.css(pageSize: pageSize, typography: typography)
        slot.pageCount = max(1, try int(await call(slot, "return await window.__eink.prepare(css, width)", ["css": css, "width": Double(pageSize.width)])))
        slot.totalLength = try int(await call(slot, "return window.__eink.totalLength()", [:]))
        slot.spineIndex = spineIndex
        slot.generation = generation
        cachedCounts[spineIndex] = slot.pageCount
        cachedLengths[spineIndex] = slot.totalLength
        return slot
    }

    private func call(_ slot: Slot, _ body: String, _ arguments: [String: Any]) async throws -> Any? {
        do {
            return try await slot.webView.callAsyncJavaScript(body, arguments: arguments, in: nil, contentWorld: .page)
        } catch {
            throw EPUBPaginatorError.script(String(describing: error))
        }
    }

    private func int(_ value: Any?) throws -> Int {
        if let number = value as? NSNumber { return number.intValue }
        throw EPUBPaginatorError.script("expected a number, got \(String(describing: value))")
    }
}

/// Turns WKNavigationDelegate callbacks into awaitable loads.
@MainActor
private final class NavigationWaiter: NSObject, WKNavigationDelegate {
    private var waiting: [ObjectIdentifier: CheckedContinuation<Void, any Error>] = [:]

    func wait(for webView: WKWebView, navigation: WKNavigation?) async throws {
        guard navigation != nil else { throw EPUBPaginatorError.loadFailed("navigation did not start") }
        try await withCheckedThrowingContinuation { continuation in
            waiting[ObjectIdentifier(webView)] = continuation
        }
    }

    private func finish(_ webView: WKWebView, _ error: (any Error)?) {
        guard let continuation = waiting.removeValue(forKey: ObjectIdentifier(webView)) else { return }
        if let error { continuation.resume(throwing: EPUBPaginatorError.loadFailed(String(describing: error))) } else { continuation.resume() }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish(webView, nil) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { finish(webView, error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { finish(webView, error) }
}
