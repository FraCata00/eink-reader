import AppKit
import EInkKit
import EInkRender
import Metal

/// Runs one reader window: opens the book, lays it out for the window, and
/// drives the panel through refreshes in response to input.
///
/// Everything that touches the panel or the page source goes through one serial
/// chain of tasks, so refreshes never overlap and a layout never races a page
/// turn. Page turns are additionally gated by `TurnQueue`: while one plays, at
/// most one more waits.
@MainActor
final class ReaderController {
    private enum Overlay: Equatable {
        case controls
        case contents(page: Int, selected: Int)
    }

    private struct CacheKey: Hashable {
        var location: PageLocation
        var generation: Int
    }

    let bookID: BookID
    private let model: AppModel
    private weak var view: PanelView?
    private let openLibrary: () -> Void
    private let openSettings: () -> Void

    /// Only EPUBs need web views; PDFs never create the hidden window.
    private lazy var host = OffscreenWebHost()
    private var renderer: PanelRenderer?
    private var source: (any PageSource)?
    private var failure: (title: String, detail: String)?
    private var opened = false

    private var settings: ReaderSettings
    private var geometry: PageGeometry?
    private var location: PageLocation?
    /// Where to land after the next layout, in layout-independent form.
    private var anchor: ReadingPosition?
    private var overlay: Overlay?
    private var generation = 0
    private var scheduler: RefreshScheduler
    private var turns = TurnQueue()
    private var cache = PageCache<CacheKey, GrayImage>(capacity: 5)

    private var chain: Task<Void, Never>?
    private var relayoutTask: Task<Void, Never>?
    private var hoverTask: Task<Void, Never>?
    private var scrollTravel: CGFloat = 0
    private var scrollFired = false

    init(bookID: BookID, model: AppModel, view: PanelView, openLibrary: @escaping () -> Void, openSettings: @escaping () -> Void) {
        self.bookID = bookID
        self.model = model
        self.view = view
        self.openLibrary = openLibrary
        self.openSettings = openSettings
        settings = model.settings
        scheduler = RefreshScheduler(interval: model.settings.panel.fullRefreshInterval)
        anchor = model.record(bookID)?.position
        view.controller = self
        if let device = MTLCreateSystemDefaultDevice() {
            renderer = try? PanelRenderer(device: device)
            view.attach(device: device)
        }
    }

    // MARK: Serial work

    private func enqueue(_ work: @escaping @MainActor () async -> Void) {
        let previous = chain
        chain = Task { @MainActor in
            await previous?.value
            await work()
        }
    }

    // MARK: Opening and layout

    private func openIfNeeded() {
        guard !opened else { return }
        opened = true
        guard let record = model.record(bookID) else {
            failure = ("Can't open this book", "It is no longer in the library.")
            return
        }
        guard FileManager.default.fileExists(atPath: record.url.path) else {
            failure = ("Can't open this book", "The file is no longer at \(record.url.path(percentEncoded: false)).")
            return
        }
        do {
            switch record.format {
            case .pdf:
                source = try PDFPageSource(url: record.url)
            case .epub:
                let book = try EPUBLoader.load(record.url, id: record.id, cacheDirectory: model.bookCacheDirectory)
                source = EPUBPageSource(book: book, host: host)
            }
        } catch PDFSourceError.locked {
            failure = ("Can't open this book", "This PDF is protected with a password.")
        } catch {
            failure = ("Can't open this book", "The file is damaged or not a book this reader understands.")
        }
    }

