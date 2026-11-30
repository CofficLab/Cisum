#!/bin/zsh
# Render the Cisum README hero images (en / zh).
# Sources live in ../src/readme; outputs go to the repo's docs/ image folder.
#   2800 × 1400 (2× from a 1400 × 700 canvas).
set -euo pipefail

cd "$(dirname "$0")"

CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
# Isolated profile so renders don't collide with a running Chrome instance.
PROFILE="$(mktemp -d)"
trap 'rm -rf "$PROFILE"' EXIT

OUT="../../docs"
mkdir -p "$OUT"

render() {
  local lang="$1"
  "$CHROME" --headless=new --disable-gpu --hide-scrollbars \
    --user-data-dir="$PROFILE" --no-first-run --no-default-browser-check \
    --force-device-scale-factor=2 --window-size=1400,700 \
    --virtual-time-budget=4000 \
    --screenshot="$OUT/readme-preview-$lang.png" \
    "file://$PWD/../src/readme/$lang.html" 2>/dev/null
}

for lang in en zh; do
  render "$lang"
  echo "rendered docs/readme-preview-$lang.png"
done
