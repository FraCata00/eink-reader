#!/usr/bin/env bash
#
# Packages "E-Ink Reader.app" into a compressed disk image with a shortcut to
# /Applications, ready to drag and drop.
#
# Usage:
#   Scripts/make-dmg.sh [--version X.Y.Z]
#
# Writes .build/dist/E-Ink-Reader-<version>.dmg. Uses only tools that ship with
# macOS (hdiutil, codesign). The app inside is signed ad hoc, not notarized:
# on another Mac, the first launch needs right-click → Open.
#
set -euo pipefail

VERSION=""
while [[ $# -gt 0 ]]; do
    case "$1" in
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

Scripts/bundle.sh --version "$VERSION"

APP=".build/bundle/E-Ink Reader.app"
DIST=".build/dist"
STAGING="$(mktemp -d)"
trap 'rm -rf "$STAGING"' EXIT

codesign --verify --deep --strict "$APP"

cp -R "$APP" "$STAGING/"
ln -s /Applications "$STAGING/Applications"

mkdir -p "$DIST"
DMG="$DIST/E-Ink-Reader-$VERSION.dmg"
rm -f "$DMG"
hdiutil create -volname "E-Ink Reader $VERSION" -srcfolder "$STAGING" \
    -fs HFS+ -format UDZO -imagekey zlib-level=9 -ov -quiet "$DMG"
hdiutil verify -quiet "$DMG"

echo "▸ Wrote $DMG ($(du -h "$DMG" | cut -f1))"