    /// The view changed size or moved to a display with another scale. Waits for
    /// the change to settle (window resizes and the full-screen animation send
    /// many) before laying out again.
    func viewGeometryChanged() {
        relayoutTask?.cancel()
        relayoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self else { return }
            self.enqueue { await self.relayout() }
        }
    }

    private func relayout() async {
        guard let view, let renderer, view.bounds.width > 0, view.bounds.height > 0 else { return }
        openIfNeeded()
        // Reflowable text keeps to about 36 em (some 70 characters a line); PDF
        // pages bring their own layout and get the whole width.
        let measure = model.record(bookID)?.format == .epub ? settings.typography.fontSize * 36 : nil
        let next = PageGeometry(
            viewSize: view.bounds.size, backingScale: view.backingScale,
            pixelScale: settings.panel.pixelScale, margin: settings.typography.margin, maxContentWidth: measure)
        let geometryChanged = next != geometry
        if let source, let location, anchor == nil {
            anchor = try? await source.position(for: location)
        }
        geometry = next
        renderer.configure(geometry: next, drawableSize: view.drawableSize, parameters: settings.panel)
        generation += 1
        cache.removeAll()
        if geometryChanged { scheduler.reset() }

        if let source {
            do {
                try await source.layout(geometry: next, typography: settings.typography)
                let target = anchor ?? defaultPosition()
                location = try await source.location(for: target)
                anchor = nil
            } catch {
                failure = ("Can't show this book", "Its pages could not be laid out.")
            }
        }
        await display(kind: scheduler.next(forceFull: true))
    }

    private func defaultPosition() -> ReadingPosition {
        model.record(bookID)?.format == .pdf ? .pdf(page: 0) : .epub(spineIndex: 0, progression: 0)
    }

    /// New settings from the Settings window.
    func apply(_ newSettings: ReaderSettings) {
        guard newSettings != settings else { return }
        let old = settings
        settings = newSettings
        scheduler = RefreshScheduler(interval: newSettings.panel.fullRefreshInterval)
        let needsLayout = old.typography != newSettings.typography || old.panel.pixelScale != newSettings.panel.pixelScale
        enqueue { [weak self] in
            guard let self else { return }
            if needsLayout {
                await self.relayout()
            } else if let renderer = self.renderer, let geometry = self.geometry, let view = self.view {
                renderer.configure(geometry: geometry, drawableSize: view.drawableSize, parameters: newSettings.panel)
                self.cache.removeAll()
                await self.display(kind: .full)
            }
        }
    }

    // MARK: Showing pages

    /// Composes the current page (with any overlay), dithers it, and plays the
    /// refresh on the panel.
    private func display(kind: RefreshKind) async {
        guard let renderer, let geometry, let view else { return }
        let page = await composedPage(geometry: geometry)
        renderer.beginRefresh(to: page, kind: kind)
        for step in kind.frames {
            view.present(step.frame, with: renderer)
            if step.hold > .zero { try? await Task.sleep(for: step.hold) }
        }
        if overlay == nil { savePosition() }
    }

    private func composedPage(geometry: PageGeometry) async -> GrayImage {
        let levels = settings.panel.grayLevels
        if let failure {
            return await Self.finish(content: nil, geometry: geometry, status: nil, overlay: .message(title: failure.title, detail: failure.detail), levels: levels)
        }
        guard let source, let location else {
            return GrayImage(width: geometry.panelWidth, height: geometry.panelHeight, fill: 255)
        }
        if let overlay {
            return await Self.finish(content: nil, geometry: geometry, status: nil, overlay: overlayContent(overlay, source: source), levels: levels)
        }
        if let cached = cache.value(for: CacheKey(location: location, generation: generation)) { return cached }
        do {
            let page = try await renderPage(location, source: source, geometry: geometry)
            return page
        } catch {
            return await Self.finish(content: nil, geometry: geometry, status: nil, overlay: .message(title: "Can't show this page", detail: "Something went wrong while drawing it."), levels: levels)
        }
    }

    private func renderPage(_ location: PageLocation, source: any PageSource, geometry: PageGeometry) async throws -> GrayImage {
        let key = CacheKey(location: location, generation: generation)
        if let cached = cache.value(for: key) { return cached }
        let content = try await source.content(at: location)
        let page = await Self.finish(content: content, geometry: geometry, status: source.status(for: location), overlay: nil, levels: settings.panel.grayLevels)
        cache.insert(page, for: key)
        return page
    }

    /// Composition and dithering run off the main actor: together they take tens
    /// of milliseconds on a Retina-sized panel.
    private nonisolated static func finish(
        content: CGImage?, geometry: PageGeometry, status: StatusInfo?, overlay: OverlayContent?, levels: GrayLevels
    ) async -> GrayImage {
        await Task.detached(priority: .userInitiated) {
            Ditherer.dither(PageComposer.compose(content: content, geometry: geometry, status: status, overlay: overlay), levels: levels)
        }.value
    }

    private func overlayContent(_ overlay: Overlay, source: any PageSource) -> OverlayContent {
        switch overlay {
        case .controls:
            return .controls(title: source.title)
        case .contents(let page, let selected):
            return .contents(entries: source.tableOfContents, page: page, selected: selected, current: currentTOCIndex(source))
        }
    }

    private func currentTOCIndex(_ source: any PageSource) -> Int? {
        guard let location else { return nil }
        let entries = source.tableOfContents
        return entries.indices.last { index in
            switch (entries[index].target, location) {
            case (.pdf(let page), .pdf(let current)): page <= current
            case (.epub(let spine, _), .epub(let current, _)): spine <= current
            default: false
            }
        }
    }

    /// Renders the neighbouring pages ahead of time so a turn shows at once.
    private func prefetch() async {
        guard let source, let location, let geometry, overlay == nil, failure == nil else { return }
        for next in [try? await source.location(after: location), try? await source.location(before: location)] {
            guard let next = next ?? nil else { continue }
            _ = try? await renderPage(next, source: source, geometry: geometry)
        }
    }

    private func savePosition() {
        guard let source, let location else { return }
        let id = bookID
        Task { @MainActor [model] in
            if let position = try? await source.position(for: location) { model.savePosition(position, for: id) }
        }
    }

    // MARK: Page turns

    private func requestTurn(_ turn: TurnQueue.Turn) {
        NSCursor.setHiddenUntilMouseMoves(true)
        guard let first = turns.request(turn) else { return }
        enqueue { [weak self] in
            guard let self else { return }
            var next: TurnQueue.Turn? = first
            while let turn = next {
                await self.perform(turn)
                next = self.turns.animationFinished()
            }
            await self.prefetch()
        }
    }

    private func perform(_ turn: TurnQueue.Turn) async {
        guard let source, let location, failure == nil else { return }
        let target = turn == .forward ? try? await source.location(after: location) : try? await source.location(before: location)
        guard let target = target ?? nil else { return }
        self.location = target
        await display(kind: scheduler.next())
    }

    private func fullRefresh() {
        enqueue { [weak self] in
            guard let self else { return }
            await self.display(kind: self.scheduler.next(forceFull: true))
        }
    }

    private func setOverlay(_ newOverlay: Overlay?) {
        guard newOverlay != overlay else { return }
        overlay = newOverlay
        // Menus refresh partially and do not count toward the next full refresh,
        // as on a real e-reader.
        enqueue { [weak self] in
            await self?.display(kind: .partial)
            if newOverlay == nil { await self?.prefetch() }
        }
    }

    private func jump(to entry: FlatTOCEntry) {
        overlay = nil
        enqueue { [weak self] in
            guard let self, let source = self.source else { return }
            if let target = try? await source.location(for: entry.target) { self.location = target }
            await self.display(kind: self.scheduler.next(forceFull: true))
            await self.prefetch()
        }
    }

    private func contentsLayout() -> ContentsLayout? {
        guard let geometry, let source else { return nil }
        return ContentsLayout(geometry: geometry, entryCount: source.tableOfContents.count)
    }

    private func showContents() {
        guard let source else { return }
        let selected = currentTOCIndex(source) ?? 0
        setOverlay(.contents(page: contentsLayout()?.page(containing: selected) ?? 0, selected: selected))
    }

    private func moveSelection(by delta: Int) {
        guard case .contents(_, let selected) = overlay, let layout = contentsLayout(), layout.entryCount > 0 else { return }
        let next = min(max(selected + delta, 0), layout.entryCount - 1)
        setOverlay(.contents(page: layout.page(containing: next), selected: next))
    }

    private func perform(_ action: ControlAction) {
        switch action {
        case .library:
            view?.window?.close()
            openLibrary()
        case .contents:
            showContents()
        case .fullRefresh:
            setOverlay(nil)
            fullRefresh()
        case .settings:
            setOverlay(nil)
            openSettings()
        }
    }

    // MARK: Input

    private enum Key {
        static let returnKey: UInt16 = 36
        static let space: UInt16 = 49
        static let escape: UInt16 = 53
        static let pageUp: UInt16 = 116
        static let pageDown: UInt16 = 121
        static let left: UInt16 = 123
        static let right: UInt16 = 124
        static let down: UInt16 = 125
        static let up: UInt16 = 126
    }

    /// Returns false for keys the reader does not use, so menus still get them.
    func handleKey(_ event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command) { return false }
        let shift = event.modifierFlags.contains(.shift)
        let character = event.charactersIgnoringModifiers?.lowercased()

        if case .contents(let page, let selected) = overlay {
            switch event.keyCode {
            case Key.up: moveSelection(by: -1)
            case Key.down: moveSelection(by: 1)
            case Key.left, Key.pageUp: moveSelection(by: -(contentsLayout()?.rowsPerPage ?? 1))
            case Key.right, Key.pageDown: moveSelection(by: contentsLayout()?.rowsPerPage ?? 1)
            case Key.returnKey:
                if let entries = source?.tableOfContents, entries.indices.contains(selected) { jump(to: entries[selected]) }
            case Key.escape: setOverlay(nil)
            default:
                if character == "t" { setOverlay(nil) } else { _ = page; return false }
            }
            return true
        }

        switch event.keyCode {
        case Key.right, Key.down, Key.pageDown:
            setOverlay(nil); requestTurn(.forward)
        case Key.left, Key.up, Key.pageUp:
            setOverlay(nil); requestTurn(.backward)
        case Key.space:
            setOverlay(nil); requestTurn(shift ? .backward : .forward)
        case Key.escape:
            if overlay != nil { setOverlay(nil) } else { view?.window?.close() }
        default:
            switch character {
            case "r": setOverlay(nil); fullRefresh()
            case "t": showContents()
            case "m": setOverlay(overlay == .controls ? nil : .controls)
            default: return false
            }
        }
        return true
    }

    func handleClick(_ event: NSEvent) {
        guard let view, let geometry else { return }
        let point = view.panelPoint(event, pixelScale: settings.panel.pixelScale)
        switch overlay {
        case .controls:
            if let action = ControlsLayout(geometry: geometry).action(at: point) { perform(action) } else { setOverlay(nil) }
        case .contents(let page, _):
            guard let layout = contentsLayout() else { return }
            if let index = layout.entryIndex(at: point, page: page), let entries = source?.tableOfContents {
                jump(to: entries[index])
            }
        case nil:
            if ControlsLayout(geometry: geometry).barRect.contains(point) {
                setOverlay(.controls)
            } else if point.x < CGFloat(geometry.panelWidth) / 3 {
                requestTurn(.backward)
            } else {
                requestTurn(.forward)
            }
        }
    }

    /// Resting the pointer in the top bar for a moment shows the controls.
    func handleMouseMoved(_ event: NSEvent) {
        guard let view, let geometry, overlay == nil else { return }
        let inBar = ControlsLayout(geometry: geometry).barRect.contains(view.panelPoint(event, pixelScale: settings.panel.pixelScale))
        hoverTask?.cancel()
        guard inBar else { return }
        hoverTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, let self, self.overlay == nil else { return }
            self.setOverlay(.controls)
        }
    }

    /// One page per two-finger swipe, however long the swipe.
    func handleScroll(_ event: NSEvent) {
        guard event.momentumPhase.isEmpty, overlay == nil else { return }
        if event.phase.contains(.began) {
            scrollTravel = 0
            scrollFired = false
        }
        scrollTravel += event.scrollingDeltaX
        if !scrollFired, abs(scrollTravel) > 40 {
            scrollFired = true
            requestTurn(scrollTravel < 0 ? .forward : .backward)
        }
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            scrollTravel = 0
            scrollFired = false
        }
    }
}
