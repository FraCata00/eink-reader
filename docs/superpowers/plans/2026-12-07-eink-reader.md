# E-Ink Reader Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A native macOS reader for local EPUB and PDF files in which every page is rendered through a simulated e-ink panel (16-gray Floyd–Steinberg dithering, ghosting, partial and full refreshes, paper and grain).

**Architecture:** SwiftPM only, three code targets. `EInkKit` holds every pure piece (models, EPUB parsing, dithering, panel maths, geometry, persistence) and imports no AppKit, SwiftUI, WebKit, PDFKit or Metal. `EInkRender` turns books into page bitmaps (PDFKit/CoreGraphics, an offscreen WKWebView paginator for EPUB, CoreText composition) and owns the Metal panel compositor. `EInkReader` is the SwiftUI/AppKit app. A composed page is dithered once on the CPU (vImage); the GPU only composites refresh frames from the page, the previous page and a ghost residue texture.

**Tech Stack:** Swift 6.3 (language mode 6, strict concurrency), SwiftPM tools 6.2, macOS 26 deployment target, Swift Testing, Accelerate/vImage, Metal, PDFKit, WebKit, CoreText, ZIPFoundation (only third-party dependency).

**Spec:** `docs/superpowers/specs/2026-12-07-eink-reader-design.md`

## Global Constraints

- Deployment target macOS 26; built with Xcode 26.6 on macOS 27. `swift build` and `swift test` must both be clean (no warnings in our code) before any commit.
- No Xcode project. The `.app` is assembled by `Scripts/bundle.sh` and signed ad hoc (`codesign --sign -`). Never use any identity from the keychain.
- Everything in the repo is English: identifiers, comments, UI strings, docs. Comments explain why, in full sentences.
- Conventional Commits (`feat(kit): …`, `fix(render): …`, `docs: …`, `chore: …`). No `Co-Authored-By` or any other trailer.
- Helper scripts, if any, run with `/usr/bin/python3`.
- Non-sandboxed app; no network access at runtime; no Screen Recording or other permissions.
- Memory budget: steady state under 300 MB with a book open on a 2560×1600 display. Never keep more than 5 composed pages and 2 web views alive.
- Reading view is grayscale only; no smooth scrolling, fades or animation a real e-ink panel could not do.
- Coordinates in panel pixels, origin top-left, y down, everywhere in `EInkKit` and `EInkRender`.
- Pixel convention: `0` is ink black, `255` (or `1.0`) is paper white.

## Review Focus

1. **Odd or broken EPUBs** (no nav and no NCX, hrefs with `%20` and fragments, nested NCX, non-linear spine items, a manifest item missing from disk, a zip-slip entry): the book opens with what can be read, the TOC may be empty, nothing crashes; a zip-slip entry is rejected. Tests in Task 4.
2. **Saved position no longer valid** (spine index or PDF page past the end after the file changed, progression outside 0…1): opening clamps to the nearest valid page. Tests in Task 5 and Task 9.
3. **Display or window change mid-book** (moving to the 110 ppi external monitor, backing scale 2 → 1, resizing): geometry is recomputed, the chapter repaginates, the position is kept and the next refresh is full. Tests in Task 6 and Task 9.
4. **Key repeat while a refresh plays** (holding →): exactly one turn queued, never overlapping animations, never more than one page skipped per finished refresh. Tests in Task 3.
5. **Missing, unreadable or encrypted files** (book deleted after it was indexed, a password-protected PDF, a non-zip with `.epub` extension): the library marks it unavailable or the reader shows an e-ink message page; no crash. Tests in Task 5, Task 7 and Task 4.

---

## File Structure

```
Package.swift
CLAUDE.md                      build commands, layout, invariants
README.md
.gitignore                     same as GlassDeck's, minus web/
Scripts/bundle.sh              builds .build/bundle/E-Ink Reader.app, ad-hoc signed
Scripts/make-icon.swift        draws the icon, writes Resources/AppIcon.icns
Resources/Info.plist           template with __VERSION__/__BUILD__, document types
Resources/AppIcon.icns
Sources/EInkKit/
  Imaging/GrayImage.swift      8-bit gray bitmap value type
  Imaging/Ditherer.swift       vImage Floyd–Steinberg to 2/4/16 levels
  Imaging/GrainTexture.swift   seeded static noise
  Panel/PanelParameters.swift  parameters, presets, paper/ink colours
  Panel/PanelMath.swift        per-pixel formulas shared with the shader
  Panel/RefreshScheduler.swift partial/full decision
  Panel/RefreshKind.swift      RefreshKind, RefreshFrame, frame timings
  Panel/TurnQueue.swift        input queueing during animations
  Panel/PanelModel.swift       CPU reference of the whole panel (tests, docs)
  Settings/Typography.swift
  Settings/ReaderSettings.swift
  EPUB/EPUBBook.swift          EPUBBook, SpineItem, TOCEntry, EPUBError
  EPUB/EPUBArchive.swift       safe extraction into the cache
  EPUB/ContainerParser.swift
  EPUB/OPFParser.swift
  EPUB/NavParser.swift
  EPUB/NCXParser.swift
  EPUB/EPUBLoader.swift
  Library/BookID.swift
  Library/BookFormat.swift
  Library/ReadingPosition.swift
  Library/LibraryIndex.swift   BookRecord, LibraryIndex
  Library/LibraryPersistence.swift
  Library/LibraryScanner.swift
  Reading/PageLocation.swift   PageLocation, StatusInfo, BookProgress
  Reading/PageGeometry.swift
  Reading/StatusLine.swift
  Reading/TOCFlattening.swift  FlatTOCEntry, TOCTarget
  Reading/OverlayLayout.swift  ControlsLayout, ContentsLayout
  Reading/PageCache.swift      small LRU
Sources/EInkRender/
  Support/GrayConversion.swift CGImage <-> GrayImage
  Panel/PanelShaderSource.swift  Metal source as a string (SwiftPM CLI does not compile .metal)
  Panel/PanelRenderer.swift
  Compose/PageComposer.swift   content + status line + overlays -> GrayImage
  Compose/OverlayContent.swift
  Compose/EInkStill.swift      dithered + coloured still image (covers)
  Sources/PageSource.swift     protocol
  Sources/PDFPageSource.swift
  Sources/EPUBPageSource.swift
  EPUB/EPUBPaginator.swift     pool of offscreen WKWebViews
  EPUB/OffscreenWebHost.swift
  Covers/CoverRenderer.swift
  Resources/pagination.js
Sources/EInkReader/
  App/EInkReaderApp.swift
  App/AppDelegate.swift
  App/AppModel.swift
  App/SettingsStore.swift
  Library/LibraryView.swift
  Library/CoverView.swift
  Library/PaperStyle.swift     colours and fonts of the non-panel UI
  Reader/ReaderWindowView.swift
  Reader/PanelView.swift       NSView + CAMetalLayer, input
  Reader/ReaderController.swift
  Settings/SettingsView.swift
Tests/EInkTestSupport/         EPUBFixture (zip builder), PDFFixture, GrayImage helpers
Tests/EInkKitTests/
Tests/EInkRenderTests/
```

`EInkTestSupport` is a regular `.target` under `Tests/` (path set in the manifest) that both test targets depend on.

---

### Task 1: Repository, package and `GrayImage`

**Files:**
- Create: `Package.swift`, `.gitignore`, `CLAUDE.md`, `Sources/EInkKit/Imaging/GrayImage.swift`, `Sources/EInkRender/Support/GrayConversion.swift`, `Sources/EInkReader/App/EInkReaderApp.swift` (placeholder `@main` with an empty `WindowGroup`), `Tests/EInkTestSupport/GrayImageHelpers.swift`
- Test: `Tests/EInkKitTests/GrayImageTests.swift`, `Tests/EInkRenderTests/GrayConversionTests.swift`

