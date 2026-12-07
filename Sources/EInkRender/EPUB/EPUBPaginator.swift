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
    /// Panel pixels per point: snapshots are requested at this density, whatever
    /// screen the hidden host window happens to be on.
    private var pixelsPerPoint: CGFloat = 2
    /// Calls run one at a time. Each one loads a chapter into a slot and then
    /// talks to it across several awaits; interleaved, a second call could
    /// reload the slot under the first.
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var blockingInstalled = false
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

    /// The helper script runs in its own JavaScript world: the book's DOM is
    /// shared, its globals are not, so a book cannot replace `__eink`.
    static let world = WKContentWorld.world(name: "eink")

    /// Everything but local files is blocked: a book must not reach the network,
    /// neither to stall layout on a dead image host nor to report that it is
    /// being read.
    static let blockingRules = """
        [{"trigger": {"url-filter": ".*"}, "action": {"type": "block"}},
         {"trigger": {"url-filter": "^file:"}, "action": {"type": "ignore-previous-rules"}},
         {"trigger": {"url-filter": "^data:"}, "action": {"type": "ignore-previous-rules"}},
         {"trigger": {"url-filter": "^about:"}, "action": {"type": "ignore-previous-rules"}}]
        """

    init(host: OffscreenWebHost, book: EPUBBook) {
        self.host = host
        self.book = book
        slots = (0..<2).map { _ in
            let configuration = WKWebViewConfiguration()
            configuration.suppressesIncrementalRendering = true
            // The book's own scripts never run; the helper is not page content.
            configuration.defaultWebpagePreferences.allowsContentJavaScript = false
            configuration.userContentController.addUserScript(
                WKUserScript(source: Self.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Self.world))
            let webView = WKWebView(frame: .zero, configuration: configuration)
            webView.setValue(false, forKey: "drawsBackground")
            host.add(webView)
            return Slot(webView: webView)
        }
        for slot in slots { slot.webView.navigationDelegate = navigation }
    }

    /// Page size in points: one CSS pixel per point, so font sizes are physical.
    func configure(pageSizePoints: CGSize, pixelsPerPoint: CGFloat, typography: Typography) {
        self.pixelsPerPoint = pixelsPerPoint
        let size = CGSize(width: pageSizePoints.width.rounded(.down), height: pageSizePoints.height.rounded(.down))
        guard size != pageSize || typography != self.typography || generation == 0 else { return }
        pageSize = size
        self.typography = typography
        generation += 1
        cachedCounts = [:]
        cachedLengths = [:]
        host.ensureFits(pageSize)
        for slot in slots { slot.webView.frame = CGRect(origin: .zero, size: pageSize) }
    }

    func cachedPageCount(spineIndex: Int) -> Int? { cachedCounts[spineIndex] }

    func pageCount(spineIndex: Int) async throws -> Int {
        await acquire(); defer { release() }
        return try await slot(for: spineIndex).pageCount
    }

    func totalLength(spineIndex: Int) async throws -> Int {
        await acquire(); defer { release() }
        return try await slot(for: spineIndex).totalLength
    }

    func snapshot(spineIndex: Int, page: Int) async throws -> CGImage {
        await acquire(); defer { release() }
        let slot = try await slot(for: spineIndex)
        _ = try await call(slot, "return window.__eink.goTo(page)", ["page": min(max(page, 0), slot.pageCount - 1)])
        let configuration = WKSnapshotConfiguration()
        configuration.rect = CGRect(origin: .zero, size: pageSize)
        configuration.afterScreenUpdates = true
        // snapshotWidth is in points of the host window's screen; ask for as
        // many of those as give one bitmap pixel per panel pixel.
        let hostScale = host.window.backingScaleFactor
        configuration.snapshotWidth = NSNumber(value: Double(pageSize.width * pixelsPerPoint / hostScale))
        let image = try await slot.webView.takeSnapshot(configuration: configuration)
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw EPUBPaginatorError.snapshotFailed
        }
        return cgImage
    }

    func offset(spineIndex: Int, page: Int) async throws -> Int {
        await acquire(); defer { release() }
        let slot = try await slot(for: spineIndex)
        return try await int(call(slot, "return window.__eink.offsetAtPage(page)", ["page": page]))
    }

    func page(spineIndex: Int, offset: Int) async throws -> Int {
        await acquire(); defer { release() }
        let slot = try await slot(for: spineIndex)
        let page = try await int(call(slot, "return window.__eink.pageForOffset(offset)", ["offset": offset]))
        return min(max(page, 0), slot.pageCount - 1)
    }

    /// The page of the element with `fragment` as its id, or nil if there is none.
    func page(spineIndex: Int, fragment: String) async throws -> Int? {
        await acquire(); defer { release() }
        let slot = try await slot(for: spineIndex)
        let page = try await int(call(slot, "return window.__eink.pageForFragment(id)", ["id": fragment]))
        return page < 0 ? nil : min(page, slot.pageCount - 1)
    }

    // MARK: Loading

    private func acquire() async {
        guard busy else { busy = true; return }
        await withCheckedContinuation { waiters.append($0) }
    }

    private func release() {
        if waiters.isEmpty { busy = false } else { waiters.removeFirst().resume() }
    }

    /// Fails closed: no chapter loads unless the network is blocked.
    private func installBlocking() async throws {
        guard !blockingInstalled else { return }
        let list: WKContentRuleList?
        do {
            list = try await WKContentRuleListStore.default()
                .compileContentRuleList(forIdentifier: "eink-local-only", encodedContentRuleList: Self.blockingRules)
        } catch {
            throw EPUBPaginatorError.loadFailed("content rules: \(error)")
        }
        guard let list else { throw EPUBPaginatorError.loadFailed("content rules did not compile") }
        for slot in slots { slot.webView.configuration.userContentController.add(list) }
        blockingInstalled = true
    }

    private func slot(for spineIndex: Int) async throws -> Slot {
        try await installBlocking()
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
            return try await slot.webView.callAsyncJavaScript(body, arguments: arguments, in: nil, contentWorld: Self.world)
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
    /// Keyed by navigation, not by web view: the callbacks of a load that was
    /// replaced must not resume the waiter of the load that replaced it.
    private var waiting: [ObjectIdentifier: CheckedContinuation<Void, any Error>] = [:]

    func wait(for webView: WKWebView, navigation: WKNavigation?) async throws {
        guard let navigation else { throw EPUBPaginatorError.loadFailed("navigation did not start") }
        try await withCheckedThrowingContinuation { continuation in
            waiting[ObjectIdentifier(navigation)] = continuation
        }
    }

    private func finish(_ navigation: WKNavigation?, _ error: (any Error)?) {
        guard let navigation, let continuation = waiting.removeValue(forKey: ObjectIdentifier(navigation)) else { return }
        if let error { continuation.resume(throwing: EPUBPaginatorError.loadFailed(String(describing: error))) } else { continuation.resume() }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish(navigation, nil) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { finish(navigation, error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { finish(navigation, error) }
}
