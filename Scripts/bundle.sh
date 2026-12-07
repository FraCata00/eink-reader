#!/usr/bin/env bash
#
# Builds "E-Ink Reader.app" from the SwiftPM executable.
#
# Usage:
#   Scripts/bundle.sh [--debug] [--version X.Y.Z]
#
# The app is written to .build/bundle/ and signed ad hoc: enough to run on the
# machine that built it. No keychain identity is ever used.
#
set -euo pipefail

CONFIGURATION="release"
VERSION=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --debug) CONFIGURATION="debug"; shift ;;
        --version)
            [[ $# -ge 2 && -n "$2" ]] || { echo "--version needs a value" >&2; exit 2; }
            VERSION="$2"; shift 2 ;;
        *) echo "unknown option: $1" >&2; exit 2 ;;
    esac
done

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if [[ -z "$VERSION" ]]; then
    VERSION="$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//' || true)"
    VERSION="${VERSION:-0.1.0}"
fi
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"

echo "▸ Building E-Ink Reader $VERSION ($CONFIGURATION)"
swift build -c "$CONFIGURATION" --product EInkReader

BIN_DIR="$(swift build -c "$CONFIGURATION" --show-bin-path)"
APP=".build/bundle/E-Ink Reader.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/EInkReader" "$APP/Contents/MacOS/EInkReader"

# EPUB pagination cannot work without pagination.js, which lives in this bundle;
# fail here rather than ship an app that crashes on the first EPUB.
RENDER_BUNDLE="$BIN_DIR/EInkReader_EInkRender.bundle"
if [[ ! -d "$RENDER_BUNDLE" ]]; then
    echo "error: EInkRender resource bundle missing at $RENDER_BUNDLE" >&2
    exit 1
fi
cp -R "$RENDER_BUNDLE" "$APP/Contents/Resources/"
# ZIPFoundation ships a privacy manifest in its own bundle when SwiftPM makes one.
for extra in "$BIN_DIR"/ZIPFoundation_*.bundle; do
    [[ -d "$extra" ]] && cp -R "$extra" "$APP/Contents/Resources/"
done
if [[ -f Resources/AppIcon.icns ]]; then
    cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi

sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" Resources/Info.plist > "$APP/Contents/Info.plist"

codesign --force --deep --sign - "$APP" >/dev/null
echo "▸ Bundled $APP"
