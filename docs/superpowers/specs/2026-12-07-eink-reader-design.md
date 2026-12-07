# E-ink Reader for macOS — Design

Date: 2026-12-07
Status: approved 2026-12-07

## Intent

A native macOS app for reading the owner's own EPUB and PDF files, where every
page looks and behaves like an e-ink e-reader. The motivation is **aesthetics and
atmosphere**: the app should feel like reading on a real e-paper device — paper
tone, a limited gray palette, real dithering, page turns that refresh rather than
scroll, and ghosting that builds up until a full black/white flash clears it.

The e-ink look is the product, not a filter bolted on. It is produced inside the
app's own rendering pipeline, so no system-wide screen capture, overlays or
Screen Recording permission are involved.

## Goals

- Open local EPUB (2 and 3, DRM-free) and PDF files.
- Paginated reading only: one page at a time, no scrolling.
- A faithful e-ink panel simulation applied to everything in the reading view:
  - 16-level grayscale with error-diffusion dithering (default, "faithful").
  - A "pronounced" look as an option: fewer gray levels (4, or 1-bit) and coarser
    panel pixels, so the grain is visible everywhere, text included.
  - Ghosting: each partial refresh leaves a faint residue of the previous page;
    residue accumulates across page turns.
  - Full refresh: a black → white → content flash that clears all ghosting, every
    N page turns (configurable, default 6) and on demand.
  - Partial refresh animation: the new page appears through a couple of fast
    intermediate frames with the characteristic slight flicker, only in changed
    regions.
  - Warm off-white paper with a static grain texture, black that is not pure black.
- Reading controls: arrow keys, space / shift-space, click on the left/right page
  margins, trackpad swipe. Full-screen reading with the cursor and chrome hidden
  until called.
- EPUB typography settings: font family, size, line height, margins. PDF: page
  fitted to the screen.
- A simple library: books from a chosen folder plus files opened directly; covers
  shown with the same e-ink rendering; reading position saved per book.
- Table of contents navigation and a progress indicator (page x / y, chapter).

## Non-goals (v1)

- iPad / iOS (possible later; keep the core rendering and parsing code free of
  AppKit where it costs nothing).
- Annotations, highlights, bookmarks beyond the saved position, full-text search,
  dictionary, text-to-speech.
- DRM content, MOBI/AZW, CBZ, reflowing PDFs into text.
- Sync, cloud, accounts.
- Color e-ink (Kaleido) simulation.

## Anti-goals

- The default look must stay comfortable for a 300-page novel. Atmosphere that
  makes long reading tiring is a failure; the heavy look lives behind an option.
- Heavy memory use. The target machine is an M1 with 8 GB under chronic memory
  pressure: no keeping whole books rendered in memory, no Electron-style weight.
- Smooth scrolling, fades or any animation that a real e-ink panel could not do.
- Any color in the reading view.

## Constraints

- Swift, native macOS app (SwiftUI shell, AppKit where needed). Xcode 26.6,
  running on macOS 27.
- Signing: ad-hoc / "Sign to Run Locally" only. The only Apple identity on this
  Mac belongs to the owner's employer and must never be used. Personal use, no
  distribution, no notarization.
- Repository content in English (code, comments, UI strings, docs).
  Conventional commit messages, no co-author trailers.
- If any helper scripts are needed, they run with `/usr/bin/python3`
  (pyenv on this machine is broken).

## Approaches considered

1. **Swift native (chosen).** PDFKit for PDF, EPUB unpacked and laid out in an
   offscreen WKWebView with CSS columns for pagination, page images run through a
   Metal e-ink panel simulator. Lightest on 8 GB, no dependencies on a web
   runtime, a path to iPad later. Cost: the EPUB side (parsing, TOC, positions)
   is ours to write.
2. **Flutter.** One codebase for Mac and iPad, but paginated rendering of EPUB
   HTML is Flutter's weakest point.
3. **Tauri + epub.js / pdf.js.** The most mature open-source EPUB pagination,
   light thanks to the system WebView, but two languages (Rust + JS) and the
   panel simulation would be WebGL.

The owner picked 1.

## Design

### Pipeline

```
 EPUB / PDF  ──►  Page source  ──►  grayscale page bitmap  ──►  Panel simulator  ──►  screen
                 (layout, TOC,       (at panel resolution)       (Metal: quantize,
                  positions)                                       dither, ghosting,
                                                                   refresh animation,
                                                                   paper)
```

