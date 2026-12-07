# E-Ink Reader

A macOS reader for your own EPUB and PDF files that turns the screen into an
e-paper display. Every page goes through a simulated e-ink panel:

- **16 gray levels with Floyd–Steinberg dithering.** Text stays crisp; covers,
  illustrations and scanned pages show real grain.
- **Ghosting.** Each page turn leaves a faint trace of the previous page, and the
  traces build up.
- **Refreshes.** Pages change with the brief flicker of a partial refresh; every
  sixth turn (or on demand) a full black-and-white flash clears the ghosts.
- **Paper.** Warm off-white with a fixed grain, ink that is never pure black.

Nothing leaves the window: no screen recording, no overlays, no permissions.
Books stay offline too: their scripts never run and they cannot load anything
from the network.

## Requirements

macOS 26 or later, Apple silicon or Intel with Metal. Building needs Xcode 26
(the command-line tools are not enough for the macOS 26 SDK).

## Build and run

```sh
swift build
swift test
Scripts/bundle.sh                # release build in .build/bundle/
open ".build/bundle/E-Ink Reader.app"
```

The app is signed ad hoc for the machine that built it. On first launch from a
copied build, right-click it and choose **Open**.

### Disk image and releases

```sh
Scripts/make-dmg.sh              # .build/dist/E-Ink-Reader-<version>.dmg
```

The image holds the app and a shortcut to Applications. Pushing a tag such as
`v0.2.0` makes the Release workflow test the code, build the image and attach it
to a GitHub release. The CI workflow builds and tests every push to `main` and
every pull request. Everything uses free tools: SwiftPM, `hdiutil`, ad hoc
`codesign` and GitHub-hosted runners. Builds are for Apple silicon; the app is
not notarized, which would need a paid Apple Developer account.

`swift Scripts/make-icon.swift` redraws `Resources/AppIcon.icns`.

## Using it

Choose a folder in the library window; EPUB and PDF files in it and its
subfolders appear with e-ink covers. Click a book to read it full screen. Files
can also be dropped on the library or opened from Finder.

| Key | Action |
| --- | --- |
| → Space Page Down, click the right two thirds | Next page |
| ← ⇧Space Page Up, click the left third | Previous page |
| Two-finger swipe | One page per swipe |
| T | Contents (↑ ↓ to choose, Return to go, ← → to page) |
| M, or rest the pointer at the top | Controls: Library, Contents, Refresh, Settings |
| R | Full refresh |
| Esc | Close the menu, then the book |

Each book reopens where you left it, even after a change of font size or window.

## Settings

- **Typography:** font (Iowan Old Style, New York, Georgia, Palatino, Charter,
  Avenir Next, Helvetica Neue), size, line height, margins. EPUB only.
- **Appearance:** *Match System*, *Light* or *Dark*. Dark inverts the panel like
  the dark mode of an e-reader: warm light text on near-black, with the paper
  tone slider warming the text. The library follows; covers keep their colours.
- **Display:** *Faithful* (16 grays, fine pixels), *Pronounced* (4 grays, coarse
  pixels), *Pronounced 1-bit*, or *Custom*: gray levels, panel pixel size,
  ghosting strength, full-refresh interval, paper tone and grain.

## How it works

`EInkKit` holds the pure logic (EPUB parsing, dithering, panel maths, library,
positions); `EInkRender` lays books out (PDFKit, an offscreen WebKit view that
paginates EPUB chapters into CSS columns) and composites refresh frames with
Metal; `EInkReader` is the app. See `CLAUDE.md` and
`docs/superpowers/specs/2026-12-07-eink-reader-design.md`.

## License

MIT. See `LICENSE`.
