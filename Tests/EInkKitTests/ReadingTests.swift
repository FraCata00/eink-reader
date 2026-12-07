import CoreGraphics
import Foundation
import Testing
@testable import EInkKit

private let retina = PageGeometry(viewSize: CGSize(width: 1440, height: 900), backingScale: 2, pixelScale: 1, margin: 48)

@Suite("Page geometry")
struct PageGeometryTests {
    @Test("Faithful geometry on a Retina display")
    func retinaFaithfulGeometry() {
        #expect(retina.panelWidth == 2880 && retina.panelHeight == 1800)
        #expect(retina.panelPixelsPerPoint == 2)
        #expect(retina.contentRect == CGRect(x: 96, y: 96, width: 2688, height: 1800 - 96 - 56))
        #expect(retina.statusRect == CGRect(x: 0, y: 1744, width: 2880, height: 56))
    }

    @Test("The same window on a 1× external display has its own geometry")
    func externalDisplayGeometryDiffers() {
        let external = PageGeometry(viewSize: CGSize(width: 1440, height: 900), backingScale: 1, pixelScale: 1, margin: 48)
        #expect(retina != external)
        #expect(external.panelWidth == 1440)
        #expect(external.contentRect.minX == 48)
    }

    @Test("A reading measure caps and centres the text column on wide windows")
    func measureCapsWidth() {
        let wide = PageGeometry(viewSize: CGSize(width: 3440, height: 1440), backingScale: 1, pixelScale: 1, margin: 48, maxContentWidth: 684)
        #expect(wide.contentRect.width == 684)
        #expect(wide.contentRect.midX == 1720)
        #expect(wide.contentRect.minY == 48)
        let narrow = PageGeometry(viewSize: CGSize(width: 600, height: 800), backingScale: 2, pixelScale: 1, margin: 48, maxContentWidth: 684)
        #expect(narrow.contentRect.width == 1008)   // the margins already make it narrower
    }

    @Test("The pronounced presets halve the panel resolution")
    func pronouncedHalvesPanelResolution() {
        let coarse = PageGeometry(viewSize: CGSize(width: 1440, height: 900), backingScale: 2, pixelScale: 2, margin: 48)
        #expect(coarse.panelWidth == 1440 && coarse.panelHeight == 900)
    }
}

@Suite("Status line")
struct StatusLineTests {
    @Test("Page, count and book progress")
    func statusText() {
        #expect(StatusLine.trailing(StatusInfo(chapterTitle: "III", page: 12, pageCount: 30, bookProgress: 0.379)) == "12 / 30 · 37%")
        #expect(StatusLine.trailing(StatusInfo(chapterTitle: nil, page: 47, pageCount: 312, bookProgress: nil)) == "47 / 312")
    }

    @Test("Book progress weighs chapters by size")
    func bookProgress() {
        #expect(BookProgress.fraction(spineByteSizes: [100, 300], spineIndex: 1, progression: 0.5) == 0.625)
        #expect(BookProgress.fraction(spineByteSizes: [0, 0], spineIndex: 1, progression: 0.5) == 0)
        #expect(BookProgress.fraction(spineByteSizes: [100], spineIndex: 5, progression: 1) == 1)
    }
}

@Suite("Table of contents")
struct TOCFlatteningTests {
    @Test("Flattening keeps order and depth and drops entries that go nowhere")
    func flatten() {
        let url = URL(fileURLWithPath: "/b/a.xhtml")
        let toc = [
            TOCEntry(title: "Part", url: url, fragment: nil, spineIndex: nil, children: [
                TOCEntry(title: "One", url: url, fragment: nil, spineIndex: 0),
                TOCEntry(title: "Two", url: url, fragment: "t", spineIndex: 1),
            ]),
            TOCEntry(title: "Three", url: url, fragment: nil, spineIndex: 2),
        ]
        #expect(TOCFlattening.flatten(toc) == [
            FlatTOCEntry(title: "One", depth: 1, target: .epub(spineIndex: 0, fragment: nil)),
            FlatTOCEntry(title: "Two", depth: 1, target: .epub(spineIndex: 1, fragment: "t")),
            FlatTOCEntry(title: "Three", depth: 0, target: .epub(spineIndex: 2, fragment: nil)),
        ])
    }
}