**Interfaces:**
- Produces:
  - `public struct GrayImage: Sendable, Equatable { public let width: Int; public let height: Int; public var pixels: [UInt8] }` — row-major, row stride == width.
  - `public init(width: Int, height: Int, pixels: [UInt8])` (precondition `pixels.count == width * height`, both > 0), `public init(width: Int, height: Int, fill: UInt8)`, `public subscript(x: Int, y: Int) -> UInt8 { get set }`, `public var mean: Double` (0…255).
  - `EInkRender`: `extension GrayImage { public init(_ image: CGImage, width: Int, height: Int) }` (draws scaled into a DeviceGray 8-bit context, white background) and `public func makeCGImage() -> CGImage`.
  - Test support: `func gradient(width:height:) -> GrayImage` (horizontal 0→255), `func uniform(_ v: UInt8, width:height:) -> GrayImage`.

- [ ] **Step 1:** `git init -b main` in `~/Documents/Projects/eink-reader`, add `.gitignore` (copy GlassDeck's, drop the `web/` lines), commit the spec and this plan: `docs: add design and implementation plan`. Then `git switch -c feat/reader-v1`.
- [ ] **Step 2:** Write `Package.swift`: tools 6.2, `platforms: [.macOS(.v26)]`, `defaultLocalization: "en"`, dependency `https://github.com/weichsel/ZIPFoundation.git` `from: "0.9.19"`; targets `EInkKit` (deps ZIPFoundation, links Accelerate), `EInkRender` (deps EInkKit, `resources: [.process("Resources")]`, links Metal, PDFKit, WebKit, CoreText, AppKit), executable `EInkReader` (deps EInkRender), `EInkTestSupport` (`path: "Tests/EInkTestSupport"`, deps EInkKit, ZIPFoundation), test targets `EInkKitTests` and `EInkRenderTests` (both depend on `EInkTestSupport`). All targets `swiftSettings: [.swiftLanguageMode(.v6)]`. Add an empty `Sources/EInkRender/Resources/pagination.js` so the resource rule resolves.
- [ ] **Step 3: Write the failing tests**

```swift
@Suite("Gray image") struct GrayImageTests {
    @Test func fillAndSubscript() {
        var image = GrayImage(width: 3, height: 2, fill: 255)
        image[x: 2, y: 1] = 0
        #expect(image.pixels == [255, 255, 255, 255, 255, 0])
        #expect(image[x: 2, y: 1] == 0)
    }
    @Test func mean() { #expect(GrayImage(width: 2, height: 1, pixels: [0, 255]).mean == 127.5) }
}
@Suite("Gray conversion") struct GrayConversionTests {
    @Test func roundTripPreservesPixels() {
        let source = gradient(width: 64, height: 8)
        let back = GrayImage(source.makeCGImage(), width: 64, height: 8)
        #expect(back == source)
    }
    @Test func scalesToRequestedSize() {
        let back = GrayImage(uniform(40, width: 10, height: 10).makeCGImage(), width: 20, height: 5)
        #expect(back.width == 20 && back.height == 5)
        #expect(back.pixels.allSatisfy { abs(Int($0) - 40) <= 1 })
    }
}
```

- [ ] **Step 4:** `swift test` → FAIL (types missing).
- [ ] **Step 5:** Implement `GrayImage` and `GrayConversion` (DeviceGray, `CGImageAlphaInfo.none`, interpolation `.high`).
- [ ] **Step 6:** `swift build && swift test` → all pass; the placeholder app links.
- [ ] **Step 7:** Write `CLAUDE.md` modelled on GlassDeck's: commands (`swift build`, `swift test`, `swift test --filter`, `Scripts/bundle.sh --debug && open ".build/bundle/E-Ink Reader.app"`), layout (the three targets and the import rule for `EInkKit`), the Global Constraints above as invariants.
- [ ] **Step 8:** Commit `chore: scaffold the package with GrayImage`.

### Task 2: Dithering and grain

**Files:**
- Create: `Sources/EInkKit/Imaging/Ditherer.swift`, `Sources/EInkKit/Imaging/GrainTexture.swift`
- Test: `Tests/EInkKitTests/DithererTests.swift`, `Tests/EInkKitTests/GrainTextureTests.swift`

**Interfaces:**
- Consumes: `GrayImage`.
- Produces:
  - `public enum GrayLevels: Int, Codable, Sendable, CaseIterable { case two = 2, four = 4, sixteen = 16 }` with `public var step: Int` (255 / (rawValue − 1): 255, 85, 17).
  - `public enum Ditherer { public static func dither(_ image: GrayImage, levels: GrayLevels) -> GrayImage }`.
  - `public enum GrainTexture { public static func make(width: Int, height: Int, seed: UInt64) -> GrayImage }`.

- [ ] **Step 1: Write the failing tests**

```swift
@Suite("Ditherer") struct DithererTests {
    @Test(arguments: GrayLevels.allCases) func outputOnlyUsesPanelLevels(levels: GrayLevels) {
        let out = Ditherer.dither(gradient(width: 256, height: 32), levels: levels)
        #expect(out.pixels.allSatisfy { Int($0) % levels.step == 0 })
    }
    @Test(arguments: GrayLevels.allCases) func preservesMeanTone(levels: GrayLevels) {
        let source = gradient(width: 256, height: 64)
        #expect(abs(Ditherer.dither(source, levels: levels).mean - source.mean) < 2.6) // 1 %
    }
    @Test func midGrayAtOneBitIsHalfWhite() {
        let out = Ditherer.dither(uniform(128, width: 64, height: 64), levels: .two)
        let white = out.pixels.filter { $0 == 255 }.count
        #expect(abs(Double(white) / 4096 - 0.5) < 0.03)
    }
    @Test func exactLevelsAreUntouched() {
        let source = uniform(170, width: 16, height: 16) // 10 × 17
        #expect(Ditherer.dither(source, levels: .sixteen) == source)
    }
}
@Suite("Grain") struct GrainTextureTests {
    @Test func sameSeedSameTexture() { #expect(GrainTexture.make(width: 32, height: 32, seed: 7) == GrainTexture.make(width: 32, height: 32, seed: 7)) }
    @Test func centredAroundMidGray() { #expect(abs(GrainTexture.make(width: 128, height: 128, seed: 1).mean - 127.5) < 4) }
}
```

- [ ] **Step 2:** `swift test --filter Ditherer` → FAIL.
- [ ] **Step 3:** Implement `Ditherer.dither` with `vImageConvert_Planar8toPlanar1/2/4` using `kvImageConvert_DitherFloydSteinberg`, then `vImageConvert_Planar1/2/4toPlanar8` back (it replicates bits, so 0xF → 0xFF, giving the multiples of `step`). Destination row bytes for the packed formats: `(width * bits + 7) / 8`. Query and allocate the temp buffer with `kvImageGetTempBufferSize`. If the tests show vImage biasing the mean (it may truncate rather than round to the nearest level), replace it with a serpentine Floyd–Steinberg written in Swift over `[Int16]` error rows: the tests decide, not the API. Implement `GrainTexture` with SplitMix64, uniform bytes.
- [ ] **Step 4:** `swift test` → PASS.
- [ ] **Step 5:** Commit `feat(kit): dither pages to e-ink gray levels`.

### Task 3: Panel parameters, maths and refresh logic

**Files:**
- Create: `Sources/EInkKit/Panel/PanelParameters.swift`, `PanelMath.swift`, `RefreshKind.swift`, `RefreshScheduler.swift`, `TurnQueue.swift`, `PanelModel.swift`
- Test: `Tests/EInkKitTests/PanelMathTests.swift`, `RefreshSchedulerTests.swift`, `TurnQueueTests.swift`, `PanelModelTests.swift`

**Interfaces:**
- Consumes: `GrayImage`, `GrayLevels`.
- Produces:
  - `public struct RGB: Codable, Sendable, Equatable { public var r, g, b: Float }`
  - `public struct PanelParameters: Codable, Sendable, Equatable` with `grayLevels: GrayLevels`, `pixelScale: Int` (1 or 2), `ghostStrength: Float`, `ghostDecay: Float`, `ghostCap: Float`, `fullRefreshInterval: Int`, `paperTone: Float` (0 neutral … 1 warm), `grain: Float`; computed `paperColor: RGB` = lerp((0.93, 0.93, 0.92), (0.94, 0.91, 0.84), paperTone), `inkColor: RGB` = (0.15, 0.15, 0.16).
  - Presets (exact values): `.faithful` = (sixteen, 1, 0.06, 0.85, 0.12, 6, 0.6, 0.025); `.pronounced` = (four, 2, 0.10, 0.90, 0.20, 6, 0.6, 0.045); `.pronouncedOneBit` = same as `.pronounced` with `.two`.
  - `public enum RefreshKind: Sendable { case partial, full }`, `public enum RefreshFrame: Sendable, Equatable { case flickerInverse, approach, settled, solidBlack, solidWhite }`, `extension RefreshKind { public var frames: [(frame: RefreshFrame, hold: Duration)] }` — partial: `[(.flickerInverse, 60 ms), (.approach, 60 ms), (.settled, .zero)]`; full: `[(.solidBlack, 160 ms), (.solidWhite, 160 ms), (.settled, .zero)]`.
  - `public enum PanelMath` (all `Float` in 0…1):
    - `static func isChanged(previousTarget: Float, newTarget: Float) -> Bool` — `abs(Δ) > 1/512`.
    - `static func residueAfterPartial(residue: Float, previousTarget: Float, newTarget: Float, parameters: PanelParameters) -> Float` — changed: `clamp(decay·residue + strength·(previousTarget − newTarget), −cap, cap)`; unchanged: `residue` (an undriven pixel keeps its ghost).
    - `static func shown(target: Float, residue: Float) -> Float` — `clamp(target + residue, 0, 1)`.
    - `static func frameValue(_ frame: RefreshFrame, previousShown: Float, target: Float, newResidue: Float, changed: Bool) -> Float` — flickerInverse: changed ? `mix(previousShown, 1 − target, 0.5)` : previousShown; approach: changed ? `mix(previousShown, target, 0.6)` : previousShown; settled: `shown(target, newResidue)`; solidBlack 0; solidWhite 1.
    - `static func colour(value: Float, noise: Float, parameters: PanelParameters) -> RGB` — `mix(ink, paper, value) + grain·(noise − 0.5)` per channel, clamped.
  - `public struct RefreshScheduler: Sendable { public init(interval: Int); public mutating func next(forceFull: Bool = false) -> RefreshKind; public mutating func reset() }` — first call after init/reset is `.full`; then `.partial` until `interval` partials have been shown, then `.full`, which restarts the count.
  - `public struct TurnQueue: Sendable { public enum Turn: Sendable, Equatable { case forward, backward }; public private(set) var isAnimating: Bool; public mutating func request(_ turn: Turn) -> Turn?; public mutating func animationFinished() -> Turn? }`
  - `public struct PanelModel: Sendable { public init(width: Int, height: Int, parameters: PanelParameters); public mutating func refresh(to page: GrayImage, kind: RefreshKind) -> [[Float]] }` — returns one value array per frame of `kind.frames`, updates targets/residue (full refresh sets residue to 0). Before the first refresh the panel is all white with zero residue.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func residueAccumulatesAndCaps() {
    let p = PanelParameters.faithful
    var r: Float = 0
    for _ in 0..<20 { r = PanelMath.residueAfterPartial(residue: r, previousTarget: 0, newTarget: 1, parameters: p) }
    #expect(r < 0 && r >= -p.ghostCap)
    #expect(PanelMath.residueAfterPartial(residue: 0, previousTarget: 0, newTarget: 1, parameters: p) == -0.06)
}
@Test func unchangedPixelKeepsItsGhost() {
    #expect(PanelMath.residueAfterPartial(residue: 0.05, previousTarget: 0.5, newTarget: 0.5, parameters: .faithful) == 0.05)
}
@Test func flickerGoesTowardInverseOnlyWhereChanged() {
    #expect(PanelMath.frameValue(.flickerInverse, previousShown: 1, target: 0, newResidue: 0, changed: true) == 1)   // mix(1, 1, .5)
    #expect(PanelMath.frameValue(.flickerInverse, previousShown: 0, target: 1, newResidue: 0, changed: true) == 0)
    #expect(PanelMath.frameValue(.approach, previousShown: 0.3, target: 1, newResidue: 0, changed: false) == 0.3)
}
@Test func colourEndsAreInkAndPaper() {
    let p = PanelParameters.faithful
    #expect(PanelMath.colour(value: 0, noise: 0.5, parameters: p) == p.inkColor)
    #expect(PanelMath.colour(value: 1, noise: 0.5, parameters: p) == p.paperColor)
}
@Test func schedulerFullEverySixth() {
    var s = RefreshScheduler(interval: 6)
    let kinds = (0..<14).map { _ in s.next() }
    #expect(kinds == [.full] + Array(repeating: .partial, count: 6) + [.full] + Array(repeating: .partial, count: 6))
    #expect(s.next(forceFull: true) == .full)
    s.reset(); #expect(s.next() == .full)
}
// Review Focus 4
@Test func holdingTheKeyQueuesExactlyOneTurn() {
    var q = TurnQueue()
    #expect(q.request(.forward) == .forward)
    for _ in 0..<30 { #expect(q.request(.forward) == nil) }
    #expect(q.animationFinished() == .forward)
    #expect(q.animationFinished() == nil)
    #expect(!q.isAnimating)
}
@Test func laterRequestReplacesPendingOne() {
    var q = TurnQueue(); _ = q.request(.forward); _ = q.request(.forward); _ = q.request(.backward)
    #expect(q.animationFinished() == .backward)
}
@Test func fullRefreshClearsGhosting() {
    var m = PanelModel(width: 2, height: 1, parameters: .faithful)
    _ = m.refresh(to: GrayImage(width: 2, height: 1, pixels: [0, 255]), kind: .full)
    let partial = m.refresh(to: GrayImage(width: 2, height: 1, pixels: [255, 255]), kind: .partial)
    #expect(partial.last! == [1 - 0.06, 1])            // ghost of the black pixel, clamped shown
    let full = m.refresh(to: GrayImage(width: 2, height: 1, pixels: [255, 255]), kind: .full)
    #expect(full.map(\.first!) == [0, 1, 1])
}
```

Note in the `fullRefreshClearsGhosting` assertion: `shown = clamp(1 + (−0.06)) = 0.94`. Compare with a tolerance helper `≈` (1e-5) from `EInkTestSupport`.

- [ ] **Step 2:** `swift test --filter "Panel|Refresh|Turn"` → FAIL.
- [ ] **Step 3:** Implement the six files with the signatures and formulas above. `PanelModel` stores `target: [Float]` and `residue: [Float]`; `previousShown` for each frame comes from the state before the refresh.
- [ ] **Step 4:** `swift test` → PASS.
- [ ] **Step 5:** Commit `feat(kit): model the e-ink panel, refreshes and turn queue`.

### Task 4: EPUB parsing and safe extraction

**Files:**
- Create: `Sources/EInkKit/EPUB/*.swift` (see File Structure), `Tests/EInkTestSupport/EPUBFixture.swift`
- Test: `Tests/EInkKitTests/EPUBLoaderTests.swift`, `OPFParserTests.swift`, `TOCParserTests.swift`

**Interfaces:**
- Produces:
  - `public struct EPUBBook: Sendable, Equatable { title: String; authors: [String]; language: String?; rootURL: URL; spine: [SpineItem]; toc: [TOCEntry]; coverURL: URL? }`
  - `public struct SpineItem: Sendable, Equatable { id: String; url: URL; mediaType: String; linear: Bool; byteSize: Int }` (`url` is an absolute file URL; `byteSize` 0 if the file is missing).
  - `public struct TOCEntry: Sendable, Equatable { title: String; url: URL; fragment: String?; spineIndex: Int?; children: [TOCEntry] }`
  - `public enum EPUBError: Error, Equatable { case notAZip, missingContainer, missingPackage(String), malformedPackage(String), emptySpine, unsafeEntry(String) }`
  - `public enum EPUBLoader { public static func load(_ fileURL: URL, id: BookID, cacheDirectory: URL) throws -> EPUBBook }` — extracts into `cacheDirectory/<id.rawValue>/` unless a `.complete` marker file is there; extraction goes to a temp sibling directory renamed into place at the end.
  - Internal: `ContainerParser.packagePath(_ data: Data) throws -> String`, `OPFParser.parse(_ data: Data) throws -> PackageDocument` (metadata, manifest by id with href/mediaType/properties, spine idrefs with linear flag, spine `toc` attribute, nav href = item with property `nav`, cover id = item with property `cover-image` or `<meta name="cover" content=…>`), `NavParser.parse(_ data: Data, baseURL: URL) -> [TOCEntry]` (the `nav` with `epub:type="toc"`, nested `ol/li/a`), `NCXParser.parse(_ data: Data, baseURL: URL) -> [TOCEntry]` (nested `navPoint`). All with Foundation `XMLParser`, namespace-aware.
  - Test support: `struct EPUBFixture { var files: [String: String]; static func minimal(chapters: Int, paragraphsPerChapter: Int, version: Int = 3) -> EPUBFixture; func write(to url: URL) throws }` — writes `mimetype` first and stored, everything else deflated.
- `BookID` is defined in Task 5; to keep this task self-contained, Task 4 creates `Library/BookID.swift` with only `public struct BookID: Hashable, Codable, Sendable, RawRepresentable { public let rawValue: String }`, and Task 5 adds `make(for:)`.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func loadsEPUB3() throws {
    let book = try loadFixture(.minimal(chapters: 3, paragraphsPerChapter: 5))
    #expect(book.title == "Fixture Book")
    #expect(book.authors == ["Ada Fixture"])
    #expect(book.spine.count == 3 && book.spine.allSatisfy(\.linear))
    #expect(book.toc.map(\.title) == ["Chapter 1", "Chapter 2", "Chapter 3"])
    #expect(book.toc[1].spineIndex == 1)
}
@Test func fallsBackToNCXForEPUB2() throws {
    let book = try loadFixture(.minimal(chapters: 2, paragraphsPerChapter: 1, version: 2))
    #expect(book.toc.map(\.title) == ["Chapter 1", "Chapter 2"])
}
@Test func nestedNCXAndFragments() {
    let entries = NCXParser.parse(Data(nestedNCX.utf8), baseURL: URL(fileURLWithPath: "/b/OEBPS/"))
    #expect(entries[0].children.map(\.title) == ["1.1", "1.2"])
    #expect(entries[0].children[1].fragment == "sec2")
    #expect(entries[0].children[1].url.lastPathComponent == "ch 1.xhtml")   // from ch%201.xhtml#sec2
}
// Review Focus 1
@Test func bookWithoutAnyTOCStillOpens() throws {
    var f = EPUBFixture.minimal(chapters: 2, paragraphsPerChapter: 1); f.removeTOC()
    #expect(try loadFixture(f).toc.isEmpty)
}
@Test func nonLinearItemsAreKeptButMarked() throws {
    var f = EPUBFixture.minimal(chapters: 3, paragraphsPerChapter: 1); f.markNonLinear(index: 2)
    #expect(try loadFixture(f).spine[2].linear == false)
}
@Test func missingManifestFileHasZeroSize() throws {
    var f = EPUBFixture.minimal(chapters: 2, paragraphsPerChapter: 1); f.files["OEBPS/ch2.xhtml"] = nil
    #expect(try loadFixture(f).spine[1].byteSize == 0)
}
@Test func zipSlipEntryIsRejected() throws {
    var f = EPUBFixture.minimal(chapters: 1, paragraphsPerChapter: 1); f.files["../../evil.txt"] = "x"
    #expect(throws: EPUBError.unsafeEntry("../../evil.txt")) { try loadFixture(f) }
}
// Review Focus 5
@Test func notAZip() throws {
    let url = tempURL("fake.epub"); try Data("hello".utf8).write(to: url)
    #expect(throws: EPUBError.notAZip) { try EPUBLoader.load(url, id: BookID(rawValue: "x"), cacheDirectory: tempDir()) }
}
@Test func coverFromEPUB2Meta() throws { /* fixture with <meta name="cover" content="cover-img"/> → book.coverURL?.lastPathComponent == "cover.png" */ }
```

`EPUBFixture` gains `removeTOC()` and `markNonLinear(index:)`; `loadFixture` writes to a temp file and loads with a fresh temp cache directory.

- [ ] **Step 2:** `swift test --filter EPUB` → FAIL.
- [ ] **Step 3:** Implement. Hrefs are resolved against the OPF's directory, percent-decoded, split into path and fragment. `spineIndex` on TOC entries matches by standardized file URL. Zip-slip: reject any entry whose standardized destination is not inside the extraction root.
- [ ] **Step 4:** `swift test` → PASS.
- [ ] **Step 5:** Commit `feat(kit): parse and extract EPUB 2 and 3 books`.

### Task 5: Library model, identity and persistence

**Files:**
- Create: `Sources/EInkKit/Library/{BookFormat,ReadingPosition,LibraryIndex,LibraryPersistence,LibraryScanner}.swift`, modify `BookID.swift`
- Test: `Tests/EInkKitTests/LibraryTests.swift`

**Interfaces:**
- Produces:
  - `extension BookID { public static func make(for url: URL) throws -> BookID }` — hex SHA-256 (CryptoKit) of the file size as 8 little-endian bytes followed by the first 65 536 bytes.
  - `public enum BookFormat: String, Codable, Sendable { case epub, pdf; public init?(url: URL) }` (extension, case-insensitive).
  - `public enum ReadingPosition: Codable, Sendable, Equatable { case pdf(page: Int); case epub(spineIndex: Int, progression: Double); public func clamped(pdfPageCount: Int) -> ReadingPosition; public func clamped(spineCount: Int) -> ReadingPosition }` — clamps index into range and progression into 0…1; a position of the other format is returned unchanged.
  - `public struct BookRecord: Codable, Sendable, Equatable, Identifiable { public var id: BookID; url: URL; format: BookFormat; title: String; author: String?; position: ReadingPosition?; lastOpened: Date? }`
  - `public struct LibraryIndex: Codable, Sendable, Equatable { public var records: [BookID: BookRecord]; public mutating func upsert(_ r: BookRecord); public func sortedForDisplay() -> [BookRecord] }` — `upsert` keeps an existing position and `lastOpened` when the incoming record has none; sorted by `lastOpened` descending, then never-opened books by title.
  - `public struct LibraryPersistence: Sendable { public init(fileURL: URL); public func load() -> LibraryIndex; public func save(_ index: LibraryIndex) throws }` — missing file → empty; undecodable file → renamed to `library.corrupt-<timestamp>.json`, empty index returned; `save` writes atomically.
  - `public enum LibraryScanner { public static func bookFiles(in folder: URL) throws -> [URL] }` — recursive, skips hidden files and package contents, keeps `.epub`/`.pdf`, sorted by `localizedStandardCompare` of the path.

- [ ] **Step 1: Write the failing tests** — `idIgnoresPath` (same bytes in two paths → same id; one byte changed → different id); `upsertKeepsPosition`; `sortedForDisplay` order; `persistenceRoundTrip`; `corruptFileIsSetAside` (write `"{"`, load → empty, a `library.corrupt-*.json` exists); `scannerFindsBooksRecursivelyAndSkipsHidden`; Review Focus 2: `#expect(ReadingPosition.epub(spineIndex: 9, progression: 1.4).clamped(spineCount: 3) == .epub(spineIndex: 2, progression: 1))`, `#expect(ReadingPosition.pdf(page: 500).clamped(pdfPageCount: 12) == .pdf(page: 11))`, `#expect(ReadingPosition.pdf(page: -1).clamped(pdfPageCount: 12) == .pdf(page: 0))`; Review Focus 5: `BookID.make(for:)` on a missing file throws.
- [ ] **Step 2:** `swift test --filter Library` → FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** `swift test` → PASS.
- [ ] **Step 5:** Commit `feat(kit): add the library index and reading positions`.

### Task 6: Reading geometry, status line, TOC flattening, overlays, cache

**Files:**
- Create: `Sources/EInkKit/Reading/*.swift`, `Sources/EInkKit/Settings/{Typography,ReaderSettings}.swift`
- Test: `Tests/EInkKitTests/{PageGeometryTests,StatusLineTests,OverlayLayoutTests,PageCacheTests,SettingsTests}.swift`

**Interfaces:**
- Consumes: `PanelParameters`, `TOCEntry`.
- Produces:
  - `public struct Typography: Codable, Sendable, Equatable` — `fontFamily = "Iowan Old Style"`, `fontSize = 19.0`, `lineHeight = 1.5`, `margin = 48.0`; `static let fontFamilies = ["Iowan Old Style", "New York", "Georgia", "Palatino", "Charter", "Avenir Next", "Helvetica Neue"]`; ranges `fontSize 12...32`, `lineHeight 1.2...2.0`, `margin 16...96`; `func clamped() -> Typography`.
  - `public enum PanelPreset: String, Codable, Sendable, CaseIterable { case faithful, pronounced, pronouncedOneBit, custom }`
  - `public struct ReaderSettings: Codable, Sendable, Equatable { typography: Typography; preset: PanelPreset = .faithful; customPanel: PanelParameters = .faithful; libraryFolder: URL?; var panel: PanelParameters { get } }` — decoding fills any missing key with its default (custom `init(from:)` using `decodeIfPresent`).
  - `public enum PageLocation: Hashable, Sendable { case pdf(page: Int); case epub(spineIndex: Int, page: Int) }`
  - `public struct StatusInfo: Sendable, Equatable { chapterTitle: String?; page: Int; pageCount: Int; bookProgress: Double? }` (page 1-based for display).
  - `public enum BookProgress { public static func fraction(spineByteSizes: [Int], spineIndex: Int, progression: Double) -> Double }` — bytes before the item plus `progression ×` its bytes, over the total; 0 if the total is 0.
  - `public enum StatusLine { public static func trailing(_ s: StatusInfo) -> String }` — `"12 / 30 · 37%"`, or `"47 / 312"` when `bookProgress` is nil; percent rounded down.
  - `public struct PageGeometry: Sendable, Equatable { public init(viewSize: CGSize, backingScale: CGFloat, pixelScale: Int, margin: Double); panelWidth: Int; panelHeight: Int; contentRect: CGRect; statusRect: CGRect; panelPixelsPerPoint: CGFloat }` — `panelPixelsPerPoint = backingScale / pixelScale`; `panelWidth`/`panelHeight` = `floor(viewSize × panelPixelsPerPoint)` (plain `Int`s, not a tuple, so `Equatable` can be synthesized); status band height = `round(28 × ppp)` at the bottom; content rect = panel inset by `round(margin × ppp)` on left/right/top and sits above the status band.
  - `public enum TOCTarget: Hashable, Sendable { case epub(spineIndex: Int, fragment: String?); case pdf(page: Int) }`, `public struct FlatTOCEntry: Sendable, Hashable { title: String; depth: Int; target: TOCTarget }`, `public enum TOCFlattening { public static func flatten(_ entries: [TOCEntry]) -> [FlatTOCEntry] }` (depth-first; entries without `spineIndex` are dropped, their children kept).
  - `public enum ControlAction: Sendable, CaseIterable { case library, contents, fullRefresh, settings }`; `public struct ControlsLayout { public init(geometry: PageGeometry); public let barRect: CGRect; public let buttons: [(action: ControlAction, rect: CGRect)]; public func action(at point: CGPoint) -> ControlAction? }` — bar height `round(44 × ppp)` across the top, four equal buttons in `allCases` order.
  - `public struct ContentsLayout { public init(geometry: PageGeometry, entryCount: Int); public let rowHeight: CGFloat /* round(30 × ppp) */; public let rowsPerPage: Int; public var pageCount: Int; public func rows(onPage: Int) -> Range<Int>; public func entryIndex(at point: CGPoint, page: Int) -> Int?; public func page(containing index: Int) -> Int }` — header band of `round(56 × ppp)`, rows below it inside `contentRect`.
  - `public struct PageCache<Key: Hashable, Value> { public init(capacity: Int); public mutating func value(for: Key) -> Value?; public mutating func insert(_ v: Value, for: Key); public mutating func removeAll() }` — LRU.

- [ ] **Step 1: Write the failing tests** — key assertions:

```swift
@Test func retinaFaithfulGeometry() {
    let g = PageGeometry(viewSize: CGSize(width: 1440, height: 900), backingScale: 2, pixelScale: 1, margin: 48)
    #expect(g.panelWidth == 2880 && g.panelHeight == 1800)
    #expect(g.contentRect == CGRect(x: 96, y: 96, width: 2688, height: 1800 - 96 - 56))
    #expect(g.statusRect == CGRect(x: 0, y: 1744, width: 2880, height: 56))
}
// Review Focus 3: same window on the 1× external display
@Test func externalDisplayGeometryDiffers() {
    let retina = PageGeometry(viewSize: CGSize(width: 1440, height: 900), backingScale: 2, pixelScale: 1, margin: 48)
    let external = PageGeometry(viewSize: CGSize(width: 1440, height: 900), backingScale: 1, pixelScale: 1, margin: 48)
    #expect(retina != external && external.panelWidth == 1440)
}
@Test func pronouncedHalvesPanelResolution() {
    #expect(PageGeometry(viewSize: CGSize(width: 1440, height: 900), backingScale: 2, pixelScale: 2, margin: 48).panelWidth == 1440)
}
@Test func statusText() {
    #expect(StatusLine.trailing(StatusInfo(chapterTitle: "III", page: 12, pageCount: 30, bookProgress: 0.379)) == "12 / 30 · 37%")
    #expect(StatusLine.trailing(StatusInfo(chapterTitle: nil, page: 47, pageCount: 312, bookProgress: nil)) == "47 / 312")
}
@Test func bookProgress() { #expect(BookProgress.fraction(spineByteSizes: [100, 300], spineIndex: 1, progression: 0.5) == 0.625) }
@Test func controlsHitTesting() { /* center of each button rect maps to its action; a point below barRect → nil */ }
@Test func contentsPaging() { /* 45 entries, rowsPerPage computed; page(containing: 44) == pageCount - 1; rows(onPage: last) ends at 45 */ }
@Test func settingsDecodeWithMissingKeys() throws {
    let s = try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"preset":"pronounced"}"#.utf8))
    #expect(s.preset == .pronounced && s.typography == Typography() && s.panel == .pronounced)
}
@Test func lruEvictsOldest() { /* capacity 2: insert a, b, read a, insert c → b evicted */ }
```

- [ ] **Step 2:** `swift test` → FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** `swift test` → PASS.
- [ ] **Step 5:** Commit `feat(kit): add reading geometry, settings and overlay layouts`.

### Task 7: Page composition, PDF source and covers

**Files:**
- Create: `Sources/EInkRender/Compose/{PageComposer,OverlayContent,EInkStill}.swift`, `Sources/EInkRender/Sources/{PageSource,PDFPageSource}.swift`, `Sources/EInkRender/Covers/CoverRenderer.swift`, `Tests/EInkTestSupport/PDFFixture.swift`
- Test: `Tests/EInkRenderTests/{PageComposerTests,PDFPageSourceTests,CoverRendererTests}.swift`

**Interfaces:**
- Consumes: `GrayImage`, `Ditherer`, `GrainTexture`, `PanelMath`, `PageGeometry`, `StatusInfo`, `StatusLine`, `ControlsLayout`, `ContentsLayout`, `FlatTOCEntry`, `PageLocation`, `ReadingPosition`, `TOCTarget`, `Typography`.
- Produces:
  - `public enum OverlayContent: Sendable, Hashable { case controls(title: String); case contents(entries: [FlatTOCEntry], page: Int, selected: Int?, current: Int?); case message(title: String, detail: String) }`
  - `public enum PageComposer { public static func compose(content: CGImage?, geometry: PageGeometry, status: StatusInfo?, overlay: OverlayContent?) -> GrayImage }` — white panel; content scaled into `contentRect` preserving aspect, centred; status line in `statusRect`: chapter title left (truncated with "…" to 60 % of the width), `StatusLine.trailing` right, system serif at `11 × ppp` px, gray 0x40; controls: white bar, 2 px black bottom rule, labels "Library", "Contents", "Refresh", "Settings" centred in their rects; contents: full white sheet, header "Contents", rows indented by `depth × 24 × ppp`, `selected` row inverted (black fill, white text), `current` row marked with "▸"; message: title and detail centred. Text with CoreText in a flipped context.
  - `@MainActor public protocol PageSource: AnyObject` with: `var title: String { get }`, `var tableOfContents: [FlatTOCEntry] { get }`, `func layout(geometry: PageGeometry, typography: Typography) async throws`, `func content(at: PageLocation) async throws -> CGImage`, `func location(after: PageLocation) async throws -> PageLocation?`, `func location(before: PageLocation) async throws -> PageLocation?`, `func location(for: ReadingPosition) async throws -> PageLocation`, `func position(for: PageLocation) async throws -> ReadingPosition`, `func location(for: TOCTarget) async throws -> PageLocation`, `func status(for: PageLocation) -> StatusInfo`.
  - `public final class PDFPageSource: PageSource { public init(url: URL) throws }` — throws `PDFSourceError.unreadable` / `.locked` (`PDFDocument.isLocked`). Renders with `CGPDFPage` on a background task into a gray context at the content size (fit, centred, white). Ignores typography. TOC from `PDFDocument.outlineRoot` (depth-first, destinations mapped to page indexes). Status: chapter title = deepest outline entry starting at or before the page, else nil; `bookProgress` nil.
  - `public enum EInkStill { public static func image(from page: GrayImage, parameters: PanelParameters, seed: UInt64 = 1) -> CGImage }` — dithers, colours each pixel with `PanelMath.colour` and a `GrainTexture`, RGB 8-bit.
  - `public enum CoverRenderer { public static func cover(for record: BookRecord, epub: EPUBBook?, size: (width: Int, height: Int)) async -> GrayImage }` — EPUB cover image if any, else PDF first page, else a typographic cover (title centred in serif, author below, thin double frame); never throws.

- [ ] **Step 1: Write the failing tests** — `statusLineDrawsOnlyInStatusBand` (compose with nil content and a status: some pixel < 128 inside `statusRect`, none above it); `contentIsCentredAndFitted` (a black 100×100 content in a wide content rect: the black area's bounding box is centred within ±1 px); `selectedContentsRowIsInverted` (middle pixel of the selected row's left padding < 64); `pdfPageCountAndTOC` (PDFFixture with 3 pages and outline "One"/"Two" at pages 0/2 → `tableOfContents.map(\.target) == [.pdf(page: 0), .pdf(page: 2)]`, `location(after: .pdf(page: 2)) == nil`, `status(for: .pdf(page: 1)).chapterTitle == "One"`); Review Focus 2: `location(for: .pdf(page: 99)) == .pdf(page: 2)`; Review Focus 5: `#expect(throws: PDFSourceError.locked)` for an encrypted fixture (`PDFFixture.encrypted(password:)` writes with `kCGPDFContextUserPassword`) and `.unreadable` for a text file; `typographicCoverHasInk` (no EPUB, missing file → cover has some pixel < 128).
- [ ] **Step 2:** `swift test --filter "Compose|PDF|Cover"` → FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** `swift test` → PASS.
- [ ] **Step 5:** Commit `feat(render): compose pages, read PDFs and draw covers`.

### Task 8: Metal panel renderer

**Files:**
- Create: `Sources/EInkRender/Panel/{PanelShaderSource,PanelRenderer}.swift`
- Test: `Tests/EInkRenderTests/PanelRendererTests.swift`

**Interfaces:**
- Consumes: `PanelParameters`, `PanelMath` (formulas mirrored exactly), `RefreshKind`, `RefreshFrame`, `GrayImage`, `GrainTexture`, `PageGeometry`.
- Produces:
  - `@MainActor public final class PanelRenderer { public init(device: MTLDevice) throws; public func configure(geometry: PageGeometry, drawableSize: (width: Int, height: Int), parameters: PanelParameters); public func beginRefresh(to page: GrayImage, kind: RefreshKind); public func encode(_ frame: RefreshFrame, to target: MTLTexture, in commandBuffer: MTLCommandBuffer); public func frameValues(_ frame: RefreshFrame) async -> [Float] }`
  - `configure` (re)allocates textures when sizes or `pixelScale` change and resets the panel to white with zero residue; parameter-only changes keep textures. Textures: `previousTarget`, `target` (`r8Unorm`, panel size), `oldResidue`, `newResidue` (`r16Float`, panel size, ping-pong), `grain` (`r8Unorm`, drawable size, seed 1).
  - `beginRefresh` uploads the page, runs compute kernel `updateResidue` (partial: `PanelMath.residueAfterPartial` per pixel; full: 0).
  - `encode` draws a full-screen triangle; fragment `present` samples panel textures with nearest filtering at `pixel / pixelScale`-mapped coordinates, computes `frameValue`, then `colour` with the grain sample, output to `bgra8Unorm` (the layer is tagged sRGB, values are already sRGB-encoded).
  - `frameValues` is the test hook: renders the pre-colour value into an `r32Float` offscreen texture and reads it back.
  - Shader is compiled at runtime with `device.makeLibrary(source:options:)`; a compile failure throws `PanelRendererError.shaderCompilation(String)`.

- [ ] **Step 1: Write the failing test** — equivalence with the CPU reference:

```swift
@Test @MainActor func matchesCPUModel() async throws {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let renderer = try PanelRenderer(device: device)
    let geometry = PageGeometry(viewSize: CGSize(width: 16, height: 16), backingScale: 1, pixelScale: 1, margin: 0)
    renderer.configure(geometry: geometry, drawableSize: (16, 16), parameters: .faithful)
    var model = PanelModel(width: 16, height: 16, parameters: .faithful)
    var rng = SeededRNG(seed: 3)
    for kind in [RefreshKind.full, .partial, .partial, .partial, .full, .partial] {
        let page = Ditherer.dither(randomImage(16, 16, using: &rng), levels: .sixteen)
        let expected = model.refresh(to: page, kind: kind)
        renderer.beginRefresh(to: page, kind: kind)
        for (i, step) in kind.frames.enumerated() {
            let gpu = await renderer.frameValues(step.frame)
            #expect(zip(gpu, expected[i]).allSatisfy { abs($0 - $1) < 0.002 })   // r16Float precision
        }
    }
}
@Test @MainActor func resizeResetsToWhite() async throws { /* configure 16×16, refresh black page full, configure 32×32 → frameValues(.settled) all == 1 */ }
```

- [ ] **Step 2:** `swift test --filter PanelRenderer` → FAIL.
- [ ] **Step 3:** Implement shader source and renderer.
- [ ] **Step 4:** `swift test` → PASS.
- [ ] **Step 5:** Commit `feat(render): composite e-ink refresh frames on the GPU`.

### Task 9: EPUB paginator and page source

**Files:**
- Create: `Sources/EInkRender/EPUB/{EPUBPaginator,OffscreenWebHost}.swift`, `Sources/EInkRender/Sources/EPUBPageSource.swift`, fill `Sources/EInkRender/Resources/pagination.js`
- Test: `Tests/EInkRenderTests/EPUBPageSourceTests.swift`

**Interfaces:**
- Consumes: `EPUBBook`, `PageGeometry`, `Typography`, `PageLocation`, `ReadingPosition`, `BookProgress`, `TOCFlattening`, `PageSource`, `PageCache`.
- Produces:
  - `@MainActor final class OffscreenWebHost` — one borderless `NSWindow` at origin (−20 000, −20 000), `orderFrontRegardless()`, `isReleasedWhenClosed = false`, hosting web views (snapshots of views outside a window come back blank).
  - `@MainActor final class EPUBPaginator { init(host: OffscreenWebHost, book: EPUBBook); func configure(pageSizePoints: CGSize, typography: Typography); func pageCount(spineIndex: Int) async throws -> Int; func snapshot(spineIndex: Int, page: Int) async throws -> CGImage; func offset(spineIndex: Int, page: Int) async throws -> Int; func totalLength(spineIndex: Int) async throws -> Int; func page(spineIndex: Int, offset: Int) async throws -> Int; func page(spineIndex: Int, fragment: String) async throws -> Int }` — a pool of 2 `WKWebView`s keyed by spine index, least-recently-used one is reused; each load injects `pagination.js` as a user script at document end and waits for `window.__eink.ready` (layout done and `document.fonts.ready`). Web view frame in points = `contentRect.size / panelPixelsPerPoint`.
  - `pagination.js` defines `window.__eink` with `apply(css)` (injects a `<style id="eink">`), `pageCount()`, `goTo(page)`, `offsetAtPage(page)`, `pageForOffset(offset)`, `pageForFragment(id)`, `totalLength()`. Layout: `html { height: Hpx; column-width: Wpx; column-gap: 0; column-fill: auto; overflow: hidden }`, `body { margin: 0 }`, typography rules with `!important` on `body, body *` except `pre, code, kbd, samp` (font family, size in px = points, line height), `* { color: #000 !important; background: transparent !important }`, `img, svg { max-width: 100%; max-height: Hpx; break-inside: avoid; }`. Paging moves `scrollLeft` by `W`; `pageCount = round(scrollWidth / W)`. Offsets count characters of text nodes in document order (TreeWalker); `offsetAtPage` uses `document.caretRangeFromPoint` at the top-left of the page, probing down the page's first lines until it hits a text node; `pageForOffset` places a collapsed range at the offset and divides its `getClientRects()[0].left + scrollLeft` by `W`.
  - `public final class EPUBPageSource: PageSource { public init(book: EPUBBook, host: OffscreenWebHost) }` — reading order is linear spine items only; `location(after:)` crosses to the next linear item's page 0; `location(before:)` to the previous item's last page; positions are `.epub(spineIndex, progression: offset / totalLength)`; `location(for:)` clamps (Review Focus 2) then maps progression → offset → page; status chapter title = last flat TOC entry whose spine index ≤ current; `bookProgress` via `BookProgress.fraction` with spine byte sizes. Page counts are cached per (spine index, layout generation); `layout(geometry:typography:)` bumps the generation.

- [ ] **Step 1: Write the failing tests** (`@MainActor`, call `_ = NSApplication.shared` in the suite's `init`; fixture `minimal(chapters: 3, paragraphsPerChapter: 60)`, geometry 600×800 points at scale 2):

```swift
@Test func longChapterSplitsIntoPages() async throws { #expect(try await paginator.pageCount(spineIndex: 0) >= 3) }
@Test func snapshotHasText() async throws {
    let page = GrayImage(try await source.content(at: .epub(spineIndex: 0, page: 1)), width: 300, height: 400)
    #expect(page.pixels.contains { $0 < 100 })
}
@Test func positionRoundTrip() async throws {
    let loc = PageLocation.epub(spineIndex: 1, page: 2)
    #expect(try await source.location(for: try await source.position(for: loc)) == loc)
}
// Review Focus 3: repagination keeps the reading position
@Test func biggerFontKeepsPosition() async throws {
    let before = try await source.position(for: .epub(spineIndex: 1, page: 3))
    try await source.layout(geometry: geometry, typography: Typography(fontSize: 28))
    let loc = try await source.location(for: before)
    guard case .epub(1, let page) = loc else { Issue.record("wrong chapter"); return }
    let start = try await paginator.offset(spineIndex: 1, page: page)
    let next = page + 1 < (try await paginator.pageCount(spineIndex: 1)) ? try await paginator.offset(spineIndex: 1, page: page + 1) : .max
    guard case .epub(_, let p) = before else { return }
    let offset = Int(p * Double(try await paginator.totalLength(spineIndex: 1)))
    #expect(start <= offset && offset < next)
}
@Test func crossesChapterBoundary() async throws {
    let last = try await paginator.pageCount(spineIndex: 0) - 1
    #expect(try await source.location(after: .epub(spineIndex: 0, page: last)) == .epub(spineIndex: 1, page: 0))
    #expect(try await source.location(before: .epub(spineIndex: 1, page: 0)) == .epub(spineIndex: 0, page: last))
}
@Test func skipsNonLinearItems() async throws { /* item 1 non-linear: after last page of 0 → .epub(2, 0) */ }
@Test func outOfRangePositionClamps() async throws { #expect(try await source.location(for: .epub(spineIndex: 40, progression: 3)) == .epub(spineIndex: 2, page: try await paginator.pageCount(spineIndex: 2) - 1)) }
@Test func fragmentTarget() async throws { /* fixture chapter 2 has <h2 id="late"> near its end → location(for: .epub(spineIndex: 1, fragment: "late")) page > 0 */ }
```

- [ ] **Step 2:** `swift test --filter EPUBPageSource` → FAIL.
- [ ] **Step 3:** Implement the host, the script and the paginator; run the snapshot test first and fix blank snapshots before the rest (it proves the offscreen window renders).
- [ ] **Step 4:** Implement `EPUBPageSource`.
- [ ] **Step 5:** `swift test` → PASS.
- [ ] **Step 6:** Commit `feat(render): paginate EPUB chapters in offscreen web views`.

### Task 10: App shell, settings and library

**Files:**
- Create: `Sources/EInkReader/App/{EInkReaderApp,AppDelegate,AppModel,SettingsStore}.swift`, `Sources/EInkReader/Library/{LibraryView,CoverView,PaperStyle}.swift`, `Sources/EInkReader/Settings/SettingsView.swift`, `Resources/Info.plist`, `Scripts/bundle.sh`
- Test: none in the app target (as in GlassDeck); behaviour is covered by kit/render tests and by the manual check below.

**Interfaces:**
- Consumes: `ReaderSettings`, `LibraryIndex`, `LibraryPersistence`, `LibraryScanner`, `BookID`, `BookFormat`, `BookRecord`, `EPUBLoader`, `CoverRenderer`, `EInkStill`.
- Produces:
  - `@MainActor @Observable final class AppModel` — `static let shared`; `var settings: ReaderSettings` (saved through `SettingsStore` on change); `private(set) var library: LibraryIndex`; `func rescan()` (scanner over `settings.libraryFolder`, reads metadata — EPUB via `EPUBLoader`, PDF via `PDFDocument` attributes, falling back to the file name — off the main actor, upserts, saves); `func open(_ url: URL) -> BookID?` (indexes the file, returns its id); `func record(_ id: BookID) -> BookRecord?`; `func isAvailable(_ id: BookID) -> Bool` (file exists); `func savePosition(_ p: ReadingPosition, for id: BookID)` (also sets `lastOpened`); `let cacheDirectory: URL` = `~/Library/Caches/<bundle id>/books`; library file = `~/Library/Application Support/E-Ink Reader/library.json`.
  - `SettingsStore` — JSON-encoded `ReaderSettings` under the `UserDefaults` key `readerSettings`.
  - Scenes: `Window("Library", id: "library")`, `WindowGroup(id: "reader", for: BookID.self)`, `Settings { SettingsView() }`. `AppDelegate.application(_:open:)` routes files to `AppModel.open` and opens a reader window (through an `openWindow` action captured by the library view on appear).
  - `LibraryView` — paper-coloured background (`PaperStyle.paper` from `PanelParameters.faithful.paperColor`), serif type, adaptive grid of `CoverView`s (cover 2:3, title below, author in gray); unavailable books dimmed with "File not found" and a context-menu "Remove from Library" (Review Focus 5); toolbar: "Choose Folder…" (`NSOpenPanel`, directories only), "Open…" (`.epub`, `.pdf`); drop of files onto the window opens them. Empty state: "Choose a folder with your EPUB and PDF books."
  - `CoverView` renders `CoverRenderer.cover` at the cell's pixel size through `EInkStill` with the current panel parameters; cached on disk as PNG under `Caches/<bundle id>/covers/<id>-<w>x<h>-<preset>.png`.
  - `SettingsView` — `Form` with sections Typography (font picker over `Typography.fontFamilies`, size stepper/slider, line height, margins) and Display (preset picker "Faithful", "Pronounced (4 grays)", "Pronounced (1-bit)", "Custom"; when Custom: levels, panel pixel 1×/2×, ghosting strength 0…0.25, full refresh every 1…20 pages, paper tone neutral↔warm, grain 0…0.08) and Library (folder path + "Choose…").
  - `Resources/Info.plist`: name "E-Ink Reader", executable `EInkReader`, id `dev.fracata00.einkreader`, `LSMinimumSystemVersion` 26.0, `CFBundleDocumentTypes` for `org.idpf.epub-container` and `com.adobe.pdf` (role Viewer), `NSHighResolutionCapable`.
  - `Scripts/bundle.sh` — same shape as GlassDeck's: build, assemble `.build/bundle/E-Ink Reader.app`, copy `EInkReader_EInkRender.bundle` (fail loudly if missing: the app cannot paginate EPUB without `pagination.js`), copy the ZIPFoundation resource bundle if SwiftPM produced one, Info.plist from template, `codesign --force --sign -`.

- [ ] **Step 1:** Implement settings store, app model, scenes and delegate.
- [ ] **Step 2:** Implement library, covers and settings views.
- [ ] **Step 3:** Write `Resources/Info.plist` and `Scripts/bundle.sh`.
- [ ] **Step 4:** Verify: `swift build && swift test` clean; `Scripts/bundle.sh --debug && open ".build/bundle/E-Ink Reader.app"`; choose a folder with at least one EPUB 3, one EPUB 2 and one PDF: covers appear dithered on paper, titles/authors correct; deleting a file and rescanning dims it; quitting and relaunching keeps folder and settings.
- [ ] **Step 5:** Commit `feat(app): add the library window and settings`.

### Task 11: Reader window

**Files:**
- Create: `Sources/EInkReader/Reader/{ReaderWindowView,PanelView,ReaderController}.swift`
- Test: manual (below); all logic it relies on is tested in Tasks 3, 6, 7, 8, 9.

**Interfaces:**
- Consumes: `PageSource`, `PDFPageSource`, `EPUBPageSource`, `OffscreenWebHost`, `PageComposer`, `OverlayContent`, `Ditherer`, `PanelRenderer`, `RefreshScheduler`, `TurnQueue`, `PageCache`, `PageGeometry`, `ControlsLayout`, `ContentsLayout`, `AppModel`.
- Produces:
  - `final class PanelView: NSView` — layer-backed with a `CAMetalLayer` (`bgra8Unorm`, `colorspace` sRGB, `framebufferOnly`, `presentsWithTransaction = false`), redraws only on request; `func present(_ frame: RefreshFrame)`; forwards `keyDown`, `mouseDown`, `mouseMoved`, `scrollWheel` and `viewDidChangeBackingProperties`/`setFrameSize` to its controller; `acceptsFirstResponder = true`.
  - `@MainActor final class ReaderController` — `init(bookID: BookID, model: AppModel, view: PanelView)`; state: `source`, `location`, `geometry`, `overlay: OverlayContent?`, `scheduler`, `turns`, `cache: PageCache<CacheKey, GrayImage>` (capacity 5, key = location + layout generation + overlay); lifecycle:
    - open: build the source (`PDFPageSource` or `EPUBPageSource` over `EPUBLoader.load`), `layout`, `location(for: saved position ?? first page)`, show with a full refresh. Errors (missing file, locked PDF, broken EPUB) are shown as a `.message` overlay page, e.g. "Can't open this book" + reason.
    - show(location, kind): compose → dither (detached task, `settings.panel.grayLevels`) → `renderer.beginRefresh` → for each `kind.frames` step `view.present(frame)` then `try await Task.sleep(for: hold)` → `turns.animationFinished()`; perform the pending turn if any. After showing, prefetch `location(after:)` and `location(before:)` into the cache, and save the position.
    - geometry change (Review Focus 3): debounce 150 ms, recompute `PageGeometry`, `renderer.configure`, `source.layout`, map the saved position back to a location, clear the cache, `scheduler.reset()`, full refresh.
    - settings change: typography → like a geometry change; panel parameters → `renderer.configure` and full refresh with recomposed page.
  - Input map: → / Space / PageDown / click in the right two thirds → forward; ← / Shift-Space / PageUp / click in the left third → backward; horizontal two-finger scroll, one turn per gesture (accumulate `scrollingDeltaX` until |Δ| > 40 within one `phase` run); `R` → forced full refresh; `T` → contents overlay; `M` or pointer resting in the top bar → controls overlay; Esc → close overlay, else close the reader window; in contents: ↑/↓ move selection (paging when leaving the visible rows), Return or click jumps (`source.location(for: target)`) with a full refresh; controls actions: library (close the reader, focus the library window), contents, refresh, settings (`openSettings`). Overlays and their changes are shown with a partial refresh. `NSCursor.setHiddenUntilMouseMoves(true)` on every turn.
  - `ReaderWindowView(bookID:)` — hosts `PanelView` via `NSViewRepresentable`, sets the window title to the book title, enters full screen on first appearance (`window.toggleFullScreen(nil)` once), creates the `OffscreenWebHost` per window.

- [ ] **Step 1:** Implement `PanelView` and `ReaderWindowView`; render a fixed test page through `PanelRenderer` to check colours, grain and nearest sampling at 1× and 2× pixel scale.
- [ ] **Step 2:** Implement `ReaderController`: opening, showing, refresh frames, turn queue, prefetch, position saving.
- [ ] **Step 3:** Implement input, overlays, TOC navigation, geometry and settings changes, error pages.
- [ ] **Step 4:** Verify `swift build && swift test` clean, then bundle and check by hand, writing the results into the PR description:
  - EPUB: pages turn with flicker; ghost of the previous page visible and growing; full flash every 6th turn and on `R`; status line correct; TOC jumps work; font size change keeps the place.
  - PDF: fitted pages, outline TOC, page numbers.
  - Holding → advances one page per refresh, no overlap.
  - Drag the window to the external display: repaginates, keeps the place, full refresh.
  - Pronounced presets show coarse grain; Faithful text stays crisp.
  - Quit mid-book and reopen: same page.
  - `footprint $(pgrep EInkReader)` with a book open on the built-in display stays under 300 MB.
- [ ] **Step 5:** Commit `feat(app): read books through the e-ink panel`.

### Task 12: Icon, README, final verification

**Files:**
- Create: `Scripts/make-icon.swift`, `Resources/AppIcon.icns`, `README.md`; modify `Scripts/bundle.sh`, `Resources/Info.plist` (`CFBundleIconFile`).

- [ ] **Step 1:** `Scripts/make-icon.swift`: draws a rounded e-reader silhouette with a dithered page (CoreGraphics, rendered at the iconset sizes), writes the `.iconset`, runs `iconutil -c icns`. Commit the generated `AppIcon.icns`.
- [ ] **Step 2:** README: what it is, screenshots placeholder, requirements (macOS 26), build and run commands, keyboard shortcuts, presets, the ad-hoc signing note (first launch: right-click → Open).
- [ ] **Step 3:** Final check: `swift build -c release 2>&1 | grep -i warning` prints nothing from our sources; `swift test` all green; `Scripts/bundle.sh` succeeds; `codesign -dv ".build/bundle/E-Ink Reader.app"` shows `Signature=adhoc`.
- [ ] **Step 4:** Commit `docs: add README and app icon`.
