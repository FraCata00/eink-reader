import Foundation
import Testing
@testable import EInkKit

@Suite("Coalescer")
struct CoalescerTests {
    @Test("The first request asks for a drain; later ones merge into it")
    func merges() {
        var coalescer = Coalescer<Int>(merge: +)
        do { let r = coalescer.submit(1); #expect(r) }
        do { let r = coalescer.submit(2); #expect(!r) }
        do { let r = coalescer.submit(3); #expect(!r) }
        do { let r = coalescer.take(); #expect(r == 6) }
        do { let r = coalescer.take(); #expect(r == nil) }
        do { let r = coalescer.submit(4); #expect(r) }
    }

    @Test("Held keys queue one refresh, and a full request wins over partial ones")
    func refreshes() {
        var refreshes = Coalescer<RefreshKind>.refreshes
        do { let r = refreshes.submit(.partial); #expect(r) }
        for _ in 0..<30 { do { let r = refreshes.submit(.partial); #expect(!r) } }
        do { let r = refreshes.submit(.full); #expect(!r) }
        do { let r = refreshes.submit(.partial); #expect(!r) }
        do { let r = refreshes.take(); #expect(r == .full) }
    }

    @Test("A dragged slider leaves only its last value")
    func latestWins() {
        var settings = Coalescer<Int>.latest
        do { let r = settings.submit(1); #expect(r) }
        for value in 2...50 { do { let r = settings.submit(value); #expect(!r) } }
        do { let r = settings.take(); #expect(r == 50) }
    }
}

@Suite("Settings change effects")
struct SettingsChangeTests {
    var base = ReaderSettings()

    @Test("Identical settings change nothing")
    func none() { #expect(base.changeEffect(from: base) == .none) }

    @Test("Paper, grain and ghosting only re-composite: no re-dither, no layout")
    func panelOnly() {
        var next = base
        next.preset = .custom
        next.customPanel = base.panel
        next.customPanel.paperTone = 0.1
        next.customPanel.grain = 0.01
        next.customPanel.ghostStrength = 0.2
        #expect(next.changeEffect(from: base) == .panelOnly)
    }

    @Test("Fewer gray levels need the pages dithered again")
    func redither() {
        var next = base
        next.preset = .custom
        next.customPanel = base.panel
        next.customPanel.grayLevels = .four
        #expect(next.changeEffect(from: base) == .redither)
    }

    @Test("Typography or panel pixel size need a new layout")
    func relayout() {
        var font = base
        font.typography.fontSize += 2
        #expect(font.changeEffect(from: base) == .relayout)
        var pixels = base
        pixels.preset = .custom
        pixels.customPanel = base.panel
        pixels.customPanel.pixelScale = 2
        #expect(pixels.changeEffect(from: base) == .relayout)
    }

    @Test("Choosing a library folder does not touch an open book")
    func libraryFolder() {
        var next = base
        next.libraryFolder = URL(fileURLWithPath: "/tmp/books")
        #expect(next.changeEffect(from: base) == .none)
    }
}

@Suite("Refresh interval changes")
struct RefreshIntervalTests {
    @Test("Changing the interval keeps the count: no extra full refresh")
    func keepsCount() {
        var scheduler = RefreshScheduler(interval: 6)
        do { let r = scheduler.next(); #expect(r == .full) }
        do { let r = scheduler.next(); #expect(r == .partial) }
        scheduler = scheduler.withInterval(3)
        #expect(scheduler.interval == 3)
        do { let r = scheduler.next(); #expect(r == .partial) }
        do { let r = scheduler.next(); #expect(r == .partial) }
        do { let r = scheduler.next(); #expect(r == .full) }
    }
}