Everything shown in the reading view — page content, the status line, the TOC
overlay when it is open — is composed into one grayscale bitmap first and then
goes through the panel simulator, so it all shares the same e-ink behavior.

### Page sources

- **PDF:** PDFKit renders the page into a grayscale bitmap at panel resolution,
  fitted to the view.
- **EPUB:** unzip the package (ZIPFoundation via SPM), parse `container.xml`, the
  OPF (metadata, manifest, spine) and the TOC (EPUB 3 nav, EPUB 2 NCX fallback).
  Each spine item is loaded into an offscreen WKWebView with injected CSS:
  multi-column layout sized to the page so the chapter splits into pages, the
  user's typography settings, and images forced to grayscale. A page is captured
  with WKWebView snapshotting and handed on as a bitmap. Publisher CSS is kept but
  the injected rules win for font, size, line height, margins and colors.
- Neighboring pages (previous and next) are pre-rendered so a page turn never
  waits on layout; nothing beyond that window is kept.

### Reading positions

- PDF: page index.
- EPUB: spine index + progression fraction within the item (character offset of
  the first visible text), so the position survives a change of font size or
  window size, which repaginates the chapter.
- Positions and library metadata are stored as JSON in Application Support.
  No database.

### Panel simulator (Metal)

The simulator owns the panel state: a texture holding what the "panel" currently
shows, plus a ghost texture.

- **Quantize + dither** (on the CPU with vImage's Floyd–Steinberg conversion,
  once per composed page, not per frame; the GPU only composites frames): the
  target page is quantized to the active number of
  gray levels with error diffusion (Floyd–Steinberg or a serpentine variant; the
  builder may pick an equivalent that maps well to the GPU, e.g. a blue-noise
  threshold, if the result is visually comparable).
  - Faithful (default): 16 levels at device-pixel resolution. At 16 levels the
    dithering error on anti-aliased text edges is at most ~1/32 of the range, so
    text stays crisp while photos, covers and gradients show real grain — this is
    how actual 16-gray panels behave, so no text/image detection is needed.
  - Pronounced (option): 4 levels or 1-bit, with a panel pixel of 2×2 device
    pixels, giving visible grain everywhere.
- **Partial refresh (page turn):** only pixels that change are driven. The change
  plays over ~150–250 ms in 2–3 frames (a brief flicker toward the inverse, then
  the new value). Afterwards each changed pixel keeps a small residue of its old
  value: `shown = target + g · (previous − target)`, with `g` decaying slowly and
  residues accumulating across turns up to a cap.
- **Full refresh:** every N partial refreshes (default 6) or on a key press: the
  whole panel goes black, then white, then the content (~400–600 ms total);
  ghosting is reset to zero.
- **Paper:** a warm off-white paper color, a dark gray "black", and a static grain
  texture fixed to the panel (it does not move or animate).
- All parameters (levels, panel pixel size, ghost strength, full-refresh
  interval, paper tone, grain amount) live in Settings with presets
  "Faithful" (default) and "Pronounced".

### App structure

- **Library window:** grid of e-ink-rendered covers from the chosen folder and
  recently opened files; open a book with a click or by dropping a file.
  Non-sandboxed app (personal use), so folder access needs no bookmarks.
- **Reading window:** full screen by default; one page; status line (chapter,
  page x / y) at the bottom inside the simulated panel. Pressing a key or moving
  the pointer to the edge shows the controls (back to library, TOC, settings) as
  overlays that are themselves rendered through the panel.
- **Settings:** a standard macOS Settings window for typography and e-ink
  parameters; changes apply to the open book on the next refresh.

## Calls made during design (not explicitly requested by the owner)

- Deployment target macOS 26; personal machine runs 27.
- One library folder (changeable in Settings) plus individually opened files.
- Fonts: macOS system families only, defaulting to Iowan Old Style (a book face
  that ships with macOS), so no font files are bundled.
- Pronounced preset offers both 4-level and 1-bit variants.
- Input is ignored while a refresh animation is playing, except that a further
  page turn queues at most one more turn, as on real devices.

## Left to the builder

- Module/target layout, naming, and the exact SwiftUI/AppKit split.
- The exact dithering kernel and Metal implementation, as long as it matches the
  behavior above; a CPU reference implementation for tests is encouraged.
- Exact timings and curves of the refresh animations within the ranges given.
- Default paper and ink colors and the grain texture.
- Test strategy details: unit tests at least for EPUB parsing (OPF, spine, nav
  and NCX), position mapping across repagination, and quantization/dithering
  against a reference.
