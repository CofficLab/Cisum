#!/bin/zsh
# Render the Cisum README hero images (en / zh).
# Sources live in ../src/readme; outputs go to the repo's docs/ image folder.
#   2800 × 1400 WebP (2× from a 1400 × 700 canvas, transcoded from PNG).
set -euo pipefail

cd "$(dirname "$0")"

CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
# Isolated profile so renders don't collide with a running Chrome instance.
PROFILE="$(mktemp -d)"
PNGDIR="$(mktemp -d)"
trap 'rm -rf "$PROFILE" "$PNGDIR"' EXIT

OUT="../../docs"
mkdir -p "$OUT"

# Chrome can only capture PNG; transcode to WebP for README embedding.
to_webp() {
  if command -v cwebp >/dev/null 2>&1; then
    cwebp -quiet -q 90 -m 6 -metadata none "$1" -o "$2"
  else
    sips -s format webp -s formatOptions 90 "$1" --out "$2" >/dev/null
  fi
}

render() {
  local lang="$1"
  local png="$PNGDIR/readme-preview-$lang.png"
  "$CHROME" --headless=new --disable-gpu --hide-scrollbars \
    --user-data-dir="$PROFILE" --no-first-run --no-default-browser-check \
    --force-device-scale-factor=2 --window-size=1400,700 \
    --virtual-time-budget=4000 \
    --screenshot="$png" \
    "file://$PWD/../src/readme/$lang.html" 2>/dev/null
  to_webp "$png" "$OUT/readme-preview-$lang.webp"
}

for lang in en zh; do
  render "$lang"
  echo "rendered docs/readme-preview-$lang.webp"
done
