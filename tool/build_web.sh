#!/usr/bin/env bash
# Produces the web version of VaultKey: a static folder (build/web) that can be opened directly
# or hosted on any static host (GitHub Pages, Netlify, Firebase Hosting, an Nginx server, …).
# It is the same bundled app the Android / iOS shells run.
set -euo pipefail

APP_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$APP_DIR/web_app"
OUT="$APP_DIR/build/web"

[ -f "$SRC/index.html" ] || { echo "web_app/ is empty — run tool/sync_web_app.sh first." >&2; exit 1; }

rm -rf "$OUT"
mkdir -p "$OUT"
cp -R "$SRC/." "$OUT/"
echo "Web build ready: $OUT"
echo "  Open $OUT/index.html in a browser, or upload the folder to a static host."