@Suite("Overlay layout")
struct OverlayLayoutTests {
    @Test("Each control button answers clicks in its own rectangle")
    func controlsHitTesting() {
        let layout = ControlsLayout(geometry: retina)
        #expect(layout.barRect == CGRect(x: 0, y: 0, width: 2880, height: 88))
        #expect(layout.buttons.map(\.action) == ControlAction.allCases)
        for button in layout.buttons {
            #expect(layout.action(at: CGPoint(x: button.rect.midX, y: button.rect.midY)) == button.action)
        }
        #expect(layout.action(at: CGPoint(x: 10, y: 200)) == nil)
    }

    @Test("Contents rows split into pages")
    func contentsPaging() {
        let layout = ContentsLayout(geometry: retina, entryCount: 45)
        #expect(layout.rowHeight == 60)
        #expect(layout.rowsPerPage == 25)
        #expect(layout.pageCount == 2)
        #expect(layout.rows(onPage: 0) == 0..<25)
        #expect(layout.rows(onPage: 1) == 25..<45)
        #expect(layout.page(containing: 44) == 1)
        let top = retina.contentRect.minY + 112
        #expect(layout.entryIndex(at: CGPoint(x: 500, y: top + 5), page: 1) == 25)
        #expect(layout.entryIndex(at: CGPoint(x: 500, y: top + 60 * 24 + 5), page: 1) == nil)   // row 49 does not exist
        #expect(layout.entryIndex(at: CGPoint(x: 500, y: top - 5), page: 0) == nil)
    }

    @Test("An empty table of contents still has one page")
    func emptyContents() {
        let layout = ContentsLayout(geometry: retina, entryCount: 0)
        #expect(layout.pageCount == 1)
        #expect(layout.rows(onPage: 0).isEmpty)
    }
}

@Suite("Page cache")
struct PageCacheTests {
    @Test("The least recently used entry goes first")
    func lruEvictsOldest() {
        var cache = PageCache<String, Int>(capacity: 2)
        cache.insert(1, for: "a")
        cache.insert(2, for: "b")
        #expect(cache.value(for: "a") == 1)
        cache.insert(3, for: "c")
        #expect(cache.value(for: "b") == nil)
        #expect(cache.value(for: "a") == 1)
        #expect(cache.value(for: "c") == 3)
        cache.removeAll()
        #expect(cache.value(for: "a") == nil)
    }
}

@Suite("Settings")
struct SettingsTests {
    @Test("Missing keys decode to their defaults")
    func settingsDecodeWithMissingKeys() throws {
        let s = try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"preset":"pronounced"}"#.utf8))
        #expect(s.preset == .pronounced)
        #expect(s.typography == Typography())
        #expect(s.panel == .pronounced)
        #expect(s.libraryFolder == nil)
    }

    @Test("Settings survive encoding")
    func roundTrip() throws {
        var s = ReaderSettings()
        s.preset = .custom
        s.customPanel.grain = 0.07
        s.typography.fontSize = 24
        s.libraryFolder = URL(fileURLWithPath: "/Users/x/Books")
        let back = try JSONDecoder().decode(ReaderSettings.self, from: JSONEncoder().encode(s))
        #expect(back == s)
        #expect(back.panel.grain == 0.07)
    }

    @Test("Typography is clamped into its ranges")
    func clamping() {
        let t = Typography(fontFamily: "Georgia", fontSize: 80, lineHeight: 0.5, margin: 2).clamped()
        #expect(t.fontSize == 32 && t.lineHeight == 1.2 && t.margin == 16)
    }
}
