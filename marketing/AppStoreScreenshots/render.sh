#!/bin/zsh
# Render Cisum App Store posters (9 languages).
# Poster sources live in ../src; outputs are written next to this script.
#   iphone-<lang>/   1290 × 2796   (iPhone 6.7", rendered at 2× from a 645 × 1398 canvas)
# <lang> is one of hans hant ja en es de fr pt ko.
set -euo pipefail

cd "$(dirname "$0")"

CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
# Isolated profile so renders don't collide with a running Chrome instance.
PROFILE="$(mktemp -d)"
trap 'rm -rf "$PROFILE"' EXIT

render() {
  local name="$1" lang="$2"
  mkdir -p "iphone-$lang"
  "$CHROME" --headless=new --disable-gpu --hide-scrollbars \
    --user-data-dir="$PROFILE" --no-first-run --no-default-browser-check \
    --force-device-scale-factor=2 --window-size=645,1398 \
    --virtual-time-budget=4000 \
    --screenshot="iphone-$lang/${name}.png" \
    "file://$PWD/../src/$lang/iphone/${name}.html" 2>/dev/null
}

posters=(01-pure-player 02-library 03-themes 04-widget)
langs=(hans hant ja en es de fr pt ko)

for lang in $langs; do
  for name in $posters; do
    render "$name" "$lang"
    echo "rendered iphone-$lang/${name}.png"
  done
done
