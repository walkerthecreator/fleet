#!/bin/sh
# Installs fleet, a menu bar app that shows which AI agent is waiting on you.
# https://github.com/walkerthecreator/fleet
#
#   curl -fsSL https://fleet.nitinjaswal.space/install.sh | sh
#
# It downloads the latest release, checks it arrived intact, puts fleet.app in
# your Applications folder and opens it. No sudo, and nothing else is changed.
# To remove it, turn off anything under Connected Agents in its gear menu, quit
# it, and drag it from Applications to the Bin.
set -eu

fail() { echo "fleet: $*" >&2; exit 1; }

# In a function, called on the last line, so a download of this script that is
# cut short does nothing at all.
main() {
  from="${FLEET_FROM:-https://github.com/walkerthecreator/fleet/releases/latest/download}"

  [ "$(uname -s)" = Darwin ] || fail "this is a Mac app, and this is not a Mac."
  version="$(sw_vers -productVersion)"
  [ "${version%%.*}" -ge 14 ] || fail "needs macOS 14 or later. This Mac has $version."

  apps="${FLEET_APPS:-/Applications}"
  if [ ! -w "$apps" ]; then
    apps="$HOME/Applications"
    mkdir -p "$apps"
  fi

  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT

  echo "Downloading fleet..."
  curl -fsSL "$from/fleet.zip" -o "$tmp/fleet.zip" || fail "could not download it. Nothing was changed."
  curl -fsSL "$from/fleet.zip.sha256" -o "$tmp/fleet.zip.sha256" || fail "could not download its checksum. Nothing was changed."
  (cd "$tmp" && shasum -a 256 -c fleet.zip.sha256 >/dev/null 2>&1) || fail "the download is damaged. Nothing was changed."

  ditto -x -k "$tmp/fleet.zip" "$tmp"
  codesign --verify --strict "$tmp/fleet.app" 2>/dev/null || fail "the app is damaged. Nothing was changed."

  if [ -z "${FLEET_NO_OPEN:-}" ]; then
    pkill -f "fleet.app/Contents/MacOS/fleet" 2>/dev/null || true
  fi
  rm -rf "$apps/fleet.app"
  ditto "$tmp/fleet.app" "$apps/fleet.app"

  echo "Installed fleet in $apps."
  if [ -z "${FLEET_NO_OPEN:-}" ]; then
    open "$apps/fleet.app"
    echo "Look for the stack icon in your menu bar."
  fi
}

main
