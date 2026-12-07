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
/// most one more waits. Other input (menus, refreshes, settings) goes through
/// coalescers, so a held key or a dragged slider queues one refresh, not dozens.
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
    /// Set when the book cannot be opened at all; never cleared.
    private var openFailure: (title: String, detail: String)?
    /// Set when the last layout failed; a later layout that works clears it.
    private var layoutFailure: (title: String, detail: String)?
    private var failure: (title: String, detail: String)? { openFailure ?? layoutFailure }
    private var opened = false

    private var settings: ReaderSettings
    /// The newest settings handed to `apply`, applied or still waiting.
    private var requestedSettings: ReaderSettings
    /// The system appearance the panel was last drawn for.
    private var appliedSystemDark = ReaderController.systemIsDark()
    private var appearanceObservation: NSKeyValueObservation?
    /// The panel as shown: the chosen look, inverted in dark mode.
    private var panel: PanelParameters { settings.resolvedPanel(systemIsDark: appliedSystemDark) }
    private var geometry: PageGeometry?
    private var location: PageLocation?
    /// Where to land after the next layout, in layout-independent form.
    private var anchor: ReadingPosition?
    private var overlay: Overlay?
    private var generation = 0
    private var scheduler: RefreshScheduler
    private var turns = TurnQueue()
    private var cache = PageCache<CacheKey, GrayImage>(capacity: 5)
    private var refreshRequests = Coalescer<RefreshKind>.refreshes
    private var settingsRequests = Coalescer<ReaderSettings>.latest
    /// Whether the panel currently shows a menu, as opposed to `overlay`, which
    /// is what the next refresh will show.
    private var overlayOnScreen = false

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
        requestedSettings = model.settings
        scheduler = RefreshScheduler(interval: model.settings.panel.fullRefreshInterval)
        anchor = model.record(bookID)?.position
        view.controller = self
        appearanceObservation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            Task { @MainActor in self?.systemAppearanceChanged() }
        }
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

    private func openIfNeeded() async {
        guard !opened else { return }
        opened = true
        guard let record = model.record(bookID) else {
            openFailure = ("Can't open this book", "It is no longer in the library.")
            return
        }
        guard FileManager.default.fileExists(atPath: record.url.path) else {
            openFailure = ("Can't open this book", "The file is no longer at \(record.url.path(percentEncoded: false)).")
            return
        }
        do {
            switch record.format {
            case .pdf:
                source = try PDFPageSource(url: record.url)
            case .epub:
                // The first open unzips the whole book: keep it off the main
                // thread so a large illustrated EPUB does not beachball.
                let url = record.url, id = record.id, cache = model.bookCacheDirectory
                let book = try await Task.detached(priority: .userInitiated) {
                    try EPUBLoader.load(url, id: id, cacheDirectory: cache)
                }.value
                source = EPUBPageSource(book: book, host: host)
            }
        } catch PDFSourceError.locked {
            openFailure = ("Can't open this book", "This PDF is protected with a password.")
        } catch {
            openFailure = ("Can't open this book", "The file is damaged or not a book this reader understands.")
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
        await openIfNeeded()
        // Reflowable text keeps to about 36 em (some 70 characters a line); PDF
        // pages bring their own layout and get the whole width.
        let measure = model.record(bookID)?.format == .epub ? settings.typography.fontSize * 36 : nil
        let next = PageGeometry(
            viewSize: view.bounds.size, backingScale: view.backingScale,
            pixelScale: panel.pixelScale, margin: settings.typography.margin, maxContentWidth: measure)
        let geometryChanged = next != geometry
        if let source, let location, anchor == nil {
            anchor = try? await source.position(for: location)
        }
        geometry = next
        renderer.configure(geometry: next, drawableSize: view.drawableSize, parameters: panel)
        generation += 1
        cache.removeAll()
        if geometryChanged { scheduler.reset() }

        if let source {
            do {
                try await source.layout(geometry: next, typography: settings.typography)
                let target = anchor ?? defaultPosition()
                location = try await source.location(for: target)
                anchor = nil
                layoutFailure = nil
            } catch {
                layoutFailure = ("Can't show this book", "Its pages could not be laid out.")
            }
        }
        await display(kind: scheduler.next(forceFull: true))
    }

    private func defaultPosition() -> ReadingPosition {
        model.record(bookID)?.format == .pdf ? .pdf(page: 0) : .epub(spineIndex: 0, progression: 0)
    }

    /// New settings from the Settings window. A slider sends many values while
    /// it is dragged; only the newest one waiting is applied.
    func apply(_ newSettings: ReaderSettings) {
        requestedSettings = newSettings
        guard settingsRequests.submit(newSettings) else { return }
        enqueue { [weak self] in await self?.applyPendingSettings() }
    }

    private func applyPendingSettings() async {
        guard let newSettings = settingsRequests.take() else { return }
        let systemDark = Self.systemIsDark()
        let effect = newSettings.changeEffect(from: settings, systemWasDark: appliedSystemDark, systemIsDark: systemDark)
        settings = newSettings
        appliedSystemDark = systemDark
        scheduler = scheduler.withInterval(newSettings.panel.fullRefreshInterval)
        switch effect {
        case .none:
            return
        case .relayout:
            await relayout()
        case .redither, .panelOnly:
            guard let renderer, let geometry, let view else { return }
            renderer.configure(geometry: geometry, drawableSize: view.drawableSize, parameters: panel)
            // Paper, grain and ghosting are applied by the GPU; only fewer or
            // more gray levels change the dithered pages.
            if effect == .redither {
                generation += 1
                cache.removeAll()
            }
            await display(kind: scheduler.next(forceFull: true))
        }
    }

    static func systemIsDark() -> Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    /// The Mac switched between light and dark (by hand or on schedule). Goes
    /// through the settings path, which ignores it unless the reader follows
    /// the system.
    private func systemAppearanceChanged() {
        guard Self.systemIsDark() != appliedSystemDark else { return }
        apply(requestedSettings)
    }

    // MARK: Showing pages

    /// Composes the current page (with any overlay), dithers it, and plays the
    /// refresh on the panel.
    private func display(kind: RefreshKind) async {
        guard let renderer, let geometry, let view else { return }
        let page = await composedPage(geometry: geometry)
        renderer.beginRefresh(to: page, kind: kind)
        overlayOnScreen = overlay != nil && failure == nil
        for step in kind.frames {
            view.present(step.frame, with: renderer)
            if step.hold > .zero { try? await Task.sleep(for: step.hold) }
        }
        if overlay == nil { await savePosition() }
    }

    private func composedPage(geometry: PageGeometry) async -> GrayImage {
        let levels = panel.grayLevels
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
        let page = await Self.finish(content: content, geometry: geometry, status: source.status(for: location), overlay: nil, levels: panel.grayLevels)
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

    /// Runs inside the serial chain like every other use of the page source: a
    /// position computed alongside a layout or a chapter load could read the
    /// wrong chapter or the old layout.
    private func savePosition() async {
        guard let source, let location, failure == nil else { return }
        if let position = try? await source.position(for: location) { model.savePosition(position, for: bookID) }
    }

    // MARK: Page turns

    private func requestTurn(_ turn: TurnQueue.Turn) {
        NSCursor.setHiddenUntilMouseMoves(true)
        // A turn closes any menu with its own refresh, not an extra one first.
        overlay = nil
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
        guard let target = target ?? nil else {
            // First or last page: nothing to turn to, but a menu the turn
            // closed must still leave the screen.
            if overlayOnScreen { await display(kind: .partial) }
            return
        }
        self.location = target
        await display(kind: scheduler.next())
    }

    private func fullRefresh() {
        requestRefresh(.full)
    }

    private func setOverlay(_ newOverlay: Overlay?) {
        guard newOverlay != overlay else { return }
        overlay = newOverlay
        // Menus refresh partially and do not count toward the next full refresh,
        // as on a real e-reader.
        requestRefresh(.partial)
    }

    /// Queues a refresh of whatever the state is when it runs. Requests made
    /// while one is waiting merge into it; a full request wins.
    private func requestRefresh(_ kind: RefreshKind) {
        guard refreshRequests.submit(kind) else { return }
        enqueue { [weak self] in
            guard let self, let kind = self.refreshRequests.take() else { return }
            await self.display(kind: kind == .full ? self.scheduler.next(forceFull: true) : .partial)
            if self.overlay == nil { await self.prefetch() }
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
            overlay = nil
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
            requestTurn(.forward)
        case Key.left, Key.up, Key.pageUp:
            requestTurn(.backward)
        case Key.space:
            requestTurn(shift ? .backward : .forward)
        case Key.escape:
            if overlay != nil { setOverlay(nil) } else { view?.window?.close() }
        default:
            switch character {
            case "r":
                overlay = nil
                fullRefresh()
            case "t": showContents()
            case "m": setOverlay(overlay == .controls ? nil : .controls)
            default: return false
            }
        }
        return true
    }

    func handleClick(_ event: NSEvent) {
        guard let view, let geometry else { return }
        let point = view.panelPoint(event, pixelScale: panel.pixelScale)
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
        let inBar = ControlsLayout(geometry: geometry).barRect.contains(view.panelPoint(event, pixelScale: panel.pixelScale))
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
