#!/usr/bin/env bash
# Copies the built VaultKey web app into this Flutter project (web_app/).
# The source project is only READ — nothing in it is modified.
#
#   tool/sync_web_app.sh                       # uses ../Password Manager
#   tool/sync_web_app.sh "/path/to/Password Manager"
#
# Build the web app first (in the source project):  node build.mjs
set -euo pipefail

APP_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SRC="${1:-$APP_DIR/../Password Manager}"
SRC="$(cd "$SRC" && pwd)"
DEST="$APP_DIR/web_app"

for f in "vaultkey_password_manager.html" "dist/vaultkey.js" "dist/vaultkey.css" "assets"; do
  if [ ! -e "$SRC/$f" ]; then
    echo "Missing $SRC/$f — run 'node build.mjs' in the web project first." >&2
    exit 1
  fi
done

rm -rf "$DEST"
mkdir -p "$DEST/dist"
# The web build adds ?v=<hash> to its script / stylesheet links for browser caching; the app
# loads them from its own assets, so use the plain paths.
sed -E 's#(dist/vaultkey\.(js|css))\?v=[0-9a-f]+#\1#g' "$SRC/vaultkey_password_manager.html" > "$DEST/index.html"
cp "$SRC/dist/vaultkey.js" "$SRC/dist/vaultkey.css" "$DEST/dist/"
cp -R "$SRC/assets" "$DEST/assets"

# Flutter only bundles asset folders listed in pubspec.yaml (not recursively): warn about new ones.
missing=0
while IFS= read -r dir; do
  rel="${dir#"$APP_DIR"/}/"
  if ! grep -qF -- "- $rel" "$APP_DIR/pubspec.yaml"; then
    echo "Add to pubspec.yaml flutter/assets:  - $rel" >&2
    missing=1
  fi
done < <(find "$DEST" -type d | sort)

echo "Synced web app from: $SRC"
echo "  $(find "$DEST" -type f | wc -l | tr -d ' ') files, $(du -sh "$DEST" | cut -f1)"
[ "$missing" -eq 0 ] || { echo "Some asset folders are not listed in pubspec.yaml (see above)." >&2; exit 2; }
