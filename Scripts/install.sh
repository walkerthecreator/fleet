#!/usr/bin/env bash
# Build, install to /Applications, and relaunch.
# Launch-at-login only works from /Applications — macOS will not register a
# login item for an app sitting in a build directory.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST="/Applications/fleet.app"

"$ROOT/Scripts/bundle.sh"

pkill -f "fleet.app/Contents/MacOS/fleet" 2>/dev/null || true
rm -rf "$DEST"
cp -R "$ROOT/build/fleet.app" "$DEST"
open "$DEST"

echo "installed → $DEST"
