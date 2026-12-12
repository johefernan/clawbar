#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/.build/ClawBar.app"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "ClawBar's AppKit/Touch Bar app must be built on macOS." >&2
  exit 2
fi
command -v swiftc >/dev/null || { echo "Install Xcode Command Line Tools first (xcode-select --install)." >&2; exit 2; }
mkdir -p "$APP/Contents/MacOS"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
swiftc -O -target x86_64-apple-macosx13.0 \
  -framework AppKit -framework Security -framework CryptoKit -framework CoreAudio -framework CoreGraphics \
  "$ROOT"/Sources/ClawBar/*.swift \
  -o "$APP/Contents/MacOS/ClawBar"
codesign --force --deep --sign - "$APP"
echo "Built $APP for Intel macOS (ad-hoc signed; not notarized)."
