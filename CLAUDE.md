# E-Ink Reader

A native macOS reader for local EPUB and PDF files where every page goes through a
simulated e-ink panel: 16-gray Floyd–Steinberg dithering, ghosting, partial and full
refreshes, paper tone and grain. Personal use, SwiftPM only (no Xcode project),
Swift 6 strict concurrency, one third-party dependency (ZIPFoundation).

Design: `docs/superpowers/specs/2026-12-07-eink-reader-design.md`.

## Commands

```sh
swift build                       # everything
swift test                        # Swift Testing; one test: swift test --filter "<name>"
Scripts/bundle.sh --debug && open ".build/bundle/E-Ink Reader.app"
Scripts/make-dmg.sh               # release disk image in .build/dist/
```

CI (`.github/workflows/ci.yml`) builds, tests and bundles on every push to `main`
and every pull request; `release.yml` publishes a disk image for each `v*` tag.

A change is not done until `swift build` and `swift test` are both clean, with no
warnings from our sources.

## Layout

- `Sources/EInkKit/` — pure logic: gray images, dithering, panel maths, EPUB
  parsing, library, positions, geometry, settings. **No AppKit, SwiftUI, WebKit,
  PDFKit or Metal imports.** Anything with arithmetic in it belongs here.
- `Sources/EInkRender/` — books to page bitmaps (PDFKit/CoreGraphics, an offscreen
  WKWebView paginator for EPUB, CoreText composition) and the Metal panel
  compositor. The shader source lives in a Swift string because the SwiftPM
  command line does not compile `.metal` files.
- `Sources/EInkReader/` — the SwiftUI/AppKit app. No tests; keep logic out of it.
- `Tests/EInkTestSupport/` — fixtures (EPUB zip builder, PDF builder) and helpers
  shared by both test targets.

## Invariants

- Coordinates are panel pixels, origin top-left, y down. `0` is ink, `255` (`1.0`)
  is paper.
- A composed page is dithered once on the CPU; the GPU only composites refresh
  frames. `PanelMath` is the single definition of the per-pixel formulas: the
  shader mirrors it and `PanelRendererTests` checks the two agree.
- Memory: per open book at most 5 composed pages and 2 web views; steady state
  under 300 MB with a book open on a 2560×1600 display, counting the app's
  WebContent process (the target Mac has 8 GB).
- Books are untrusted: their scripts never run, the paginator's helper lives in
  its own `WKContentWorld`, and a content rule list blocks every load that is
  not `file:`, `data:` or `about:`.
- Everything that touches a page source runs in the reader's serial chain;
  `EPUBPaginator` also serializes its own calls.
- The reading view is grayscale and never scrolls or fades.
- Signing is ad hoc only (`codesign --sign -`). Never use a keychain identity.

## Conventions

- Everything in the repo is English. Comments explain why, in full sentences.
- Conventional Commits; no trailers.
- Helper scripts run with `/usr/bin/python3`.
