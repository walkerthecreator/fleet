#!/usr/bin/env bash
# Make the two files a GitHub release needs, for site/public/install.sh to fetch:
# the app, for both kinds of Mac, and its checksum. Publishes nothing.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

UNIVERSAL=1 ./Scripts/bundle.sh

cd build
rm -f fleet.zip fleet.zip.sha256
ditto -c -k --keepParent fleet.app fleet.zip
shasum -a 256 fleet.zip > fleet.zip.sha256

echo "packaged $ROOT/build/fleet.zip"
